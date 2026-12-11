{-# LANGUAGE CPP #-}
-- Task: biz-desktop - customer records desktop client: load customers from the records server,
-- show them in a list and an edit form, validate and save two edits, read the widgets back.
--
-- GUI (tier 3, Windows and macOS) through the FFI in `base`, as in ui-window.hs and ui-list.hs.
-- The flow (`run`) is shared; each platform builds a UI record of the same few widget
-- operations (select an item, set fields, read the form, rename an item, ...).
--   * Windows: one top-level window whose window procedure is DefWindowProcW itself (the program
--     sets every widget directly, so no Haskell callback is needed) holds the standard controls:
--     a LISTBOX (one "<id> <name>" item per customer), STATIC labels, single-line EDIT controls
--     (ES_AUTOHSCROLL, so long names are not cut off), an auto-check-box BUTTON, a multi-line
--     EDIT for the notes and a Save BUTTON. Widgets are set with SetWindowTextW / BM_SETCHECK /
--     LB_SETCURSEL and read back with GetWindowTextW / BM_GETCHECK / LB_GETTEXT; a list item is
--     renamed by LB_DELETESTRING + LB_INSERTSTRING at its index. The notes control uses CRLF
--     internally, so "\n" is converted on the way in and out.
--   * macOS: AppKit through the Objective-C runtime, opened with dlopen (objc_msgSend called
--     with each method's exact prototype). The list is an NSTableView whose column is bound to
--     an NSArrayController over NSStrings (Cocoa bindings, as in ui-list); a row is renamed
--     through the controller (removeObjectAtArrangedObjectIndex: + insertObject:atArranged...)
--     and read back with preparedCellAtColumn:row:. Fields are NSTextFields, the check box an
--     NSButton (checkboxWithTitle:), the notes an NSTextView (setString: / string) in a scroll
--     view. Strings cross as explicit UTF-8 bytes.
--
-- HTTP (third-party variant net-http-client): customer A's requests (GET /customers and PUT A)
-- go through http-client 0.7.19 (Hackage; last release 2025-03, over a year ago): one Manager
-- from defaultManagerSettings (plain HTTP, no TLS), httpLbs, and the Manager's connection pool
-- keeps the GET's connection alive for the PUT. Customer B stays the hand-written HTTP/1.1
-- exchange ("Connection: close", Content-Length bodies) on a TCP socket of the operating system
-- (Winsock / BSD sockets through the FFI, as in http.hs), as the task asks. JSON is parsed and
-- written by the standard-library version's small hand-written routines; request bodies carry
-- non-ASCII text as raw UTF-8. The GUI code is the standard-library version's, unchanged. Not supported on Linux: Xlib (the tier-3 option there) has no list, edit or check-box
-- controls. With BENCH_HOLD_MS set (for screenshots only) the window stays up after the output
-- with the event loop running (a Win32 timer, or nextEventMatchingMask:untilDate:...).
module Main (main) where

import Control.Monad (forM_, unless, when)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString.Unsafe as BU
import Data.Char (chr, isDigit, ord, toLower)
import Data.List (intercalate, isPrefixOf)
import Data.Maybe (fromMaybe)
import Data.Word (Word16, Word32, Word64, Word8)
import Foreign.C.String
import Foreign.C.Types
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Array (allocaArray)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr
import Foreign.Storable (peekByteOff, pokeByteOff)
import qualified Network.HTTP.Client as HC
import Network.HTTP.Types (hContentType, statusCode)
import System.Environment (getArgs, lookupEnv)
import System.IO (hFlush, hSetBinaryMode, stdout)

-- ---- sockets through the FFI (the same block as in http.hs) ----

#if defined(mingw32_HOST_OS)
type Sock = CUIntPtr -- SOCKET

foreign import ccall unsafe "WSAStartup" c_wsaStartup :: Word16 -> Ptr () -> IO CInt
foreign import ccall unsafe "socket" c_socket :: CInt -> CInt -> CInt -> IO Sock
foreign import ccall unsafe "bind" c_bind :: Sock -> Ptr () -> CInt -> IO CInt
foreign import ccall unsafe "listen" c_listen :: Sock -> CInt -> IO CInt
foreign import ccall safe "accept" c_accept :: Sock -> Ptr () -> Ptr CInt -> IO Sock
foreign import ccall safe "recv" c_recv :: Sock -> Ptr Word8 -> CInt -> CInt -> IO CInt
foreign import ccall safe "send" c_send :: Sock -> Ptr Word8 -> CInt -> CInt -> IO CInt
foreign import ccall unsafe "closesocket" closeSock :: Sock -> IO CInt

invalidSock :: Sock
invalidSock = maxBound

-- | WSAStartup (version 2.2) must run before any other Winsock call.
startSockets :: IO ()
startSockets = do
  r <- allocaBytes 512 (c_wsaStartup 0x0202)
  when (r /= 0) $ ioError (userError "WSAStartup failed")

-- | SO_REUSEADDR is not set on Windows: there it would let another process steal the port.
reuseAddr :: Sock -> IO ()
reuseAddr _ = return ()

recvInto :: Sock -> Ptr Word8 -> Int -> IO Int
recvInto s p n = fromIntegral <$> c_recv s p (fromIntegral n) 0

sendFrom :: Sock -> Ptr Word8 -> Int -> IO Int
sendFrom s p n = fromIntegral <$> c_send s p (fromIntegral n) 0
#else
type Sock = CInt -- file descriptor

foreign import ccall unsafe "socket" c_socket :: CInt -> CInt -> CInt -> IO Sock
foreign import ccall unsafe "setsockopt" c_setsockopt :: Sock -> CInt -> CInt -> Ptr CInt -> CUInt -> IO CInt
foreign import ccall unsafe "bind" c_bind :: Sock -> Ptr () -> CUInt -> IO CInt
foreign import ccall unsafe "listen" c_listen :: Sock -> CInt -> IO CInt
foreign import ccall safe "accept" c_accept :: Sock -> Ptr () -> Ptr CUInt -> IO Sock
foreign import ccall safe "recv" c_recv :: Sock -> Ptr Word8 -> CSize -> CInt -> IO CLong -- ssize_t (LP64)
foreign import ccall safe "send" c_send :: Sock -> Ptr Word8 -> CSize -> CInt -> IO CLong -- ssize_t (LP64)
foreign import ccall unsafe "close" closeSock :: Sock -> IO CInt

invalidSock :: Sock
invalidSock = -1

-- | Nothing to start on POSIX (GHC's runtime already ignores SIGPIPE).
startSockets :: IO ()
startSockets = return ()

-- | SO_REUSEADDR, so a restarted server can bind while old connections are in TIME_WAIT.
reuseAddr :: Sock -> IO ()
reuseAddr s = allocaBytes 4 $ \one -> do
  pokeByteOff one 0 (1 :: CInt)
#if defined(darwin_HOST_OS)
  () <$ c_setsockopt s 0xffff 0x0004 (castPtr one) 4 -- SOL_SOCKET, SO_REUSEADDR
#else
  () <$ c_setsockopt s 1 2 (castPtr one) 4
#endif

recvInto :: Sock -> Ptr Word8 -> Int -> IO Int
recvInto s p n = fromIntegral <$> c_recv s p (fromIntegral n) 0

sendFrom :: Sock -> Ptr Word8 -> Int -> IO Int
sendFrom s p n = fromIntegral <$> c_send s p (fromIntegral n) 0
#endif

-- | Fill a 16-byte sockaddr_in for 127.0.0.1:port.
withLoopback :: Int -> (Ptr () -> IO a) -> IO a
withLoopback port act = allocaBytes 16 $ \p -> do
  fillBytes p 0 16
#if defined(darwin_HOST_OS)
  pokeByteOff p 0 (16 :: Word8) -- sin_len
  pokeByteOff p 1 (2 :: Word8) -- sin_family = AF_INET
#else
  pokeByteOff p 0 (2 :: Word16) -- sin_family = AF_INET
#endif
  pokeByteOff p 2 (fromIntegral (port `shiftR` 8) :: Word8) -- port, network byte order
  pokeByteOff p 3 (fromIntegral port :: Word8)
  mapM_ (\(o, v) -> pokeByteOff p o (v :: Word8)) [(4, 127), (5, 0), (6, 0), (7, 1)]
  act p

-- | A listening TCP socket on 127.0.0.1:port.
listenOn :: Int -> IO Sock
listenOn port = do
  startSockets
  s <- c_socket 2 1 6 -- AF_INET, SOCK_STREAM, IPPROTO_TCP
  when (s == invalidSock) $ ioError (userError "socket failed")
  reuseAddr s
  r <- withLoopback port $ \addr -> c_bind s addr 16
  when (r /= 0) $ ioError (userError ("cannot bind port " ++ show port))
  _ <- c_listen s 512
  return s

acceptConn :: Sock -> IO Sock
acceptConn s = do
  c <- c_accept s nullPtr nullPtr
  when (c == invalidSock) $ ioError (userError "accept failed")
  return c

-- | Up to n bytes; empty when the peer closed the connection (or on an error).
recvSome :: Sock -> Int -> IO B.ByteString
recvSome s n = allocaBytes n $ \p -> do
  got <- recvInto s p n
  if got <= 0 then return B.empty else B.packCStringLen (castPtr p, got)

sendAll :: Sock -> B.ByteString -> IO ()
sendAll s bytes = BU.unsafeUseAsCStringLen bytes $ \(p, n) ->
  let go off = when (off < n) $ do
        sent <- sendFrom s (castPtr p `plusPtr` off) (n - off)
        unless (sent <= 0) (go (off + sent))
   in go 0

#if defined(mingw32_HOST_OS)
foreign import ccall safe "connect" c_connect :: Sock -> Ptr () -> CInt -> IO CInt
#else
foreign import ccall safe "connect" c_connect :: Sock -> Ptr () -> CUInt -> IO CInt
#endif

-- ---- UTF-8 ----

-- | Decode UTF-8; an invalid or truncated sequence becomes one U+FFFD and decoding goes on
-- after its first byte.
decodeUtf8 :: B.ByteString -> String
decodeUtf8 bs = go 0
  where
    n = B.length bs
    at i = fromIntegral (BU.unsafeIndex bs i) :: Int
    cont i = i < n && at i .&. 0xC0 == 0x80
    go i
      | i >= n = []
      | b < 0x80 = chr b : go (i + 1)
      | b >= 0xC2 && b <= 0xDF && cont (i + 1) = chr (((b .&. 0x1F) `shiftL` 6) .|. (at (i + 1) .&. 0x3F)) : go (i + 2)
      | b >= 0xE0 && b <= 0xEF && cont (i + 1) && cont (i + 2)
      , let c = ((b .&. 0x0F) `shiftL` 12) .|. ((at (i + 1) .&. 0x3F) `shiftL` 6) .|. (at (i + 2) .&. 0x3F)
      , c >= 0x800 && (c < 0xD800 || c > 0xDFFF) = chr c : go (i + 3)
      | b >= 0xF0 && b <= 0xF4 && cont (i + 1) && cont (i + 2) && cont (i + 3)
      , let c = ((b .&. 0x07) `shiftL` 18) .|. ((at (i + 1) .&. 0x3F) `shiftL` 12) .|. ((at (i + 2) .&. 0x3F) `shiftL` 6) .|. (at (i + 3) .&. 0x3F)
      , c >= 0x10000 && c <= 0x10FFFF = chr c : go (i + 4)
      | otherwise = '\xFFFD' : go (i + 1)
      where
        b = at i

-- ---- JSON (strict RFC 8259; for the customers, the edits file and the records) ----

data J = JObj [(String, J)] | JArr [J] | JStr String | JInt Integer | JNum | JBool Bool | JNull

parseJson :: String -> Maybe J
parseJson s = case value s of
  Just (v, rest) | null (ws rest) -> Just v
  _ -> Nothing
  where
    ws = dropWhile (`elem` " \t\r\n")
    value t = case ws t of
      '{' : r -> case ws r of
        '}' : r' -> Just (JObj [], r')
        r' -> members [] r'
      '[' : r -> case ws r of
        ']' : r' -> Just (JArr [], r')
        r' -> items [] r'
      '"' : r -> fmap (\(x, r') -> (JStr x, r')) (str [] r)
      't' : 'r' : 'u' : 'e' : r -> Just (JBool True, r)
      'f' : 'a' : 'l' : 's' : 'e' : r -> Just (JBool False, r)
      'n' : 'u' : 'l' : 'l' : r -> Just (JNull, r)
      r@(c : _) | c == '-' || isDigit c -> number r
      _ -> Nothing
    members acc t = do
      '"' : t1 <- Just (ws t)
      (k, t2) <- str [] t1
      ':' : t3 <- Just (ws t2)
      (v, t4) <- value t3
      case ws t4 of
        ',' : t5 -> members ((k, v) : acc) t5
        '}' : t5 -> Just (JObj (reverse ((k, v) : acc)), t5)
        _ -> Nothing
    items acc t = do
      (v, t1) <- value t
      case ws t1 of
        ',' : t2 -> items (v : acc) t2
        ']' : t2 -> Just (JArr (reverse (v : acc)), t2)
        _ -> Nothing
    str acc t = case t of
      '"' : r -> Just (reverse acc, r)
      '\\' : e : r -> case e of
        'u' -> do
          (h, r1) <- hex4 r
          case r1 of
            '\\' : 'u' : r2
              | h >= 0xD800 && h <= 0xDBFF
              , Just (l, r3) <- hex4 r2
              , l >= 0xDC00 && l <= 0xDFFF ->
                  str (chr (0x10000 + (h - 0xD800) * 1024 + (l - 0xDC00)) : acc) r3
            _ -> str (chr h : acc) r1
        _ -> do
          c <- lookup e [('"', '"'), ('\\', '\\'), ('/', '/'), ('b', '\b'), ('f', '\f'), ('n', '\n'), ('r', '\r'), ('t', '\t')]
          str (c : acc) r
      c : r | c >= ' ' -> str (c : acc) r
      _ -> Nothing
    hex4 t = case splitAt 4 t of
      (h, r) | length h == 4, all (`elem` "0123456789abcdefABCDEF") h -> Just (read ("0x" ++ h), r)
      _ -> Nothing
    number t =
      let (neg, t1) = case t of '-' : r -> (True, r); _ -> (False, t)
          (whole, t2) = case t1 of '0' : r -> ("0", r); _ -> span isDigit t1
          (frac, t3) = case t2 of '.' : r -> let (d, r') = span isDigit r in (Just d, r'); _ -> (Nothing, t2)
          (ex, t4) = case t3 of
            e : r | e == 'e' || e == 'E' ->
              let r1 = case r of c : r' | c == '+' || c == '-' -> r'; _ -> r
                  (d, r2) = span isDigit r1
               in (Just d, r2)
            _ -> (Nothing, t3)
       in if null whole || frac == Just "" || ex == Just ""
            then Nothing
            else case (frac, ex) of
              (Nothing, Nothing) -> Just (JInt ((if neg then negate else id) (read whole)), t4)
              _ -> Just (JNum, t4)

-- | The value of a key in an object (the last one if repeated).
field :: String -> J -> Maybe J
field k (JObj kvs) = lookup k (reverse kvs)
field _ _ = Nothing

utf8 :: String -> B.ByteString
utf8 = BL.toStrict . BB.toLazyByteString . BB.stringUtf8

-- | A string as JSON: " \ and control characters escaped, everything else raw.
jsonString :: String -> BB.Builder
jsonString s = BB.char7 '"' <> foldMap esc s <> BB.char7 '"'
  where
    esc '"' = BB.string7 "\\\""
    esc '\\' = BB.string7 "\\\\"
    esc '\n' = BB.string7 "\\n"
    esc '\r' = BB.string7 "\\r"
    esc '\t' = BB.string7 "\\t"
    esc '\b' = BB.string7 "\\b"
    esc '\f' = BB.string7 "\\f"
    esc c
      | c < ' ' = BB.string7 "\\u00" <> BB.word8HexFixed (fromIntegral (ord c))
      | otherwise = BB.charUtf8 c

-- ---- raw HTTP/1.1 over a TCP socket ----

-- | One hand-written HTTP/1.1 exchange on a new connection: (status, body).
rawRequest :: Int -> String -> String -> Maybe B.ByteString -> IO (Int, String)
rawRequest port method path body = do
  startSockets
  s <- c_socket 2 1 6
  when (s == invalidSock) $ ioError (userError "socket failed")
  r <- withLoopback port $ \addr -> c_connect s addr 16
  when (r /= 0) $ ioError (userError ("cannot connect to port " ++ show port))
  let headText =
        method ++ " " ++ path ++ " HTTP/1.1\r\nHost: 127.0.0.1:" ++ show port ++ "\r\n"
          ++ maybe "" (\b -> "Content-Type: application/json\r\nContent-Length: " ++ show (B.length b) ++ "\r\n") body
          ++ "Connection: close\r\n\r\n"
  sendAll s (B.append (BC.pack headText) (fromMaybe B.empty body))
  -- read until the server closes the connection ("Connection: close")
  let readAll acc = do
        chunk <- recvSome s 65536
        if B.null chunk then return (B.concat (reverse acc)) else readAll (chunk : acc)
  response <- readAll []
  _ <- closeSock s
  let (headBytes, rest) = B.breakSubstring (BC.pack "\r\n\r\n") response
      headStr = BC.unpack headBytes
      status = read (takeWhile isDigit (drop 1 (dropWhile (/= ' ') headStr)))
      lower = map toLower headStr
      contentLength =
        case [drop 15 l | l <- lines (filter (/= '\r') lower), "content-length:" `isPrefixOf` l] of
          (v : _) -> read (dropWhile (== ' ') v)
          [] -> B.length rest - 4
  when (B.null rest) $ ioError (userError "no HTTP response head")
  return (status, decodeUtf8 (B.take contentLength (B.drop 4 rest)))

-- ---- the HTTP client (customer A) ----

-- | One exchange through http-client's Manager: (status, body).
clientRequest :: HC.Manager -> Int -> String -> String -> Maybe B.ByteString -> IO (Int, String)
clientRequest manager port method path body = do
  base <- HC.parseRequest ("http://127.0.0.1:" ++ show port ++ path)
  let req = case body of
        Nothing -> base {HC.method = BC.pack method}
        Just b -> base {HC.method = BC.pack method, HC.requestBody = HC.RequestBodyBS b, HC.requestHeaders = [(hContentType, BC.pack "application/json")]}
  response <- HC.httpLbs req manager
  return (statusCode (HC.responseStatus response), decodeUtf8 (BL.toStrict (HC.responseBody response)))

-- ---- form values, validation (shared with biz-web) ----

data Values = Values {vName, vEmail, vPhone, vCredit :: String, vActive :: Bool, vNotes :: String}

-- | One field an edit sets.
data Edit = EName String | EEmail String | EPhone String | ECredit String | EActive Bool | ENotes String

allDigits :: String -> Bool
allDigits s = not (null s) && all isDigit s

-- | The failing fields, in the order name, email, credit_limit.
validate :: Values -> [String]
validate v =
  ["name" | not (length name >= 1 && length name <= 100)] -- length counts code points
    ++ ["email" | not emailOk]
    ++ ["credit_limit" | not (length credit >= 1 && length credit <= 7 && allDigits credit && read credit <= (1000000 :: Integer))]
  where
    name = vName v
    email = vEmail v
    credit = vCredit v
    (local, rest) = break (== '@') email
    domain = drop 1 rest
    emailOk =
      length (filter (== '@') email) == 1
        && not (null local)
        && length domain > 2
        && '.' `elem` take (length domain - 2) (drop 1 domain)

bodyFor :: Int -> Values -> B.ByteString
bodyFor i v =
  BL.toStrict $
    BB.toLazyByteString $
      BB.string7 "{\"id\":" <> BB.intDec i
        <> BB.string7 ",\"name\":" <> jsonString (vName v)
        <> BB.string7 ",\"email\":" <> jsonString (vEmail v)
        <> BB.string7 ",\"phone\":" <> jsonString (vPhone v)
        <> BB.string7 ",\"credit_limit\":" <> BB.integerDec (read (vCredit v))
        <> BB.string7 ",\"active\":" <> BB.string7 (if vActive v then "true" else "false")
        <> BB.string7 ",\"notes\":" <> jsonString (vNotes v) <> BB.char7 '}'

str :: String -> J -> String
str k c = case field k c of Just (JStr s) -> s; _ -> error ("missing string " ++ k)

int :: String -> J -> Integer
int k c = case field k c of Just (JInt n) -> n; _ -> error ("missing integer " ++ k)

-- | The six form values of a parsed customer record, as edits.
recordEdits :: J -> [Edit]
recordEdits c =
  [ EName (str "name" c), EEmail (str "email" c), EPhone (str "phone" c), ECredit (show (int "credit_limit" c)),
    EActive (case field "active" c of Just (JBool b) -> b; _ -> False), ENotes (str "notes" c)
  ]

-- | The fields an edits-file object sets (only those present).
editsOf :: J -> [Edit]
editsOf e =
  [EName s | Just (JStr s) <- [field "name" e]]
    ++ [EEmail s | Just (JStr s) <- [field "email" e]]
    ++ [EPhone s | Just (JStr s) <- [field "phone" e]]
    ++ [ECredit s | Just (JStr s) <- [field "credit_limit" e]]
    ++ [EActive b | Just (JBool b) <- [field "active" e]]
    ++ [ENotes s | Just (JStr s) <- [field "notes" e]]

-- | \ -> \\, newline -> \n, tab -> \t.
escapeOutput :: String -> String
escapeOutput = concatMap esc
  where
    esc '\\' = "\\\\"
    esc '\n' = "\\n"
    esc '\t' = "\\t"
    esc c = [c]

-- | BENCH_HOLD_MS in milliseconds, when it is set and not empty.
holdMs :: IO (Maybe Int)
holdMs = do
  v <- lookupEnv "BENCH_HOLD_MS"
  return $ case reads (fromMaybe "" v) of
    [(ms, _)] -> Just ms
    _ -> Nothing

-- | The widget operations each platform provides.
data UI = UI
  { selectItem :: Int -> IO (), -- by customer id
    setFields :: [Edit] -> IO (),
    readForm :: IO Values,
    relabel :: Int -> String -> IO (),
    setIdLabel :: String -> IO (),
    idLabelText :: IO String,
    windowTitle :: IO String,
    itemCount :: IO Int,
    itemTextAt :: Int -> IO String, -- by index
    settle :: IO (),
    holdUI :: Int -> IO (),
    closeUI :: IO ()
  }

#if defined(mingw32_HOST_OS)

-- ---- Win32 ----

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
foreign import ccall unsafe "GetStockObject" getStockObject :: CInt -> IO (Ptr ())
foreign import ccall unsafe "SetTimer" setTimer :: HWND -> CUIntPtr -> CUInt -> Ptr () -> IO CUIntPtr
foreign import ccall unsafe "KillTimer" killTimer :: HWND -> CUIntPtr -> IO CInt
foreign import ccall safe "SetWindowTextW" setWindowText :: HWND -> CWString -> IO CInt
foreign import ccall safe "GetWindowTextLengthW" getWindowTextLength :: HWND -> IO CInt
foreign import ccall safe "GetWindowTextW" getWindowText :: HWND -> CWString -> CInt -> IO CInt

wsOverlappedWindow, wsChild, wsVisible, wsBorder, wsVScroll, wsTabStop :: Word32
wsOverlappedWindow = 0x00CF0000
wsChild = 0x40000000
wsVisible = 0x10000000
wsBorder = 0x00800000
wsVScroll = 0x00200000
wsTabStop = 0x00010000

esMultiline, esAutoVScroll, esAutoHScroll, esWantReturn, bsAutoCheckBox, lbsNotify, lbsNoIntegralHeight :: Word32
esMultiline = 0x0004
esAutoVScroll = 0x0040
esAutoHScroll = 0x0080
esWantReturn = 0x1000
bsAutoCheckBox = 0x0003
lbsNotify = 0x0001
lbsNoIntegralHeight = 0x0100

wmSetRedraw, wmSetFont, bmGetCheck, bmSetCheck, lbAddString, lbInsertString, lbDeleteString :: CUInt
wmSetRedraw = 0x000B
wmSetFont = 0x0030
bmGetCheck = 0x00F0
bmSetCheck = 0x00F1
lbAddString = 0x0180
lbInsertString = 0x0181
lbDeleteString = 0x0182

lbSetCurSel, lbGetText, lbGetTextLen, lbGetCount, lbInitStorage :: CUInt
lbSetCurSel = 0x0186
lbGetText = 0x0189
lbGetTextLen = 0x018A
lbGetCount = 0x018B
lbInitStorage = 0x01A8

pumpMessages :: IO ()
pumpMessages = allocaBytes 48 $ \m ->
  let loop = do
        got <- peekMessage m nullPtr 0 0 1 -- PM_REMOVE
        unless (got == 0) $ translateMessage m >> dispatchMessage m >> loop
   in loop

-- | Screenshots only: keep the window up for ms milliseconds with the message loop running.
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

textOf :: HWND -> IO String
textOf hwnd = do
  n <- getWindowTextLength hwnd
  allocaArray (fromIntegral n + 1) $ \buf -> do
    got <- getWindowText hwnd buf (n + 1)
    peekCWStringLen (buf, fromIntegral got)

setText :: HWND -> String -> IO ()
setText hwnd t = () <$ withCWString t (setWindowText hwnd)

crlfToLf, lfToCrlf :: String -> String
crlfToLf ('\r' : '\n' : r) = '\n' : crlfToLf r
crlfToLf (c : r) = c : crlfToLf r
crlfToLf [] = []
lfToCrlf = concatMap (\c -> if c == '\n' then "\r\n" else [c])

itemText :: HWND -> Int -> IO String
itemText box i = do
  n <- sendMessage box lbGetTextLen (fromIntegral i) 0
  allocaArray (fromIntegral n + 1) $ \buf -> do
    got <- sendMessage box lbGetText (fromIntegral i) (fromIntegral (ptrToIntPtr buf))
    peekCWStringLen (buf, fromIntegral got)

makeUI :: [String] -> IO UI
makeUI items = do
  hinst <- getModuleHandle nullPtr
  withCWString "BenchCustomers" $ \cls -> do
    atom <- allocaBytes 80 $ \wc -> do
      fillBytes wc 0 80
      pokeByteOff wc 0 (80 :: Word32) -- cbSize
      pokeByteOff wc 8 defWindowProc -- lpfnWndProc
      pokeByteOff wc 24 hinst -- hInstance
      loadCursor nullPtr (intPtrToPtr 32512) >>= pokeByteOff wc 40 -- hCursor = IDC_ARROW
      pokeByteOff wc 48 (intPtrToPtr 16 :: Ptr ()) -- hbrBackground = COLOR_BTNFACE + 1
      pokeByteOff wc 64 cls -- lpszClassName
      registerClassEx wc
    when (atom == 0) $ ioError (userError "RegisterClassExW failed")
    (width, height) <- allocaBytes 16 $ \rect -> do -- an 800x600 client area
      mapM_ (\(off, v) -> pokeByteOff rect off (v :: CInt)) [(0, 0), (4, 0), (8, 800), (12, 600)]
      _ <- adjustWindowRectEx rect wsOverlappedWindow 0 0
      [l, t, r, b] <- mapM (peekByteOff rect) [0, 4, 8, 12]
      return (r - l, b - t :: CInt)
    window <- withCWString "Customers" $ \t ->
      createWindowEx 0 cls t wsOverlappedWindow minBound minBound width height nullPtr nullPtr hinst nullPtr
    when (window == nullPtr) $ ioError (userError "CreateWindowExW failed")
    font <- getStockObject 17 -- DEFAULT_GUI_FONT
    let child kind text style x y w h = do
          hwnd <- withCWString kind $ \k -> withCWString text $ \s ->
            createWindowEx 0 k s (wsChild .|. wsVisible .|. style) x y w h window nullPtr hinst nullPtr
          when (hwnd == nullPtr) $ ioError (userError ("CreateWindowExW " ++ kind ++ " failed"))
          _ <- sendMessage hwnd wmSetFont (fromIntegral (ptrToWordPtr font)) 0
          return hwnd
        editStyle = wsBorder .|. wsTabStop .|. esAutoHScroll
    list <- child "LISTBOX" "" (wsVScroll .|. wsBorder .|. lbsNotify .|. lbsNoIntegralHeight) 8 8 300 584
    forM_ [("Id", 12), ("Name", 44), ("Email", 76), ("Phone", 108), ("Credit limit", 140), ("Notes", 204)] $ \(t, y) ->
      child "STATIC" t 0 320 y 100 22
    -- fill with redraw off and the storage preallocated (as ui-list does)
    _ <- sendMessage list wmSetRedraw 0 0
    _ <- sendMessage list lbInitStorage (fromIntegral (length items)) (fromIntegral (64 * length items))
    forM_ items $ \item -> withCWString item $ \s -> sendMessage list lbAddString 0 (fromIntegral (ptrToIntPtr s))
    _ <- sendMessage list wmSetRedraw 1 0
    idLabel <- child "STATIC" "" 0 430 12 350 22
    name <- child "EDIT" "" editStyle 430 40 350 24
    email <- child "EDIT" "" editStyle 430 72 350 24
    phone <- child "EDIT" "" editStyle 430 104 350 24
    credit <- child "EDIT" "" editStyle 430 136 350 24
    active <- child "BUTTON" "Active" (bsAutoCheckBox .|. wsTabStop) 430 168 200 24
    notes <- child "EDIT" "" (editStyle .|. esMultiline .|. esAutoVScroll .|. esWantReturn .|. wsVScroll) 430 200 350 200
    _ <- child "BUTTON" "Save" wsTabStop 680 412 100 28
    _ <- showWindow window 1 -- SW_SHOWNORMAL
    _ <- updateWindow window -- returns after WM_PAINT
    pumpMessages -- child controls paint too
    let select i = () <$ sendMessage list lbSetCurSel (fromIntegral (i - 1)) 0 -- also scrolls it into view
        set e = case e of
          EName t -> setText name t
          EEmail t -> setText email t
          EPhone t -> setText phone t
          ECredit t -> setText credit t
          EActive b -> () <$ sendMessage active bmSetCheck (if b then 1 else 0) 0
          ENotes t -> setText notes (lfToCrlf t)
    return
      UI
        { selectItem = select,
          setFields = mapM_ set,
          readForm =
            Values <$> textOf name <*> textOf email <*> textOf phone <*> textOf credit
              <*> ((== 1) <$> sendMessage active bmGetCheck 0 0) <*> (crlfToLf <$> textOf notes),
          relabel = \i n -> do
            _ <- sendMessage list lbDeleteString (fromIntegral (i - 1)) 0
            _ <- withCWString (show i ++ " " ++ n) $ \s -> sendMessage list lbInsertString (fromIntegral (i - 1)) (fromIntegral (ptrToIntPtr s))
            select i,
          setIdLabel = setText idLabel,
          idLabelText = textOf idLabel,
          windowTitle = textOf window,
          itemCount = fromIntegral <$> sendMessage list lbGetCount 0 0,
          itemTextAt = itemText list,
          settle = pumpMessages,
          holdUI = holdWindow window,
          closeUI = destroyWindow window >> pumpMessages
        }

#elif defined(darwin_HOST_OS)

-- ---- AppKit ----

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
foreign import ccall "dynamic" msgOOO :: FunPtr (Id -> Sel -> Id -> Id -> Id -> IO Id) -> Id -> Sel -> Id -> Id -> Id -> IO Id
foreign import ccall "dynamic" msgL_ :: FunPtr (Id -> Sel -> CLong -> IO ()) -> Id -> Sel -> CLong -> IO ()
foreign import ccall "dynamic" msgLO :: FunPtr (Id -> Sel -> CLong -> IO Id) -> Id -> Sel -> CLong -> IO Id
foreign import ccall "dynamic" msgN :: FunPtr (Id -> Sel -> IO CLong) -> Id -> Sel -> IO CLong
foreign import ccall "dynamic" msgLLO :: FunPtr (Id -> Sel -> CLong -> CLong -> IO Id) -> Id -> Sel -> CLong -> CLong -> IO Id
foreign import ccall "dynamic" msgOL_ :: FunPtr (Id -> Sel -> Id -> CLong -> IO ()) -> Id -> Sel -> Id -> CLong -> IO ()
foreign import ccall "dynamic" msgD :: FunPtr (Id -> Sel -> CDouble -> IO Id) -> Id -> Sel -> CDouble -> IO Id
foreign import ccall "dynamic" msgD_ :: FunPtr (Id -> Sel -> CDouble -> IO ()) -> Id -> Sel -> CDouble -> IO ()
foreign import ccall "dynamic" msgOOOO_ :: FunPtr (Id -> Sel -> Id -> Id -> Id -> Id -> IO ()) -> Id -> Sel -> Id -> Id -> Id -> Id -> IO ()
foreign import ccall "dynamic" msgR_
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO ())
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO ()
foreign import ccall "dynamic" msgRO
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO Id)
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> IO Id
foreign import ccall "dynamic" msgInitWindow
  :: FunPtr (Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> CULong -> CULong -> CLong -> IO Id)
  -> Id -> Sel -> CDouble -> CDouble -> CDouble -> CDouble -> CULong -> CULong -> CLong -> IO Id
foreign import ccall "dynamic" msgNextEvent
  :: FunPtr (Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id) -> Id -> Sel -> CULong -> Id -> Id -> CUChar -> IO Id

makeUI :: [String] -> IO UI
makeUI items = do
  objc <- withCString "/usr/lib/libobjc.A.dylib" $ \p -> dlopen p 2 -- RTLD_NOW
  appKit <- withCString "/System/Library/Frameworks/AppKit.framework/AppKit" $ \p -> dlopen p 2
  when (objc == nullPtr || appKit == nullPtr) $ ioError (userError "cannot load libobjc/AppKit")
  let sym name = do
        fp <- withCString name (dlsym objc)
        when (fp == nullFunPtr) $ ioError (userError ("missing " ++ name))
        return fp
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
      sendL_ o s a = sel s >>= \sl -> msgL_ f o sl a
      sendN o s = sel s >>= msgN f o
      alloc k = cls k >>= \c -> send c "alloc"
      initFrame w h o = sel "initWithFrame:" >>= \sl -> msgRO f o sl 0 0 w h
      -- strings cross as explicit UTF-8 bytes
      nsString t = B.useAsCString (utf8 t) $ \c -> cls "NSString" >>= \k -> sendO k "stringWithUTF8String:" (castPtr c)
      hsString o = send o "UTF8String" >>= B.packCString . castPtr >>= return . decodeUtf8
      -- place a view at x, top (measured from the top of the 800x600 content view)
      setFrame v x top w h = sel "setFrame:" >>= \sl -> msgR_ f v sl x (600 - top - h) w h
  app <- cls "NSApplication" >>= \k -> send k "sharedApplication"
  sendL_ app "setActivationPolicy:" 0 -- NSApplicationActivationPolicyRegular
  send_ app "finishLaunching"
  window <- do
    w <- alloc "NSWindow"
    s <- sel "initWithContentRect:styleMask:backing:defer:"
    msgInitWindow f w s 0 0 800 600 15 2 0
  nsString "Customers" >>= sendO_ window "setTitle:"
  content <- send window "contentView"
  let add v x top w h = setFrame v x top w h >> sendO_ content "addSubview:" v >> return v
      label t = nsString t >>= \s -> cls "NSTextField" >>= \k -> sendO k "labelWithString:" s
      editField = nsString "" >>= \s -> cls "NSTextField" >>= \k -> sendO k "textFieldWithString:" s
      button kind t = do
        s <- nsString t
        k <- cls "NSButton"
        sl <- sel kind
        msgOOO f k sl s nullPtr nullPtr
  -- the list: an NSTableView whose column is bound to an NSArrayController (as in ui-list)
  array <- cls "NSMutableArray" >>= \k -> sel "arrayWithCapacity:" >>= \s -> msgLO f k s (fromIntegral (length items))
  mapM_ (\t -> nsString t >>= sendO_ array "addObject:") items
  controller <- alloc "NSArrayController" >>= \c -> sendO c "initWithContent:" array
  table <- alloc "NSTableView" >>= initFrame 300 584
  column <- nsString "item" >>= \ident -> alloc "NSTableColumn" >>= \c -> sendO c "initWithIdentifier:" ident
  sel "setWidth:" >>= \s -> msgD_ f column s 280
  sendO_ table "addTableColumn:" column
  sendO_ table "setHeaderView:" nullPtr
  do
    binding <- nsString "value"
    keyPath <- nsString "arrangedObjects.self"
    s <- sel "bind:toObject:withKeyPath:options:"
    msgOOOO_ f column s binding controller keyPath nullPtr
  scroll <- alloc "NSScrollView" >>= initFrame 300 584
  sendL_ scroll "setHasVerticalScroller:" 1
  sendO_ scroll "setDocumentView:" table
  _ <- add scroll 8 8 300 584
  forM_ [("Id", 12), ("Name", 44), ("Email", 76), ("Phone", 108), ("Credit limit", 140), ("Notes", 204)] $ \(t, top) ->
    label t >>= \v -> add v 320 top 100 22
  -- the notes: a multi-line NSTextView in a scroll view
  notes <- alloc "NSTextView" >>= initFrame 350 200
  notesScroll <- alloc "NSScrollView" >>= initFrame 350 200
  sendL_ notesScroll "setHasVerticalScroller:" 1
  sendO_ notesScroll "setDocumentView:" notes
  _ <- add notesScroll 430 200 350 200
  _ <- button "buttonWithTitle:target:action:" "Save" >>= \v -> add v 680 412 100 28
  idLabel <- label "" >>= \v -> add v 430 12 350 22
  name <- editField >>= \v -> add v 430 40 350 24
  email <- editField >>= \v -> add v 430 72 350 24
  phone <- editField >>= \v -> add v 430 104 350 24
  credit <- editField >>= \v -> add v 430 136 350 24
  active <- button "checkboxWithTitle:target:action:" "Active" >>= \v -> add v 430 168 200 24
  sendO_ window "makeKeyAndOrderFront:" nullPtr
  send_ window "display" -- draws the window now
  let setText v t = nsString t >>= sendO_ v "setStringValue:"
      textOf v = send v "stringValue" >>= hsString
      select i = do
        indexSet <- cls "NSIndexSet" >>= \k -> sel "indexSetWithIndex:" >>= \s -> msgLO f k s (fromIntegral (i - 1))
        sel "selectRowIndexes:byExtendingSelection:" >>= \s -> msgOL_ f table s indexSet 0
        sendL_ table "scrollRowToVisible:" (fromIntegral (i - 1))
      set e = case e of
        EName t -> setText name t
        EEmail t -> setText email t
        EPhone t -> setText phone t
        ECredit t -> setText credit t
        EActive b -> sendL_ active "setState:" (if b then 1 else 0)
        ENotes t -> nsString t >>= sendO_ notes "setString:"
  return
    UI
      { selectItem = select,
        setFields = mapM_ set,
        readForm =
          Values <$> textOf name <*> textOf email <*> textOf phone <*> textOf credit
            <*> ((== 1) <$> sendN active "state") <*> (send notes "string" >>= hsString),
        relabel = \i n -> do
          sendL_ controller "removeObjectAtArrangedObjectIndex:" (fromIntegral (i - 1))
          s <- nsString (show i ++ " " ++ n)
          sel "insertObject:atArrangedObjectIndex:" >>= \sl -> msgOL_ f controller sl s (fromIntegral (i - 1))
          select i,
        setIdLabel = setText idLabel,
        idLabelText = textOf idLabel,
        windowTitle = send window "title" >>= hsString,
        itemCount = fromIntegral <$> sendN table "numberOfRows",
        itemTextAt = \r -> sel "preparedCellAtColumn:row:" >>= \s -> msgLLO f table s 0 (fromIntegral r) >>= textOf,
        settle = send_ window "displayIfNeeded",
        holdUI = \ms -> do
          -- Screenshots only: run the AppKit event loop for ms milliseconds.
          date <- cls "NSDate" >>= \k -> sel "dateWithTimeIntervalSinceNow:" >>= \s -> msgD f k s (fromIntegral ms / 1000)
          mode <- nsString "kCFRunLoopDefaultMode"
          next <- sel "nextEventMatchingMask:untilDate:inMode:dequeue:"
          let loop = do
                event <- msgNextEvent f app next maxBound date mode 1
                unless (event == nullPtr) $ sendO_ app "sendEvent:" event >> loop -- nil: time is up
          loop,
        closeUI = send_ window "close"
      }

#else

makeUI :: [String] -> IO UI
makeUI _ = ioError (userError "biz-desktop: no list, edit or check-box controls on this OS (Xlib has no widgets)")

#endif

-- ---- the flow (both platforms) ----

run :: HC.Manager -> Int -> [J] -> J -> IO ()
run manager port customers edits = do
  ui <- makeUI [show (int "id" c) ++ " " ++ str "name" c | c <- customers]
  let a = fromMaybe (error "no a") (field "a" edits)
      b = fromMaybe (error "no b") (field "b" edits)
      aid = fromInteger (int "id" a) :: Int
      bid = fromInteger (int "id" b) :: Int
      editsAt k e = maybe [] editsOf (field k e)
      -- `request` is the HTTP client (customer A) or the raw socket (customer B)
      save request i = do
        v <- readForm ui
        unless (null (validate v)) $ ioError (userError ("customer " ++ show i ++ ": valid edit failed validation"))
        (status, _) <- request port "PUT" ("/customers/" ++ show i) (Just (bodyFor i v))
        relabel ui i (vName v)
        return status
  -- customer A
  selectItem ui aid
  setIdLabel ui (show aid)
  setFields ui (recordEdits (customers !! (aid - 1)))
  setFields ui (editsAt "invalid" a)
  aErrors <- validate <$> readForm ui
  setFields ui (editsAt "valid" a)
  aStatus <- save (clientRequest manager) aid
  -- customer B: loaded again from the server
  selectItem ui bid
  (status, body) <- rawRequest port "GET" ("/customers/" ++ show bid) Nothing
  when (status /= 200) $ ioError (userError ("GET /customers/" ++ show bid ++ ": status " ++ show status))
  record <- maybe (ioError (userError "invalid record JSON")) return (parseJson body)
  setIdLabel ui (show (int "id" record))
  setFields ui (recordEdits record)
  setFields ui (editsAt "valid" b)
  bStatus <- save rawRequest bid
  settle ui
  -- read everything back from the widgets
  v <- readForm ui
  title <- windowTitle ui
  count <- itemCount ui
  listA <- itemTextAt ui (aid - 1)
  listB <- itemTextAt ui (bid - 1)
  formId <- idLabelText ui
  let out =
        [ "window=" ++ title,
          "customers=" ++ show count,
          "a.id=" ++ show aid,
          "a.errors=" ++ intercalate "," aErrors,
          "a.status=" ++ show aStatus,
          "b.id=" ++ show bid,
          "b.status=" ++ show bStatus,
          "list.a=" ++ listA,
          "list.b=" ++ listB,
          "form.id=" ++ formId,
          "form.name=" ++ vName v,
          "form.email=" ++ vEmail v,
          "form.phone=" ++ vPhone v,
          "form.credit_limit=" ++ vCredit v,
          "form.active=" ++ (if vActive v then "true" else "false"),
          "form.notes=" ++ vNotes v
        ]
  hSetBinaryMode stdout True
  B.hPut stdout (utf8 (concatMap (\l -> escapeOutput l ++ "\n") out))
  hFlush stdout
  -- Screenshots only (bench shots): keep the window up with the event loop running.
  holdMs >>= maybe (return ()) (holdUI ui)
  closeUI ui

main :: IO ()
main = do
  [portText, editsPath] <- take 2 <$> getArgs
  let port = read portText
  edits <- B.readFile editsPath >>= maybe (ioError (userError "invalid edits JSON")) return . parseJson . decodeUtf8
  manager <- HC.newManager HC.defaultManagerSettings
  (status, body) <- clientRequest manager port "GET" "/customers" Nothing
  when (status /= 200) $ ioError (userError ("GET /customers: status " ++ show status))
  customers <- case parseJson body >>= field "customers" of
    Just (JArr cs) -> return cs
    _ -> ioError (userError "no customers array")
  run manager port customers edits
