{-# LANGUAGE OverloadedStrings #-}
-- Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
-- maths, crop, show the result in a window, read the centre pixel back from the image object the
-- window shows, save the crop as a PPM and print its per-channel sums.
--
-- Pixel maths: the standard-library version's, unchanged: the RGB bytes live in unboxed arrays
-- (Data.Array.ST / Data.Array.Unboxed), brightness and contrast are one 256-entry table, the blur
-- is separable with exact sums (Word16 horizontal pass, then the vertical pass with +128 and the
-- floor division by 256), edges clamped, every step over the whole image, then the crop.
--
-- Third-party variant gui-gi-gtk4: GTK 4 through gi-gtk4 4.0.13 (haskell-gi bindings generated
-- at build time from GTK's GObject-introspection data; Hackage). GTK itself comes from the system:
-- MSYS2 UCRT64 on Windows, Homebrew on macOS, apt on Linux. There is no GtkApplication: gtk_init,
-- one GtkWindow, and GLib's default main context driven directly. "Painted" is the window's
-- GdkFrameClock `after-paint` signal, the end of a GTK frame (layout, snapshot, render).
--
-- The crop becomes a GdkMemoryTexture (GDK_MEMORY_R8G8B8, the bytes as they are) shown at 1:1
-- by a GtkPicture that may not shrink, in a window titled "Photo". After the first frame the
-- centre pixel is read back from that texture with a GdkTextureDownloader (format R8G8B8), and
-- the title with gtk_window_get_title. With BENCH_HOLD_MS set (screenshots only) the window stays
-- up first.
module Main (main) where

import Control.Monad.ST (ST)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.ST (STUArray, newArray_, runSTUArray)
import Data.Array.Unboxed (UArray, listArray)
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Internal as BI
import qualified Data.ByteString.Unsafe as BU
import Data.List (foldl')
import Data.Word (Word16, Word8)
import Foreign.Storable (pokeByteOff)
import System.Environment (getArgs)
import System.IO (IOMode (WriteMode), withBinaryFile)
import Control.Monad (forM_, unless, when)
import qualified Data.ByteString as B
import Data.IORef
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified GI.GLib as GLib
import qualified GI.GObject as GObject
import qualified GI.Gdk as Gdk
import qualified GI.Gtk as Gtk
import System.Environment (lookupEnv)
import System.IO (hFlush, hSetEncoding, stderr, stdout, utf8)
import Text.Read (readMaybe)

-- ---- PPM and pixel maths ----

-- | Parse a binary PPM: (width, height, RGB bytes).
parsePPM :: B.ByteString -> (Int, Int, B.ByteString)
parsePPM bytes
  | B.take 2 bytes /= BC.pack "P6" = error "not a P6 PPM"
  | maxval /= 255 = error "maxval must be 255"
  | otherwise = (w, h, B.take (w * h * 3) (B.drop 1 rest3))
  where
    number s = case BC.readInt (BC.dropWhile (`elem` (" \t\r\n\v\f" :: String)) s) of
      Just r -> r
      Nothing -> error "bad PPM header"
    (w, rest1) = number (B.drop 2 bytes)
    (h, rest2) = number rest1
    (maxval, rest3) = number rest2

-- | Brightness +20, contrast x1.2 around 128, 5x5 Gaussian blur, over the whole image.
editImage :: Int -> Int -> B.ByteString -> UArray Int Word8
editImage w h src = runSTUArray $ do
  let n = w * h * 3
      stride = w * 3
      lut = listArray (0, 255) [toneOf v | v <- [0 .. 255]] :: UArray Int Word8
      toneOf v = let t = 6 * min 255 (v + 20) - 128 in if t <= 0 then 0 else fromIntegral (min 255 (t `quot` 5))
  tone <- newW8 n
  forI 0 n $ \i -> unsafeWrite tone i (unsafeAt lut (fromIntegral (BU.unsafeIndex src i)))
  hsum <- newW16 n
  -- horizontal pass: hsum(x, y) = sum of k[dx] * tone(clamp(x+dx), y)
  forI 0 h $ \y -> do
    let row = y * stride
    forI 0 w $ \x -> do
      let at dx = row + 3 * max 0 (min (w - 1) (x + dx))
          (a, b, c, d, e) = (at (-2), at (-1), at 0, at 1, at 2)
      forI 0 3 $ \k -> do
        va <- getW8 tone (a + k)
        vb <- getW8 tone (b + k)
        vc <- getW8 tone (c + k)
        vd <- getW8 tone (d + k)
        ve <- getW8 tone (e + k)
        unsafeWrite hsum (c + k) (fromIntegral (va + 4 * vb + 6 * vc + 4 * vd + ve))
  -- vertical pass with rounding: out = (sum of k[dy] * hsum(x, clamp(y+dy)) + 128) / 256
  out <- newW8 n
  forI 0 h $ \y -> do
    let at dy = stride * max 0 (min (h - 1) (y + dy))
        (a, b, c, d, e) = (at (-2), at (-1), at 0, at 1, at 2)
    forI 0 stride $ \i -> do
      va <- getW16 hsum (a + i)
      vb <- getW16 hsum (b + i)
      vc <- getW16 hsum (c + i)
      vd <- getW16 hsum (d + i)
      ve <- getW16 hsum (e + i)
      unsafeWrite out (c + i) (fromIntegral ((va + 4 * vb + 6 * vc + 4 * vd + ve + 128) `quot` 256))
  return out

newW8 :: Int -> ST s (STUArray s Int Word8)
newW8 n = newArray_ (0, n - 1)

newW16 :: Int -> ST s (STUArray s Int Word16)
newW16 n = newArray_ (0, n - 1)

getW8 :: STUArray s Int Word8 -> Int -> ST s Int
getW8 a i = fromIntegral <$> unsafeRead a i
{-# INLINE getW8 #-}

getW16 :: STUArray s Int Word16 -> Int -> ST s Int
getW16 a i = fromIntegral <$> unsafeRead a i
{-# INLINE getW16 #-}

forI :: Monad m => Int -> Int -> (Int -> m ()) -> m ()
forI from to body = go from
  where
    go i = when (i < to) (body i >> go (i + 1))
{-# INLINE forI #-}

-- | The crop rectangle as a ByteString of RGB bytes.
crop :: UArray Int Word8 -> Int -> Int -> Int -> Int -> Int -> B.ByteString
crop img w cx cy cw ch = BI.unsafeCreate (cw * ch * 3) $ \p ->
  forI 0 ch $ \row -> do
    let src = 3 * ((cy + row) * w + cx)
        dst = row * cw * 3
    forI 0 (cw * 3) $ \i -> pokeByteOff p (dst + i) (unsafeAt img (src + i))

main :: IO ()
main = do
  hSetEncoding stderr utf8 -- GHC and haskell-gi error messages contain non-ASCII characters
  [inPath, outPath, xs, ys, ws, hs] <- getArgs
  let [x, y, cw, ch] = map read [xs, ys, ws, hs] :: [Int]
  (w, h, pixels) <- parsePPM <$> B.readFile inPath
  let edited = editImage w h pixels
      cropped = crop edited w x y cw ch
  withBinaryFile outPath WriteMode $ \hdl -> do
    BC.hPut hdl (BC.pack ("P6\n" ++ show cw ++ " " ++ show ch ++ "\n255\n"))
    B.hPut hdl cropped
  let sumAt k = foldl' (\acc i -> acc + fromIntegral (BU.unsafeIndex cropped i)) 0 [k, k + 3 .. cw * ch * 3 - 1] :: Int

  Gtk.init
  win <- Gtk.windowNew
  Gtk.windowSetTitle win (Just "Photo")
  Gtk.windowSetResizable win False
  bytes <- GLib.bytesNew (Just cropped)
  texture <- Gdk.memoryTextureNew (fromIntegral cw) (fromIntegral ch) Gdk.MemoryFormatR8g8b8 bytes (fromIntegral (cw * 3))
  picture <- Gtk.pictureNewForPaintable (Just texture)
  Gtk.pictureSetCanShrink picture False
  Gtk.windowSetChild win (Just picture)
  Gtk.windowPresent win
  waitPainted win

  -- the centre pixel, from the texture the picture shows
  downloader <- Gdk.textureDownloaderNew texture
  Gdk.textureDownloaderSetFormat downloader Gdk.MemoryFormatR8g8b8
  (data_, stride) <- Gdk.textureDownloaderDownloadBytes downloader
  raw <- GLib.bytesGetData data_ >>= maybe (fail "empty download") return
  let at k = fromIntegral (B.index raw (fromIntegral stride * (ch `div` 2) + 3 * (cw `div` 2) + k)) :: Int
  title <- maybe "" id <$> Gtk.windowGetTitle win
  emit
    [ "window=" <> title, "width=" <> tshow cw, "height=" <> tshow ch,
      "sum_r=" <> tshow (sumAt 0), "sum_g=" <> tshow (sumAt 1), "sum_b=" <> tshow (sumAt 2),
      "center=" <> tshow (cw `div` 2) <> "," <> tshow (ch `div` 2) <> ":" <> tshow (at 0) <> "," <> tshow (at 1) <> "," <> tshow (at 2)
    ]
  holdForScreenshot
  closeWindow win

tshow :: Show a => a -> T.Text
tshow = T.pack . show

-- ---- GTK helpers (the same block in each gui-gi-gtk4 program) ----

-- | Runs GLib's main context until the window's GdkFrameClock has finished one more frame
-- (`after-paint`: layout, snapshot and render done), i.e. until the window has been painted.
waitPainted :: Gtk.Window -> IO ()
waitPainted win = do
  surface <- Gtk.nativeGetSurface win >>= maybe (fail "the window has no surface") return
  clock <- Gdk.surfaceGetFrameClock surface
  done <- newIORef False
  handler <- Gdk.onFrameClockAfterPaint clock (writeIORef done True)
  Gtk.widgetQueueDraw win
  spinUntil done
  GObject.signalHandlerDisconnect clock handler

-- | Dispatches GLib events until the flag is set.
spinUntil :: IORef Bool -> IO ()
spinUntil flag = readIORef flag >>= \d -> unless d (GLib.mainContextIteration Nothing True >> spinUntil flag)

-- | Screenshots only (bench shots): with BENCH_HOLD_MS set, keep the window up that long with
-- GLib's main loop running (a GLib timeout, not a sleep).
holdForScreenshot :: IO ()
holdForScreenshot = do
  hold <- (>>= readMaybe) <$> lookupEnv "BENCH_HOLD_MS"
  forM_ hold $ \ms -> do
    up <- newIORef False
    _ <- GLib.timeoutAdd GLib.PRIORITY_DEFAULT ms (writeIORef up True >> return False)
    spinUntil up

-- | Destroys the window and lets GTK finish what that queued.
closeWindow :: Gtk.Window -> IO ()
closeWindow win = do
  Gtk.windowDestroy win
  let drain = GLib.mainContextPending Nothing >>= \p -> when p (GLib.mainContextIteration Nothing False >> drain)
  drain

-- | Writes the output lines as UTF-8 and flushes (the harness waits for the output).
emit :: [T.Text] -> IO ()
emit ls = B.hPut stdout (TE.encodeUtf8 (T.unlines ls)) >> hFlush stdout
