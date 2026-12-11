{-# LANGUAGE OverloadedStrings #-}
-- Task: ui-window - GUI start-up: a window "Bench" with a label and a button, painted once, then
-- read back and closed.
--
-- Third-party variant gui-gi-gtk4: GTK 4 through gi-gtk4 4.0.13 (haskell-gi bindings generated
-- at build time from GTK's GObject-introspection data; Hackage). GTK itself comes from the system:
-- MSYS2 UCRT64 on Windows, Homebrew on macOS, apt on Linux. There is no GtkApplication: gtk_init,
-- one GtkWindow, and GLib's default main context driven directly. "Painted" is the window's
-- GdkFrameClock `after-paint` signal, the end of a GTK frame (layout, snapshot, render).
--
-- The window holds a vertical GtkBox with a GtkLabel and a GtkButton. After the first frame the
-- title, label and button text are read back with gtk_window_get_title, gtk_label_get_text and
-- gtk_button_get_label; then the window is destroyed. With BENCH_HOLD_MS set (screenshots only)
-- the window stays up that long first, with the main loop running.
module Main (main) where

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

main :: IO ()
main = do
  hSetEncoding stderr utf8 -- GHC and haskell-gi error messages contain non-ASCII characters
  Gtk.init
  win <- Gtk.windowNew
  Gtk.windowSetTitle win (Just "Bench")
  Gtk.windowSetDefaultSize win 480 320
  box <- Gtk.boxNew Gtk.OrientationVertical 12
  mapM_ (\set -> set box 24) [Gtk.widgetSetMarginTop, Gtk.widgetSetMarginStart, Gtk.widgetSetMarginEnd]
  label <- Gtk.labelNew (Just "Hello, World!")
  button <- Gtk.buttonNewWithLabel "Quit"
  Gtk.widgetSetHalign button Gtk.AlignCenter
  Gtk.boxAppend box label
  Gtk.boxAppend box button
  Gtk.windowSetChild win (Just box)
  Gtk.windowPresent win
  waitPainted win
  title <- Gtk.windowGetTitle win
  text <- Gtk.labelGetText label
  caption <- Gtk.buttonGetLabel button
  emit ["window=" <> maybe "" id title, "label=" <> text, "button=" <> maybe "" id caption]
  holdForScreenshot
  closeWindow win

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
