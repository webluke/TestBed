{-# LANGUAGE CPP #-}
-- Task: ui-list - fill the platform's standard list control with every line of a file, select
-- and show the middle item, wait for the paint, read the control back and exit.
--
-- Approach (tier 3, the OS GUI API through the FFI in `base`):
--   * Windows: a top-level window (window procedure = DefWindowProcW, so no Haskell callback)
--     containing the standard LISTBOX control. The items are added the usual Win32 bulk way:
--     WM_SETREDRAW off, LB_INITSTORAGE to preallocate, then LB_ADDSTRING per line, WM_SETREDRAW
--     on. LB_SETCURSEL selects item N/2 and scrolls it into view. After ShowWindow +
--     UpdateWindow (+ pumping the queued paint messages) the count and the texts are read back
--     from the control with LB_GETCOUNT / LB_GETCURSEL / LB_GETTEXT.
--   * macOS: AppKit through the Objective-C runtime (see ui-window.hs). An NSTableView in an
--     NSScrollView whose rows come from Cocoa bindings (the column's value bound to an
--     NSArrayController over an NSArray of NSStrings), AppKit's standard no-code data source,
--     so no Objective-C class or Haskell callback is needed. selectRowIndexes: +
--     scrollRowToVisible:, display, then numberOfRows / selectedRow / preparedCellAtColumn:row:
--     read it back.
--
-- Haskell notes: see ui-window.hs. Linux is not supported: Xlib (the tier-3 option there) has
-- no list control at all, and a hand-drawn list would be the custom widget the task rules out.
-- The lines are read with ByteString (the file is ASCII). With BENCH_HOLD_MS set (for
-- screenshots only) the window stays up after the output with the event loop running.
module Main (main) where

#if defined(mingw32_HOST_OS)

import Control.Monad (forM_, unless, when)
import Data.Bits ((.|.))
import qualified Data.ByteString.Char8 as BC
import Data.Maybe (fromMaybe)
import Data.Word (Word16, Word32, Word64)
import System.Environment (lookupEnv)
import System.IO (hFlush, stdout)
import Foreign.C.String (CWString, peekCWStringLen, withCWString)
import Foreign.C.Types (CInt (..), CIntPtr (..), CUInt (..), CUIntPtr (..))
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Array (allocaArray)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (FunPtr, Ptr, intPtrToPtr, nullPtr, ptrToIntPtr, ptrToWordPtr)
import Foreign.Storable (peekByteOff, pokeByteOff)
import System.Environment (getArgs)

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
foreign import ccall safe "TranslateMessage" translateMessage :: Ptr () -> IO CInt
foreign import ccall safe "DispatchMessageW" dispatchMessage :: Ptr () -> IO CIntPtr
foreign import ccall unsafe "GetStockObject" getStockObject :: CInt -> IO (Ptr ())
foreign import ccall safe "GetMessageW" getMessage :: Ptr () -> HWND -> CUInt -> CUInt -> IO CInt
foreign import ccall unsafe "SetTimer" setTimer :: HWND -> CUIntPtr -> CUInt -> Ptr () -> IO CUIntPtr
foreign import ccall unsafe "KillTimer" killTimer :: HWND -> CUIntPtr -> IO CInt

-- | Screenshots only: when BENCH_HOLD_MS is set, keep the window up that many milliseconds with
-- the message loop running (a Win32 timer ends it), then return.
holdWindow :: HWND -> IO ()
holdWindow hwnd = do
  hold <- lookupEnv "BENCH_HOLD_MS"
  case reads (fromMaybe "" hold) :: [(Int, String)] of
    [(ms, _)] -> do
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
    _ -> return ()

wsOverlappedWindow, wsChild, wsVisible, wsVScroll, wsBorder, lbsNotify, lbsNoIntegralHeight :: Word32
wsOverlappedWindow = 0x00CF0000
wsChild = 0x40000000
wsVisible = 0x10000000
wsVScroll = 0x00200000
wsBorder = 0x00800000
lbsNotify = 0x0001
lbsNoIntegralHeight = 0x0100

wmSetRedraw, wmSetFont, lbAddString, lbSetCurSel, lbGetCurSel, lbGetText, lbGetTextLen, lbGetCount, lbInitStorage :: CUInt
wmSetRedraw = 0x000B
wmSetFont = 0x0030
lbAddString = 0x0180
lbSetCurSel = 0x0186
lbGetCurSel = 0x0188
lbGetText = 0x0189
lbGetTextLen = 0x018A
lbGetCount = 0x018B
lbInitStorage = 0x01A8

pumpMessages :: IO ()
pumpMessages = allocaBytes 48 $ \msg ->
  let loop = do
        got <- peekMessage msg nullPtr 0 0 1 -- PM_REMOVE
        unless (got == 0) $ translateMessage msg >> dispatchMessage msg >> loop
   in loop

itemText :: HWND -> Int -> IO String
itemText box i = do
  n <- sendMessage box lbGetTextLen (fromIntegral i) 0
  allocaArray (fromIntegral n + 1) $ \buf -> do
    got <- sendMessage box lbGetText (fromIntegral i) (fromIntegral (ptrToIntPtr buf))
    peekCWStringLen (buf, fromIntegral got)

main :: IO ()
main = do
  [path] <- getArgs
  items <- map (BC.filter (/= '\r')) . BC.lines <$> BC.readFile path
  hinst <- getModuleHandle nullPtr
  withCWString "BenchList" $ \cls -> do
    atom <- allocaBytes 80 $ \wc -> do
      fillBytes wc 0 80
      pokeByteOff wc 0 (80 :: Word32) -- cbSize
      pokeByteOff wc 8 defWindowProc -- lpfnWndProc
      pokeByteOff wc 24 hinst -- hInstance
      loadCursor nullPtr (intPtrToPtr 32512) >>= pokeByteOff wc 40 -- hCursor = IDC_ARROW
      pokeByteOff wc 48 (intPtrToPtr 6 :: Ptr ()) -- hbrBackground = COLOR_WINDOW + 1
      pokeByteOff wc 64 cls -- lpszClassName
      registerClassEx wc
    when (atom == 0) $ ioError (userError "RegisterClassExW failed")
    (width, height) <- allocaBytes 16 $ \rect -> do
      mapM_ (\(off, v) -> pokeByteOff rect off (v :: CInt)) [(0, 0), (4, 0), (8, 480), (12, 640)]
      _ <- adjustWindowRectEx rect wsOverlappedWindow 0 0
      [l, t, r, b] <- mapM (peekByteOff rect) [0, 4, 8, 12]
      return (r - l, b - t :: CInt)
    hwnd <- withCWString "Bench List" $ \t ->
      createWindowEx 0 cls t wsOverlappedWindow minBound minBound width height nullPtr nullPtr hinst nullPtr
    when (hwnd == nullPtr) $ ioError (userError "CreateWindowExW failed")
    box <- withCWString "LISTBOX" $ \k -> withCWString "" $ \t ->
      createWindowEx 0 k t (wsChild .|. wsVisible .|. wsVScroll .|. wsBorder .|. lbsNotify .|. lbsNoIntegralHeight)
        0 0 480 640 hwnd nullPtr hinst nullPtr
    font <- getStockObject 17 -- DEFAULT_GUI_FONT
    _ <- sendMessage box wmSetFont (fromIntegral (ptrToWordPtr font)) 0
    -- bulk insert
    let n = length items
    _ <- sendMessage box wmSetRedraw 0 0
    _ <- sendMessage box lbInitStorage (fromIntegral n) (fromIntegral (sum (map ((* 2) . (+ 1) . BC.length) items)))
    forM_ items $ \item -> withCWString (BC.unpack item) $ \s ->
      sendMessage box lbAddString 0 (fromIntegral (ptrToIntPtr s))
    _ <- sendMessage box wmSetRedraw 1 0
    _ <- sendMessage box lbSetCurSel (fromIntegral (n `div` 2)) 0 -- also scrolls it into view
    _ <- showWindow hwnd 1 -- SW_SHOWNORMAL
    _ <- updateWindow hwnd
    pumpMessages
    -- read back from the control
    count <- fromIntegral <$> sendMessage box lbGetCount 0 0
    first <- itemText box 0
    final <- itemText box (count - 1)
    selected <- sendMessage box lbGetCurSel 0 0 >>= itemText box . fromIntegral
    putStr ("items=" ++ show count ++ "\nfirst=" ++ first ++ "\nlast=" ++ final ++ "\nselected=" ++ selected ++ "\n")
    hFlush stdout
    holdWindow hwnd -- screenshots only
    _ <- destroyWindow hwnd
    pumpMessages

#elif defined(darwin_HOST_OS)

import Control.Monad (unless, when)
import Data.Maybe (fromMaybe)
import Foreign.C.String (CString, peekCString, withCString)
import Foreign.C.Types (CDouble (..), CInt (..), CLong (..), CUChar (..), CULong (..))
import Foreign.Ptr (FunPtr, Ptr, castFunPtr, castPtr, nullFunPtr, nullPtr)
import qualified Data.ByteString.Char8 as BC
import System.Environment (getArgs, lookupEnv)
import System.IO (hFlush, stdout)

type Id = Ptr ()
type Sel = Ptr ()

-- libobjc and AppKit are opened at run time with dlopen (part of libSystem), so the build needs
-- no -framework flags. objc_msgSend must be called with each method's exact prototype, hence
-- one `foreign import ccall "dynamic"` per call shape; an NSRect argument is passed as its four
-- doubles (an all-double struct travels in the same registers as four double arguments).
foreign import ccall unsafe "dlopen" dlopen :: CString -> CInt -> IO (Ptr ())
foreign import ccall unsafe "dlsym" dlsym :: Ptr () -> CString -> IO (FunPtr ())
foreign import ccall "dynamic" callS :: FunPtr (CString -> IO (Ptr ())) -> CString -> IO (Ptr ())
foreign import ccall "dynamic" msg :: FunPtr (Id -> Sel -> IO Id) -> Id -> Sel -> IO Id
foreign import ccall "dynamic" msg_ :: FunPtr (Id -> Sel -> IO ()) -> Id -> Sel -> IO ()
foreign import ccall "dynamic" msgO :: FunPtr (Id -> Sel -> Id -> IO Id) -> Id -> Sel -> Id -> IO Id
foreign import ccall "dynamic" msgO_ :: FunPtr (Id -> Sel -> Id -> IO ()) -> Id -> Sel -> Id -> IO ()
foreign import ccall "dynamic" msgL_ :: FunPtr (Id -> Sel -> CLong -> IO ()) -> Id -> Sel -> CLong -> IO ()
foreign import ccall "dynamic" msgR_
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO ())
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO ()
foreign import ccall "dynamic" msgInitWindow
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> CULong -> CULong -> CLong -> IO Id)
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> CULong -> CULong -> CLong -> IO Id

-- | Load the Objective-C runtime and AppKit; return (objc_msgSend, class lookup, selector lookup).
loadObjC :: IO (FunPtr (), String -> IO Id, String -> IO Sel)
loadObjC = do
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
  return (msgSend, \n -> withCString n (callS (castFunPtr getClass)), \n -> withCString n (callS (castFunPtr registerSel)))

foreign import ccall "dynamic" msgD :: FunPtr (Id -> Sel -> CDouble -> IO Id) -> Id -> Sel -> CDouble -> IO Id
foreign import ccall "dynamic" msgNextEvent
  :: FunPtr (Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id) -> Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id
foreign import ccall "dynamic" msgLO :: FunPtr (Id -> Sel -> CLong -> IO Id) -> Id -> Sel -> CLong -> IO Id
foreign import ccall "dynamic" msgN :: FunPtr (Id -> Sel -> IO CLong) -> Id -> Sel -> IO CLong
foreign import ccall "dynamic" msgLLO :: FunPtr (Id -> Sel -> CLong -> CLong -> IO Id) -> Id -> Sel -> CLong -> CLong -> IO Id
foreign import ccall "dynamic" msgOL_ :: FunPtr (Id -> Sel -> Id -> CLong -> IO ()) -> Id -> Sel -> Id -> CLong -> IO ()
foreign import ccall "dynamic" msgD_ :: FunPtr (Id -> Sel -> CDouble -> IO ()) -> Id -> Sel -> CDouble -> IO ()
foreign import ccall "dynamic" msgOOOO_ :: FunPtr (Id -> Sel -> Id -> Id -> Id -> Id -> IO ()) -> Id -> Sel -> Id -> Id -> Id -> Id -> IO ()
foreign import ccall "dynamic" msgRO
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO Id)
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO Id

main :: IO ()
main = do
  [path] <- getArgs
  items <- map (BC.filter (/= '\r')) . BC.lines <$> BC.readFile path
  (msgSend, cls, sel) <- loadObjC
  let f :: FunPtr a
      f = castFunPtr msgSend
      send o s = sel s >>= msg f o
      send_ o s = sel s >>= msg_ f o
      sendO o s a = sel s >>= \sl -> msgO f o sl a
      sendO_ o s a = sel s >>= \sl -> msgO_ f o sl a
      sendL_ o s a = sel s >>= \sl -> msgL_ f o sl a
      sendLO o s a = sel s >>= \sl -> msgLO f o sl a
      sendN o s = sel s >>= msgN f o
      initFrame o = sel "initWithFrame:" >>= \sl -> msgRO f o sl 0 0 480 640
      alloc k = cls k >>= \c -> send c "alloc"
      nsString t = withCString t $ \c -> cls "NSString" >>= \k -> sendO k "stringWithUTF8String:" (castPtr c)
      hsString o = send o "UTF8String" >>= peekCString . castPtr
      n = length items
      mid = fromIntegral (n `div` 2) :: CLong
  app <- cls "NSApplication" >>= \k -> send k "sharedApplication"
  sendL_ app "setActivationPolicy:" 0 -- NSApplicationActivationPolicyRegular
  send_ app "finishLaunching"
  window <- do
    w <- alloc "NSWindow"
    s <- sel "initWithContentRect:styleMask:backing:defer:"
    msgInitWindow f w s 0 0 480 640 15 2 0
  nsString "Bench List" >>= sendO_ window "setTitle:"
  -- the rows: an NSArrayController over an NSArray of NSStrings, bound to the table column
  array <- cls "NSMutableArray" >>= \k -> sendLO k "arrayWithCapacity:" (fromIntegral n)
  addObject <- sel "addObject:"
  stringWith <- sel "stringWithUTF8String:"
  nsStringClass <- cls "NSString"
  mapM_ (\item -> BC.useAsCString item $ \c -> msgO f nsStringClass stringWith (castPtr c) >>= msgO_ f array addObject) items
  controller <- alloc "NSArrayController" >>= \c -> sendO c "initWithContent:" array
  table <- alloc "NSTableView" >>= initFrame
  column <- nsString "item" >>= \ident -> alloc "NSTableColumn" >>= \c -> sendO c "initWithIdentifier:" ident
  sel "setWidth:" >>= \s -> msgD_ f column s 460
  sendO_ table "addTableColumn:" column
  do
    binding <- nsString "value"
    keyPath <- nsString "arrangedObjects.self"
    s <- sel "bind:toObject:withKeyPath:options:"
    msgOOOO_ f column s binding controller keyPath nullPtr
  scroll <- alloc "NSScrollView" >>= initFrame
  sendL_ scroll "setHasVerticalScroller:" 1
  sendO_ scroll "setDocumentView:" table
  sendO_ window "setContentView:" scroll
  indexSet <- cls "NSIndexSet" >>= \k -> sendLO k "indexSetWithIndex:" mid
  sel "selectRowIndexes:byExtendingSelection:" >>= \s -> msgOL_ f table s indexSet 0
  sendL_ table "scrollRowToVisible:" mid
  sendO_ window "makeKeyAndOrderFront:" nullPtr
  send_ window "display"
  -- read back from the table
  prepared <- sel "preparedCellAtColumn:row:"
  let rowText r = msgLLO f table prepared 0 r >>= \cell -> send cell "stringValue" >>= hsString
  count <- sendN table "numberOfRows"
  first <- rowText 0
  final <- rowText (count - 1)
  selected <- sendN table "selectedRow" >>= rowText
  putStr ("items=" ++ show count ++ "\nfirst=" ++ first ++ "\nlast=" ++ final ++ "\nselected=" ++ selected ++ "\n")
  hFlush stdout
  -- Screenshots only: when BENCH_HOLD_MS is set, run the AppKit event loop that long.
  hold <- lookupEnv "BENCH_HOLD_MS"
  case reads (fromMaybe "" hold) :: [(Int, String)] of
    [(ms, _)] -> do
      date <- cls "NSDate" >>= \k -> sel "dateWithTimeIntervalSinceNow:" >>= \s -> msgD (castFunPtr msgSend) k s (fromIntegral ms / 1000)
      mode <- nsString "kCFRunLoopDefaultMode"
      next <- sel "nextEventMatchingMask:untilDate:inMode:dequeue:"
      let loop = do
            event <- msgNextEvent (castFunPtr msgSend) app next maxBound date mode 1
            unless (event == nullPtr) $ sendO_ app "sendEvent:" event >> loop -- nil: time is up
      loop
    _ -> return ()
  send_ window "close"

#else

main :: IO ()
main = ioError (userError "ui-list: no standard list control on this OS")

#endif
