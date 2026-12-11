{-# LANGUAGE OverloadedStrings #-}
-- Task: ui-list - put all lines of a file into the toolkit's standard list control, select the
-- middle one, scroll to it, paint, read back.
--
-- Third-party variant gui-gi-gtk4: GTK 4 through gi-gtk4 4.0.13 (haskell-gi bindings generated
-- at build time from GTK's GObject-introspection data; Hackage). GTK itself comes from the system:
-- MSYS2 UCRT64 on Windows, Homebrew on macOS, apt on Linux. There is no GtkApplication: gtk_init,
-- one GtkWindow, and GLib's default main context driven directly. "Painted" is the window's
-- GdkFrameClock `after-paint` signal, the end of a GTK frame (layout, snapshot, render).
--
-- GTK 4's standard control for a long list is GtkListView over a list model (GtkListBox is meant
-- for short lists of widgets): the lines go into a GtkStringList in one call
-- (gtk_string_list_new with the whole array), wrapped in a GtkSingleSelection; a
-- GtkSignalListItemFactory makes one GtkLabel per visible row and binds it to the row's
-- GtkStringObject, so only the visible rows get widgets (the toolkit's own recycling, not a
-- custom virtualised widget). Item N/2 is selected with gtk_single_selection_set_selected and
-- scrolled into view with gtk_list_view_scroll_to. The read-back asks the control's model: the
-- item count (g_list_model_get_n_items), the strings of items 0 and N-1
-- (gtk_string_list_get_string) and the selection's selected item. The lines are read as UTF-8
-- with ByteString. With BENCH_HOLD_MS set (screenshots only) the window stays up first.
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
import qualified Data.ByteString.Char8 as BC
import qualified GI.Gio as Gio
import System.Environment (getArgs, lookupEnv)
import System.IO (hFlush, hSetEncoding, stderr, stdout, utf8)
import Text.Read (readMaybe)

main :: IO ()
main = do
  hSetEncoding stderr utf8 -- GHC and haskell-gi error messages contain non-ASCII characters
  [path] <- getArgs
  items <- map (TE.decodeUtf8 . BC.filter (/= '\r')) . BC.lines <$> B.readFile path
  Gtk.init
  win <- Gtk.windowNew
  Gtk.windowSetTitle win (Just "Bench List")
  Gtk.windowSetDefaultSize win 480 640
  -- gtk_single_selection_new and gtk_list_view_new take over their model (transfer full), so the
  -- model and the selection are fetched back from the view below before they are used again
  initialModel <- Gtk.stringListNew (Just items)
  initialSelection <- Gtk.singleSelectionNew (Just initialModel)
  factory <- Gtk.signalListItemFactoryNew
  _ <- Gtk.onSignalListItemFactorySetup factory $ \obj -> do
    row <- Gtk.unsafeCastTo Gtk.ListItem obj
    label <- Gtk.labelNew Nothing
    Gtk.labelSetXalign label 0
    Gtk.listItemSetChild row (Just label)
  _ <- Gtk.onSignalListItemFactoryBind factory $ \obj -> do
    row <- Gtk.unsafeCastTo Gtk.ListItem obj
    item <- Gtk.listItemGetItem row >>= maybe (fail "row without item") (Gtk.unsafeCastTo Gtk.StringObject)
    label <- Gtk.listItemGetChild row >>= maybe (fail "row without label") (Gtk.unsafeCastTo Gtk.Label)
    Gtk.stringObjectGetString item >>= Gtk.labelSetText label
  view <- Gtk.listViewNew (Just initialSelection) (Just factory)
  selection <- Gtk.listViewGetModel view >>= maybe (fail "list without model") (Gtk.unsafeCastTo Gtk.SingleSelection)
  model <- Gtk.singleSelectionGetModel selection >>= maybe (fail "selection without model") (Gtk.unsafeCastTo Gtk.StringList)
  scroll <- Gtk.scrolledWindowNew
  Gtk.scrolledWindowSetChild scroll (Just view)
  Gtk.windowSetChild win (Just scroll)
  let middle = fromIntegral (length items `div` 2)
  Gtk.singleSelectionSetSelected selection middle
  Gtk.windowPresent win
  Gtk.listViewScrollTo view middle [] Nothing
  waitPainted win
  count <- Gio.listModelGetNItems model
  let textAt i = maybe "" id <$> Gtk.stringListGetString model i
  first <- textAt 0
  final <- textAt (count - 1)
  selected <- Gtk.singleSelectionGetSelectedItem selection >>= maybe (return "") (\o -> Gtk.unsafeCastTo Gtk.StringObject o >>= Gtk.stringObjectGetString)
  emit ["items=" <> T.pack (show count), "first=" <> first, "last=" <> final, "selected=" <> selected]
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
