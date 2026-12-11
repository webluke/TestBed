{-# LANGUAGE CPP #-}
-- Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
-- maths, crop, show the result in a window, read the centre pixel back from the image object the
-- window shows, save the crop as a PPM and print its per-channel sums.
--
-- Pixel maths: the RGB bytes live in unboxed arrays (Data.Array.ST / Data.Array.Unboxed from the
-- `array` boot package), indexed without bounds checks in the inner loops. Brightness and
-- contrast are folded into one 256-entry table applied to every value; the blur is separable
-- with exact sums: a horizontal [1 4 6 4 1] pass into a Word16 array (sums up to 4080), then the
-- vertical pass with +128 and the floor division by 256 at the end. Edges are clamped. Every
-- step runs over the whole image, then the crop is copied out.
--
-- GUI (tier 3, the OS API through the FFI in `base`, as in ui-window.hs):
--   * Windows: a 32-bit top-down DIB section (gdi32 CreateDIBSection) holds the crop; a STATIC
--     control with SS_BITMAP shows it (STM_SETIMAGE), in a window whose procedure is
--     DefWindowProcW itself. The centre pixel is read from the DIB section's bits.
--   * Linux: Xlib (dlopen). The crop is an XImage (XCreateImage; pixels set with XPutPixel
--     through the visual's colour masks), drawn with XPutImage on Expose; the centre pixel is
--     read with XGetPixel.
--   * macOS: AppKit through the Objective-C runtime (dlopen): an NSBitmapImageRep (24-bit RGB)
--     in an NSImage shown by an NSImageView; the centre pixel is read with -getPixel:atX:y:.
-- With BENCH_HOLD_MS set (for screenshots only) the window stays up after the output with the
-- event loop running. CPP picks the platform.
module Main (main) where

import Control.Monad (forM_, unless, when)
import Control.Monad.ST (ST)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.ST (STUArray, newArray_, runSTUArray)
import Data.Array.Unboxed (UArray, listArray)
import qualified Data.ByteString as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Internal as BI
import qualified Data.ByteString.Unsafe as BU
import Data.List (foldl')
import Data.Maybe (fromMaybe)
import Data.Word (Word16, Word32, Word8)
import Foreign.Storable (pokeByteOff)
import System.Environment (getArgs, lookupEnv)
import System.IO (IOMode (WriteMode), hFlush, stdout, withBinaryFile)

#if defined(mingw32_HOST_OS)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.Word (Word64)
import Foreign.C.String (CWString, peekCWStringLen, withCWString)
import Foreign.C.Types (CInt (..), CIntPtr (..), CUInt (..), CUIntPtr (..))
import Foreign.Marshal.Alloc (alloca, allocaBytes)
import Foreign.Marshal.Array (allocaArray)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (FunPtr, Ptr, intPtrToPtr, nullPtr, ptrToIntPtr)
import Foreign.Storable (peek, peekByteOff)
#elif defined(linux_HOST_OS)
import Control.Concurrent (threadWaitRead)
import Data.Bits (countTrailingZeros, shiftL, shiftR, (.&.), (.|.))
import Foreign.C.String (CString, peekCString, withCString)
import Foreign.C.Types (CInt (..), CLong (..), CUInt (..), CULong (..))
import Foreign.Marshal.Alloc (alloca, allocaBytes, mallocBytes)
import Foreign.Ptr (FunPtr, Ptr, castFunPtr, castPtr, nullFunPtr, nullPtr)
import Foreign.Storable (peek, peekByteOff)
import GHC.Clock (getMonotonicTime)
import System.Posix.Types (Fd (..))
import System.Timeout (timeout)
#elif defined(darwin_HOST_OS)
import Foreign.C.String (CString, peekCString, withCString)
import Foreign.C.Types (CDouble (..), CInt (..), CLong (..), CUChar (..), CULong (..))
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Ptr (FunPtr, Ptr, castFunPtr, castPtr, nullFunPtr, nullPtr)
import Foreign.Storable (peekByteOff)
#endif

-- ---- PPM and pixel maths ----

-- | Parse a binary PPM: (width, height, RGB bytes).
parsePPM :: B.ByteString -> (Int, Int, B.ByteString)
parsePPM bytes
  | B.take 2 bytes /= BC.pack "P6" = error "not a P6 PPM"
  | maxval /= 255 = error "maxval must be 255"
  | otherwise = (w, h, B.take (w * h * 3) (B.drop 1 rest3))
  where
    number s = case BC.readInt (BC.dropWhile (`elem` " \t\r\n\v\f") s) of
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

holdMs :: IO (Maybe Int)
holdMs = do
  v <- lookupEnv "BENCH_HOLD_MS"
  return $ case reads (fromMaybe "" v) of
    [(ms, _)] -> Just ms
    _ -> Nothing

main :: IO ()
main = do
  [inPath, outPath, xs, ys, ws, hs] <- getArgs
  let [x, y, cw, ch] = map read [xs, ys, ws, hs] :: [Int]
  (w, h, pixels) <- parsePPM <$> B.readFile inPath
  let edited = editImage w h pixels
      cropped = crop edited w x y cw ch
  withBinaryFile outPath WriteMode $ \hdl -> do
    BC.hPut hdl (BC.pack ("P6\n" ++ show cw ++ " " ++ show ch ++ "\n255\n"))
    B.hPut hdl cropped
  let sumAt k = foldl' (\acc i -> acc + fromIntegral (BU.unsafeIndex cropped i)) 0 [k, k + 3 .. cw * ch * 3 - 1] :: Int
  showImage cropped cw ch $ \title (r, g, b) -> do
    putStr $ unlines
      [ "window=" ++ title, "width=" ++ show cw, "height=" ++ show ch
      , "sum_r=" ++ show (sumAt 0), "sum_g=" ++ show (sumAt 1), "sum_b=" ++ show (sumAt 2)
      , "center=" ++ show (cw `div` 2) ++ "," ++ show (ch `div` 2) ++ ":" ++ show r ++ "," ++ show g ++ "," ++ show b ]
    hFlush stdout

-- | Show the RGB image in a window titled "Photo", wait for the paint, then call the report
-- function with the title and the centre pixel read back from the image object; then close.
showImage :: B.ByteString -> Int -> Int -> (String -> (Int, Int, Int) -> IO ()) -> IO ()

-- ---- Windows ----
#if defined(mingw32_HOST_OS)

type HWND = Ptr ()

foreign import ccall unsafe "GetModuleHandleW" getModuleHandle :: CWString -> IO (Ptr ())
foreign import ccall unsafe "&DefWindowProcW" defWindowProc :: FunPtr (HWND -> CUInt -> CUIntPtr -> CIntPtr -> IO CIntPtr)
foreign import ccall unsafe "LoadCursorW" loadCursor :: Ptr () -> Ptr () -> IO (Ptr ())
foreign import ccall unsafe "RegisterClassExW" registerClassEx :: Ptr () -> IO Word16
foreign import ccall unsafe "AdjustWindowRectEx" adjustWindowRectEx :: Ptr CInt -> Word32 -> CInt -> Word32 -> IO CInt
foreign import ccall safe "CreateWindowExW"
  createWindowEx :: Word32 -> CWString -> CWString -> Word32 -> CInt -> CInt -> CInt -> CInt -> HWND -> Ptr () -> Ptr () -> Ptr () -> IO HWND
foreign import ccall safe "ShowWindow" showWindow :: HWND -> CInt -> IO CInt
foreign import ccall safe "UpdateWindow" updateWindow :: HWND -> IO CInt
foreign import ccall safe "DestroyWindow" destroyWindow :: HWND -> IO CInt
foreign import ccall safe "SendMessageW" sendMessage :: HWND -> CUInt -> CUIntPtr -> CIntPtr -> IO CIntPtr
foreign import ccall safe "PeekMessageW" peekMessage :: Ptr () -> HWND -> CUInt -> CUInt -> CUInt -> IO CInt
foreign import ccall safe "GetMessageW" getMessage :: Ptr () -> HWND -> CUInt -> CUInt -> IO CInt
foreign import ccall safe "TranslateMessage" translateMessage :: Ptr () -> IO CInt
foreign import ccall safe "DispatchMessageW" dispatchMessage :: Ptr () -> IO CIntPtr
foreign import ccall unsafe "SetTimer" setTimer :: HWND -> CUIntPtr -> CUInt -> Ptr () -> IO CUIntPtr
foreign import ccall unsafe "KillTimer" killTimer :: HWND -> CUIntPtr -> IO CInt
foreign import ccall unsafe "GetWindowTextLengthW" getWindowTextLength :: HWND -> IO CInt
foreign import ccall unsafe "GetWindowTextW" getWindowText :: HWND -> CWString -> CInt -> IO CInt
foreign import ccall unsafe "CreateDIBSection"
  createDIBSection :: Ptr () -> Ptr () -> CUInt -> Ptr (Ptr Word32) -> Ptr () -> Word32 -> IO (Ptr ())
foreign import ccall unsafe "DeleteObject" deleteObject :: Ptr () -> IO CInt

wsOverlappedWindow, wsChild, wsVisible, ssBitmap :: Word32
wsOverlappedWindow = 0x00CF0000
wsChild = 0x40000000
wsVisible = 0x10000000
ssBitmap = 0x000E

pumpMessages :: IO ()
pumpMessages = allocaBytes 48 $ \m ->
  let loop = do
        got <- peekMessage m nullPtr 0 0 1 -- PM_REMOVE
        unless (got == 0) $ translateMessage m >> dispatchMessage m >> loop
   in loop

windowText :: HWND -> IO String
windowText hwnd = do
  n <- getWindowTextLength hwnd
  allocaArray (fromIntegral n + 1) $ \buf -> do
    got <- getWindowText hwnd buf (n + 1)
    peekCWStringLen (buf, fromIntegral got)

-- | Screenshots only: keep the window up for MS milliseconds with the message loop running.
holdWindow :: HWND -> Int -> IO ()
holdWindow hwnd ms = do
  _ <- setTimer hwnd 0xB0D (fromIntegral ms) nullPtr
  allocaBytes 48 $ \m ->
    let loop = do
          r <- getMessage m nullPtr 0 0
          kind <- peekByteOff m 8 :: IO Word32 -- MSG.message
          target <- peekByteOff m 0 :: IO HWND -- MSG.hwnd
          timer <- peekByteOff m 16 :: IO Word64 -- MSG.wParam
          unless (r <= 0 || (kind == 0x0113 && target == hwnd && timer == 0xB0D)) $ -- WM_TIMER
            translateMessage m >> dispatchMessage m >> loop
     in loop
  () <$ killTimer hwnd 0xB0D

showImage img w h report = do
  hinst <- getModuleHandle nullPtr
  -- the DIB section: BITMAPINFOHEADER, 32 bits per pixel, negative height = top-down rows
  (hbm, bits) <- allocaBytes 44 $ \bmi -> alloca $ \cell -> do
    fillBytes bmi 0 44
    pokeByteOff bmi 0 (40 :: Word32)
    pokeByteOff bmi 4 (fromIntegral w :: CInt)
    pokeByteOff bmi 8 (fromIntegral (negate h) :: CInt)
    pokeByteOff bmi 12 (1 :: Word16)
    pokeByteOff bmi 14 (32 :: Word16)
    hbm <- createDIBSection nullPtr bmi 0 cell nullPtr 0 -- DIB_RGB_COLORS
    when (hbm == nullPtr) $ ioError (userError "CreateDIBSection failed")
    bits <- peek cell
    forI 0 (w * h) $ \i -> do
      let c k = fromIntegral (BU.unsafeIndex img (3 * i + k)) :: Word32
      pokeByteOff bits (4 * i) ((c 0 `shiftL` 16) .|. (c 1 `shiftL` 8) .|. c 2) -- BGRX in memory
    return (hbm, bits)
  withCWString "BenchPhoto" $ \cls -> do
    atom <- allocaBytes 80 $ \wc -> do -- WNDCLASSEXW
      fillBytes wc 0 80
      pokeByteOff wc 0 (80 :: Word32)
      pokeByteOff wc 8 defWindowProc
      pokeByteOff wc 24 hinst
      loadCursor nullPtr (intPtrToPtr 32512) >>= pokeByteOff wc 40
      pokeByteOff wc 48 (intPtrToPtr 6 :: Ptr ())
      pokeByteOff wc 64 cls
      registerClassEx wc
    when (atom == 0) $ ioError (userError "RegisterClassExW failed")
    (outerW, outerH) <- allocaBytes 16 $ \rect -> do -- outer size for a w x h client area
      mapM_ (\(off, v) -> pokeByteOff rect off (v :: CInt)) [(0, 0), (4, 0), (8, fromIntegral w), (12, fromIntegral h)]
      _ <- adjustWindowRectEx rect wsOverlappedWindow 0 0
      [l, t, r, b] <- mapM (peekByteOff rect) [0, 4, 8, 12]
      return (r - l, b - t :: CInt)
    hwnd <- withCWString "Photo" $ \t ->
      createWindowEx 0 cls t wsOverlappedWindow minBound minBound outerW outerH nullPtr nullPtr hinst nullPtr
    view <- withCWString "STATIC" $ \k -> withCWString "" $ \t ->
      createWindowEx 0 k t (wsChild .|. wsVisible .|. ssBitmap) 0 0 (fromIntegral w) (fromIntegral h) hwnd nullPtr hinst nullPtr
    when (hwnd == nullPtr || view == nullPtr) $ ioError (userError "CreateWindowExW failed")
    _ <- sendMessage view 0x0172 0 (fromIntegral (ptrToIntPtr hbm)) -- STM_SETIMAGE, IMAGE_BITMAP
    _ <- showWindow hwnd 1
    _ <- updateWindow hwnd -- returns once WM_PAINT has been handled
    pumpMessages -- the image control paints too
    px <- peekByteOff bits (4 * ((h `div` 2) * w + w `div` 2)) :: IO Word32
    title <- windowText hwnd
    let byte s = fromIntegral ((px `shiftR` s) .&. 0xFF)
    report title (byte 16, byte 8, byte 0)
    holdMs >>= maybe (return ()) (holdWindow hwnd) -- screenshots only
    _ <- destroyWindow hwnd
    pumpMessages
    () <$ deleteObject hbm

-- ---- Linux ----
#elif defined(linux_HOST_OS)

type Display = Ptr ()
type Window = CULong

foreign import ccall unsafe "dlopen" dlopen :: CString -> CInt -> IO (Ptr ())
foreign import ccall unsafe "dlsym" dlsym :: Ptr () -> CString -> IO (FunPtr ())

foreign import ccall "dynamic" mkPP :: FunPtr (Ptr () -> IO (Ptr ())) -> Ptr () -> IO (Ptr ())
foreign import ccall "dynamic" mkPI :: FunPtr (Ptr () -> IO CInt) -> Ptr () -> IO CInt
foreign import ccall "dynamic" mkPIW :: FunPtr (Display -> CInt -> IO CULong) -> Display -> CInt -> IO CULong
foreign import ccall "dynamic" mkPIP :: FunPtr (Display -> CInt -> IO (Ptr ())) -> Display -> CInt -> IO (Ptr ())
foreign import ccall "dynamic" mkPII :: FunPtr (Display -> CInt -> IO CInt) -> Display -> CInt -> IO CInt
foreign import ccall "dynamic" mkPWI :: FunPtr (Display -> Window -> IO CInt) -> Display -> Window -> IO CInt
foreign import ccall "dynamic" mkPWSI :: FunPtr (Display -> Window -> CString -> IO CInt) -> Display -> Window -> CString -> IO CInt
foreign import ccall "dynamic" mkFetch :: FunPtr (Display -> Window -> Ptr CString -> IO CInt) -> Display -> Window -> Ptr CString -> IO CInt
foreign import ccall "dynamic" mkSelect :: FunPtr (Display -> Window -> CLong -> IO CInt) -> Display -> Window -> CLong -> IO CInt
foreign import ccall "dynamic" mkNext :: FunPtr (Display -> Ptr () -> IO CInt) -> Display -> Ptr () -> IO CInt
foreign import ccall "dynamic" mkCreate
  :: FunPtr (Display -> Window -> CInt -> CInt -> CUInt -> CUInt -> CUInt -> CULong -> CULong -> IO Window)
  -> Display -> Window -> CInt -> CInt -> CUInt -> CUInt -> CUInt -> CULong -> CULong -> IO Window
foreign import ccall "dynamic" mkCreateImage
  :: FunPtr (Display -> Ptr () -> CUInt -> CInt -> CInt -> Ptr () -> CUInt -> CUInt -> CInt -> CInt -> IO (Ptr ()))
  -> Display -> Ptr () -> CUInt -> CInt -> CInt -> Ptr () -> CUInt -> CUInt -> CInt -> CInt -> IO (Ptr ())
foreign import ccall "dynamic" mkPutPixel :: FunPtr (Ptr () -> CInt -> CInt -> CULong -> IO CInt) -> Ptr () -> CInt -> CInt -> CULong -> IO CInt
foreign import ccall "dynamic" mkGetPixel :: FunPtr (Ptr () -> CInt -> CInt -> IO CULong) -> Ptr () -> CInt -> CInt -> IO CULong
foreign import ccall "dynamic" mkPutImage
  :: FunPtr (Display -> Window -> Ptr () -> Ptr () -> CInt -> CInt -> CInt -> CInt -> CUInt -> CUInt -> IO CInt)
  -> Display -> Window -> Ptr () -> Ptr () -> CInt -> CInt -> CInt -> CInt -> CUInt -> CUInt -> IO CInt

showImage img w h report = do
  lib <- withCString "libX11.so.6" $ \name -> dlopen name 2 -- RTLD_NOW
  when (lib == nullPtr) $ ioError (userError "cannot load libX11.so.6")
  let sym :: String -> IO (FunPtr a)
      sym name = do
        f <- withCString name (dlsym lib)
        when (f == nullFunPtr) $ ioError (userError ("missing " ++ name))
        return (castFunPtr f)
  xOpenDisplay <- mkPP <$> sym "XOpenDisplay"
  xDefaultScreen <- mkPI <$> sym "XDefaultScreen"
  xPending <- mkPI <$> sym "XPending"
  xFlush <- mkPI <$> sym "XFlush"
  xConnectionNumber <- mkPI <$> sym "XConnectionNumber"
  xCloseDisplay <- mkPI <$> sym "XCloseDisplay"
  xFree <- mkPI <$> sym "XFree"
  xDestroyImage <- mkPI <$> sym "XDestroyImage"
  xRootWindow <- mkPIW <$> sym "XRootWindow"
  xBlackPixel <- mkPIW <$> sym "XBlackPixel"
  xWhitePixel <- mkPIW <$> sym "XWhitePixel"
  xDefaultGC <- mkPIP <$> sym "XDefaultGC"
  xDefaultVisual <- mkPIP <$> sym "XDefaultVisual"
  xDefaultDepth <- mkPII <$> sym "XDefaultDepth"
  xSync <- mkPII <$> sym "XSync"
  xMapWindow <- mkPWI <$> sym "XMapWindow"
  xDestroyWindow <- mkPWI <$> sym "XDestroyWindow"
  xStoreName <- mkPWSI <$> sym "XStoreName"
  xFetchName <- mkFetch <$> sym "XFetchName"
  xSelectInput <- mkSelect <$> sym "XSelectInput"
  xNextEvent <- mkNext <$> sym "XNextEvent"
  xCreateSimpleWindow <- mkCreate <$> sym "XCreateSimpleWindow"
  xCreateImage <- mkCreateImage <$> sym "XCreateImage"
  xPutPixel <- mkPutPixel <$> sym "XPutPixel"
  xGetPixel <- mkGetPixel <$> sym "XGetPixel"
  xPutImage <- mkPutImage <$> sym "XPutImage"

  dpy <- xOpenDisplay nullPtr
  when (dpy == nullPtr) $ ioError (userError "cannot open the X display")
  screen <- xDefaultScreen dpy
  root <- xRootWindow dpy screen
  black <- xBlackPixel dpy screen
  white <- xWhitePixel dpy screen
  gc <- xDefaultGC dpy screen
  visual <- xDefaultVisual dpy screen
  depth <- xDefaultDepth dpy screen
  [rm, gm, bm] <- mapM (peekByteOff visual) [24, 32, 40] :: IO [CULong] -- Visual.red/green/blue_mask
  win <- xCreateSimpleWindow dpy root 0 0 (fromIntegral w) (fromIntegral h) 0 black white
  -- an XImage in the visual's own pixel format; XDestroyImage frees the malloc-ed data
  dat <- mallocBytes (4 * w * h)
  image <- xCreateImage dpy visual (fromIntegral depth) 2 0 dat (fromIntegral w) (fromIntegral h) 32 0 -- ZPixmap
  when (image == nullPtr) $ ioError (userError "XCreateImage failed")
  let shiftOf m = countTrailingZeros m
  forI 0 h $ \yy -> forI 0 w $ \xx -> do
    let i = 3 * (yy * w + xx)
        c k = fromIntegral (BU.unsafeIndex img (i + k)) :: CULong
    _ <- xPutPixel image (fromIntegral xx) (fromIntegral yy)
           ((c 0 `shiftL` shiftOf rm) .|. (c 1 `shiftL` shiftOf gm) .|. (c 2 `shiftL` shiftOf bm))
    return ()
  _ <- withCString "Photo" (xStoreName dpy win)
  _ <- xSelectInput dpy win (2 ^ (15 :: Int)) -- ExposureMask
  _ <- xMapWindow dpy win
  allocaBytes 192 $ \event -> do -- XEvent
    let handle = do
          _ <- xNextEvent dpy event
          kind <- peekByteOff event 0 :: IO CInt
          target <- peekByteOff event 32 :: IO Window -- XExposeEvent.window
          if kind == 12 && target == win -- Expose
            then True <$ xPutImage dpy win gc image 0 0 0 0 (fromIntegral w) (fromIntegral h)
            else return False
        waitPaint = handle >>= \painted -> unless painted waitPaint
        drain = xPending dpy >>= \n -> when (n > 0) (handle >> drain)
    waitPaint -- the first Expose of the window
    _ <- xSync dpy 0
    drain
    px <- xGetPixel image (fromIntegral (w `div` 2)) (fromIntegral (h `div` 2))
    title <- alloca $ \cell -> do
      _ <- xFetchName dpy win cell
      p <- peek cell
      name <- peekCString p
      _ <- xFree (castPtr p)
      return name
    let channel m = fromIntegral ((px .&. m) `shiftR` shiftOf m)
    report title (channel rm, channel gm, channel bm)
    -- Screenshots only: keep handling events (repaints) for BENCH_HOLD_MS, waiting on the
    -- X connection in between.
    hold <- holdMs
    case hold of
      Just ms -> do
        fd <- xConnectionNumber dpy
        deadline <- (+ fromIntegral ms / 1000) <$> getMonotonicTime
        let loop = do
              now <- getMonotonicTime
              when (now < deadline) $ do
                drain
                _ <- xFlush dpy
                _ <- timeout (ceiling ((deadline - now) * 1e6)) (threadWaitRead (Fd fd))
                loop
        loop
      Nothing -> return ()
  _ <- xDestroyImage image
  _ <- xDestroyWindow dpy win
  () <$ xCloseDisplay dpy

-- ---- macOS ----
#elif defined(darwin_HOST_OS)

type Id = Ptr ()
type Sel = Ptr ()

foreign import ccall unsafe "dlopen" dlopen :: CString -> CInt -> IO (Ptr ())
foreign import ccall unsafe "dlsym" dlsym :: Ptr () -> CString -> IO (FunPtr ())
foreign import ccall "dynamic" callS :: FunPtr (CString -> IO (Ptr ())) -> CString -> IO (Ptr ())
foreign import ccall "dynamic" msg :: FunPtr (Id -> Sel -> IO Id) -> Id -> Sel -> IO Id
foreign import ccall "dynamic" msg_ :: FunPtr (Id -> Sel -> IO ()) -> Id -> Sel -> IO ()
foreign import ccall "dynamic" msgO :: FunPtr (Id -> Sel -> Id -> IO Id) -> Id -> Sel -> Id -> IO Id
foreign import ccall "dynamic" msgO_ :: FunPtr (Id -> Sel -> Id -> IO ()) -> Id -> Sel -> Id -> IO ()
foreign import ccall "dynamic" msgL_ :: FunPtr (Id -> Sel -> CLong -> IO ()) -> Id -> Sel -> CLong -> IO ()
foreign import ccall "dynamic" msgD :: FunPtr (Id -> Sel -> CDouble -> IO Id) -> Id -> Sel -> CDouble -> IO Id
foreign import ccall "dynamic" msgDD :: FunPtr (Id -> Sel -> CDouble -> CDouble -> IO Id) -> Id -> Sel -> CDouble -> CDouble -> IO Id
foreign import ccall "dynamic" msgR_
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO ())
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO ()
foreign import ccall "dynamic" msgInitWindow
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> CULong -> CULong -> CUChar -> IO Id)
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> CULong -> CULong -> CUChar -> IO Id
-- initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:
-- colorSpaceName:bytesPerRow:bitsPerPixel:
foreign import ccall "dynamic" msgInitRep
  :: FunPtr (Id -> Sel -> Ptr () -> CLong -> CLong -> CLong -> CLong -> CUChar -> CUChar -> Id -> CLong -> CLong -> IO Id)
  -> Id -> Sel -> Ptr () -> CLong -> CLong -> CLong -> CLong -> CUChar -> CUChar -> Id -> CLong -> CLong -> IO Id
foreign import ccall "dynamic" msgGetPixel :: FunPtr (Id -> Sel -> Ptr CULong -> CLong -> CLong -> IO ()) -> Id -> Sel -> Ptr CULong -> CLong -> CLong -> IO ()
foreign import ccall "dynamic" msgNextEvent
  :: FunPtr (Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id) -> Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id

showImage img w h report = do
  objc <- withCString "/usr/lib/libobjc.A.dylib" $ \p -> dlopen p 2 -- RTLD_NOW
  appKit <- withCString "/System/Library/Frameworks/AppKit.framework/AppKit" $ \p -> dlopen p 2
  when (objc == nullPtr || appKit == nullPtr) $ ioError (userError "cannot load libobjc/AppKit")
  let sym name = do
        f <- withCString name (dlsym objc)
        when (f == nullFunPtr) $ ioError (userError ("missing " ++ name))
        return f
  msgSend <- sym "objc_msgSend"
  getClass <- sym "objc_getClass"
  registerSel <- sym "sel_registerName"
  let f :: FunPtr a
      f = castFunPtr msgSend
      cls n = withCString n (callS (castFunPtr getClass))
      sel n = withCString n (callS (castFunPtr registerSel))
      send o s = sel s >>= msg f o
      send_ o s = sel s >>= msg_ f o
      sendO o s a = sel s >>= \sl -> msgO f o sl a
      sendO_ o s a = sel s >>= \sl -> msgO_ f o sl a
      alloc k = cls k >>= \c -> send c "alloc"
      nsString t = withCString t $ \c -> cls "NSString" >>= \k -> sendO k "stringWithUTF8String:" (castPtr c)
      wd = fromIntegral w
      hd = fromIntegral h
  app <- cls "NSApplication" >>= \k -> send k "sharedApplication"
  sel "setActivationPolicy:" >>= \s -> msgL_ f app s 0 -- NSApplicationActivationPolicyRegular
  send_ app "finishLaunching"
  window <- do
    o <- alloc "NSWindow"
    s <- sel "initWithContentRect:styleMask:backing:defer:"
    msgInitWindow f o s 0 0 wd hd 15 2 0
  -- 24-bit RGB rows of exactly w*3 bytes; AppKit allocates the pixel memory
  rep <- do
    o <- alloc "NSBitmapImageRep"
    s <- sel "initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:"
    space <- nsString "NSDeviceRGBColorSpace"
    msgInitRep f o s nullPtr (fromIntegral w) (fromIntegral h) 8 3 0 0 space (fromIntegral (3 * w)) 24
  dat <- send rep "bitmapData"
  BU.unsafeUseAsCString img $ \src -> forI 0 (3 * w * h) $ \i ->
    (peekByteOff src i :: IO Word8) >>= pokeByteOff dat i
  image <- alloc "NSImage" >>= \o -> sel "initWithSize:" >>= \s -> msgDD f o s wd hd
  sendO_ image "addRepresentation:" rep
  view <- cls "NSImageView" >>= \k -> sendO k "imageViewWithImage:" image
  sel "setFrame:" >>= \s -> msgR_ f view s 0 0 wd hd
  content <- send window "contentView"
  sendO_ content "addSubview:" view
  nsString "Photo" >>= sendO_ window "setTitle:"
  sendO_ window "makeKeyAndOrderFront:" nullPtr
  send_ window "display" -- draws the window now
  send_ window "displayIfNeeded"
  (r, g, b) <- allocaBytes 24 $ \px -> do
    sel "getPixel:atX:y:" >>= \s -> msgGetPixel f rep s px (fromIntegral (w `div` 2)) (fromIntegral (h `div` 2))
    [r, g, b] <- mapM (peekByteOff px) [0, 8, 16] :: IO [CULong]
    return (fromIntegral r, fromIntegral g, fromIntegral b)
  title <- send window "title" >>= \t -> send t "UTF8String" >>= peekCString . castPtr
  report title (r, g, b)
  -- Screenshots only: when BENCH_HOLD_MS is set, run the AppKit event loop that long.
  hold <- holdMs
  case hold of
    Just ms -> do
      date <- cls "NSDate" >>= \k -> sel "dateWithTimeIntervalSinceNow:" >>= \s -> msgD f k s (fromIntegral ms / 1000)
      mode <- nsString "kCFRunLoopDefaultMode"
      next <- sel "nextEventMatchingMask:untilDate:inMode:dequeue:"
      let loop = do
            event <- msgNextEvent f app next maxBound date mode 1
            unless (event == nullPtr) $ sendO_ app "sendEvent:" event >> loop -- nil: time is up
      loop
    Nothing -> return ()
  send_ window "close"

#else

showImage _ _ _ _ = ioError (userError "photo-edit: no GUI support on this OS")

#endif
