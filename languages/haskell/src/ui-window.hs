{-# LANGUAGE CPP #-}
-- Task: ui-window - open a window with a label and a button, wait for the first paint, read the
-- widgets back and exit.
--
-- Approach (tier 3, raw OS windowing API through the FFI that is part of `base`):
--   * Windows: Win32 user32/gdi32. A window class whose window procedure is DefWindowProcW
--     itself (no Haskell callback is needed: nothing is handled), a STATIC label and a BUTTON
--     child control. ShowWindow + UpdateWindow (returns after WM_PAINT has been handled), then
--     pending messages are pumped so the child controls paint too. Title and texts are read
--     back with GetWindowTextW, then the window is destroyed.
--   * Linux: Xlib (libX11). Xlib has no widgets, so the label and the button are child windows
--     that carry their text as their WM_NAME property and draw it on Expose; the button gets a
--     border. The program waits for the first Expose event of the top-level window, then
--     reads the three names back from the X server with XFetchName.
--   * macOS: AppKit through the Objective-C runtime (libobjc + AppKit.framework, opened with
--     dlopen): objc_getClass, sel_registerName and objc_msgSend with each method's exact
--     prototype. An NSWindow with an NSTextField label and an NSButton; display +
--     displayIfNeeded draw it, then -title / -stringValue / -title read the texts back.
--
-- Haskell notes: GHC ships no GUI library (the Win32 and X11 binding packages are not boot
-- packages on every OS, and gtk/gi-gtk are third-party), so the OS APIs are declared with
-- `foreign import ccall`. Pointers to structs are filled with pokeByteOff at their documented
-- 64-bit offsets. user32/gdi32 are linked by GHC on Windows anyway; on Linux (libX11.so.6) and
-- macOS (libobjc, AppKit) the libraries are opened at run time with dlopen/dlsym and called
-- through `foreign import ccall "dynamic"`, so no build flags, headers or frameworks are needed.
-- GHC's default (non-threaded) runtime runs main on the process's main thread, as AppKit
-- requires. CPP picks the platform. With BENCH_HOLD_MS set (for screenshots only) the window
-- stays up after the output with the event loop running.
module Main (main) where

#if defined(mingw32_HOST_OS)

import Control.Monad (unless, when)
import Data.Bits ((.|.))
import Data.Maybe (fromMaybe)
import Data.Word (Word16, Word32, Word64)
import System.Environment (lookupEnv)
import System.IO (hFlush, stdout)
import Foreign.C.String (CWString, peekCWStringLen, withCWString)
import Foreign.C.Types (CInt (..), CIntPtr (..), CUInt (..), CUIntPtr (..))
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Array (allocaArray)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (FunPtr, Ptr, intPtrToPtr, nullPtr, ptrToWordPtr)
import Foreign.Storable (peekByteOff, pokeByteOff)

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
foreign import ccall unsafe "GetWindowTextLengthW" getWindowTextLength :: HWND -> IO CInt
foreign import ccall unsafe "GetWindowTextW" getWindowText :: HWND -> CWString -> CInt -> IO CInt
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

wsOverlappedWindow, wsChild, wsVisible, bsPushButton :: Word32
wsOverlappedWindow = 0x00CF0000
wsChild = 0x40000000
wsVisible = 0x10000000
bsPushButton = 0

-- | Process every queued message (non-blocking).
pumpMessages :: IO ()
pumpMessages = allocaBytes 48 $ \msg ->
  let loop = do
        got <- peekMessage msg nullPtr 0 0 1 -- PM_REMOVE
        unless (got == 0) $ translateMessage msg >> dispatchMessage msg >> loop
   in loop

windowText :: HWND -> IO String
windowText hwnd = do
  n <- getWindowTextLength hwnd
  allocaArray (fromIntegral n + 1) $ \buf -> do
    got <- getWindowText hwnd buf (n + 1)
    peekCWStringLen (buf, fromIntegral got)

main :: IO ()
main = do
  hinst <- getModuleHandle nullPtr
  withCWString "BenchWindow" $ \cls -> do
    -- WNDCLASSEXW (80 bytes on x64)
    atom <- allocaBytes 80 $ \wc -> do
      fillBytes wc 0 80
      pokeByteOff wc 0 (80 :: Word32) -- cbSize
      pokeByteOff wc 8 defWindowProc -- lpfnWndProc
      pokeByteOff wc 24 hinst -- hInstance
      loadCursor nullPtr (intPtrToPtr 32512) >>= pokeByteOff wc 40 -- hCursor = IDC_ARROW
      pokeByteOff wc 48 (intPtrToPtr 16 :: Ptr ()) -- hbrBackground = COLOR_BTNFACE + 1 (the STATIC label paints that colour)
      pokeByteOff wc 64 cls -- lpszClassName
      registerClassEx wc
    when (atom == 0) $ ioError (userError "RegisterClassExW failed")
    -- outer size for a 480x320 client area
    (width, height) <- allocaBytes 16 $ \rect -> do
      mapM_ (\(off, v) -> pokeByteOff rect off (v :: CInt)) [(0, 0), (4, 0), (8, 480), (12, 320)]
      _ <- adjustWindowRectEx rect wsOverlappedWindow 0 0
      [l, t, r, b] <- mapM (peekByteOff rect) [0, 4, 8, 12]
      return (r - l, b - t :: CInt)
    let create klass text style x y w h parent =
          withCWString klass $ \k -> withCWString text $ \t ->
            createWindowEx 0 k t style x y w h parent nullPtr hinst nullPtr
    hwnd <- withCWString "Bench" $ \t ->
      createWindowEx 0 cls t wsOverlappedWindow minBound minBound width height nullPtr nullPtr hinst nullPtr
    when (hwnd == nullPtr) $ ioError (userError "CreateWindowExW failed")
    label <- create "STATIC" "Hello, World!" (wsChild .|. wsVisible) 40 60 400 30 hwnd
    button <- create "BUTTON" "Quit" (wsChild .|. wsVisible .|. bsPushButton) 190 140 100 32 hwnd
    font <- getStockObject 17 -- DEFAULT_GUI_FONT
    mapM_ (\c -> sendMessage c 0x0030 (fromIntegral (ptrToWordPtr font)) 0) [label, button] -- WM_SETFONT
    _ <- showWindow hwnd 1 -- SW_SHOWNORMAL
    _ <- updateWindow hwnd -- returns once WM_PAINT has been handled
    pumpMessages -- let the child controls paint as well
    title <- windowText hwnd
    labelText <- windowText label
    buttonText <- windowText button
    putStr ("window=" ++ title ++ "\nlabel=" ++ labelText ++ "\nbutton=" ++ buttonText ++ "\n")
    hFlush stdout
    holdWindow hwnd -- screenshots only
    _ <- destroyWindow hwnd
    pumpMessages

#elif defined(linux_HOST_OS)

import Control.Concurrent (threadWaitRead)
import Control.Monad (unless, when)
import Data.Maybe (fromMaybe)
import Foreign.C.String (CString, peekCString, withCString)
import Foreign.C.Types (CInt (..), CLong (..), CUInt (..), CULong (..))
import GHC.Clock (getMonotonicTime)
import System.Environment (lookupEnv)
import System.IO (hFlush, stdout)
import System.Posix.Types (Fd (..))
import System.Timeout (timeout)
import Foreign.Marshal.Alloc (alloca, allocaBytes)
import Foreign.Ptr (FunPtr, Ptr, castFunPtr, castPtr, nullFunPtr, nullPtr)
import Foreign.Storable (peek, peekByteOff)

type Display = Ptr ()
type Window = CULong

-- libX11 is opened at run time (dlopen is in the C library GHC links anyway), so building
-- this task needs no X11 development files or extra linker flags.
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
foreign import ccall "dynamic" mkDraw
  :: FunPtr (Display -> Window -> Ptr () -> CInt -> CInt -> CString -> CInt -> IO CInt)
  -> Display -> Window -> Ptr () -> CInt -> CInt -> CString -> CInt -> IO CInt

main :: IO ()
main = do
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
  xCloseDisplay <- mkPI <$> sym "XCloseDisplay"
  xFree <- mkPI <$> sym "XFree"
  xFlush <- mkPI <$> sym "XFlush"
  xConnectionNumber <- mkPI <$> sym "XConnectionNumber"
  xRootWindow <- mkPIW <$> sym "XRootWindow"
  xBlackPixel <- mkPIW <$> sym "XBlackPixel"
  xWhitePixel <- mkPIW <$> sym "XWhitePixel"
  xDefaultGC <- mkPIP <$> sym "XDefaultGC"
  xSync <- mkPII <$> sym "XSync"
  xMapSubwindows <- mkPWI <$> sym "XMapSubwindows"
  xMapWindow <- mkPWI <$> sym "XMapWindow"
  xDestroyWindow <- mkPWI <$> sym "XDestroyWindow"
  xStoreName <- mkPWSI <$> sym "XStoreName"
  xFetchName <- mkFetch <$> sym "XFetchName"
  xSelectInput <- mkSelect <$> sym "XSelectInput"
  xNextEvent <- mkNext <$> sym "XNextEvent"
  xCreateSimpleWindow <- mkCreate <$> sym "XCreateSimpleWindow"
  xDrawString <- mkDraw <$> sym "XDrawString"

  dpy <- xOpenDisplay nullPtr
  when (dpy == nullPtr) $ ioError (userError "cannot open the X display")
  screen <- xDefaultScreen dpy
  root <- xRootWindow dpy screen
  black <- xBlackPixel dpy screen
  white <- xWhitePixel dpy screen
  gc <- xDefaultGC dpy screen
  win <- xCreateSimpleWindow dpy root 0 0 480 320 0 black white
  label <- xCreateSimpleWindow dpy win 40 60 400 30 0 black white
  button <- xCreateSimpleWindow dpy win 190 140 100 32 1 black white -- a bordered "button"
  let fetchName w = alloca $ \cell -> do
        _ <- xFetchName dpy w cell
        p <- peek cell
        name <- peekCString p
        _ <- xFree (castPtr p)
        return name
  mapM_
    (\(w, text) -> withCString text (xStoreName dpy w) >> xSelectInput dpy w (2 ^ (15 :: Int))) -- ExposureMask
    [(win, "Bench"), (label, "Hello, World!"), (button, "Quit")]
  _ <- xMapSubwindows dpy win
  _ <- xMapWindow dpy win
  allocaBytes 192 $ \event -> do -- XEvent
    let handle = do
          _ <- xNextEvent dpy event
          kind <- peekByteOff event 0 :: IO CInt
          w <- peekByteOff event 32 :: IO Window -- XExposeEvent.window
          if kind /= 12 -- Expose
            then return False
            else
              if w == win
                then return True
                else do
                  -- the label/button "widget" draws its own name
                  text <- fetchName w
                  _ <- withCString text $ \s -> xDrawString dpy w gc 8 20 s (fromIntegral (length text))
                  return False
        waitPaint = handle >>= \painted -> unless painted waitPaint
        drain = xPending dpy >>= \n -> when (n > 0) (handle >> drain)
    waitPaint -- the first Expose of the top-level window
    _ <- xSync dpy 0
    drain
    title <- fetchName win
    labelText <- fetchName label
    buttonText <- fetchName button
    putStr ("window=" ++ title ++ "\nlabel=" ++ labelText ++ "\nbutton=" ++ buttonText ++ "\n")
    hFlush stdout
    -- Screenshots only: when BENCH_HOLD_MS is set, keep handling events (repaints) that long,
    -- waiting on the X connection in between.
    hold <- lookupEnv "BENCH_HOLD_MS"
    case reads (fromMaybe "" hold) :: [(Int, String)] of
      [(ms, _)] -> do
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
      _ -> return ()
  _ <- xDestroyWindow dpy win
  _ <- xCloseDisplay dpy
  return ()

#elif defined(darwin_HOST_OS)

import Control.Monad (unless, when)
import Data.Maybe (fromMaybe)
import Foreign.C.String (CString, peekCString, withCString)
import Foreign.C.Types (CDouble (..), CInt (..), CLong (..), CUChar (..), CULong (..))
import Foreign.Ptr (FunPtr, Ptr, castFunPtr, castPtr, nullFunPtr, nullPtr)
import System.Environment (lookupEnv)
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

main :: IO ()
main = do
  (msgSend, cls, sel) <- loadObjC
  let send o s = sel s >>= msg (castFunPtr msgSend) o
      send_ o s = sel s >>= msg_ (castFunPtr msgSend) o
      sendO o s a = sel s >>= \sl -> msgO (castFunPtr msgSend) o sl a
      sendO_ o s a = sel s >>= \sl -> msgO_ (castFunPtr msgSend) o sl a
      sendL_ o s a = sel s >>= \sl -> msgL_ (castFunPtr msgSend) o sl a
      sendRect_ o s x y w h = sel s >>= \sl -> msgR_ (castFunPtr msgSend) o sl x y w h
      nsString t = withCString t $ \c -> cls "NSString" >>= \k -> sendO k "stringWithUTF8String:" (castPtr c)
      hsString o = send o "UTF8String" >>= peekCString . castPtr
  app <- cls "NSApplication" >>= \k -> send k "sharedApplication"
  sendL_ app "setActivationPolicy:" 0 -- NSApplicationActivationPolicyRegular
  send_ app "finishLaunching"
  window <- do
    w <- cls "NSWindow" >>= \k -> send k "alloc"
    s <- sel "initWithContentRect:styleMask:backing:defer:"
    msgInitWindow (castFunPtr msgSend) w s 0 0 480 320 15 2 0 -- titled|closable|miniaturizable|resizable, buffered
  nsString "Bench" >>= sendO_ window "setTitle:"
  label <- nsString "Hello, World!" >>= \t -> cls "NSTextField" >>= \k -> sendO k "labelWithString:" t
  button <- do
    t <- nsString "Quit"
    k <- cls "NSButton"
    s <- sel "buttonWithTitle:target:action:"
    msgButton (castFunPtr msgSend) k s t nullPtr nullPtr
  sendRect_ label "setFrame:" 40 230 400 30
  sendRect_ button "setFrame:" 190 140 100 32
  content <- send window "contentView"
  sendO_ content "addSubview:" label
  sendO_ content "addSubview:" button
  sendO_ window "makeKeyAndOrderFront:" nullPtr
  send_ window "display" -- draws the window and its views now
  send_ window "displayIfNeeded"
  title <- send window "title" >>= hsString
  labelText <- send label "stringValue" >>= hsString
  buttonText <- send button "title" >>= hsString
  putStr ("window=" ++ title ++ "\nlabel=" ++ labelText ++ "\nbutton=" ++ buttonText ++ "\n")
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

foreign import ccall "dynamic" msgD :: FunPtr (Id -> Sel -> CDouble -> IO Id) -> Id -> Sel -> CDouble -> IO Id
foreign import ccall "dynamic" msgNextEvent
  :: FunPtr (Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id) -> Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id
foreign import ccall "dynamic" msgButton
  :: FunPtr (Id -> Sel -> Id -> Id -> Ptr () -> IO Id) -> Id -> Sel -> Id -> Id -> Ptr () -> IO Id

#else

main :: IO ()
main = ioError (userError "ui-window: not supported on this OS")

#endif
