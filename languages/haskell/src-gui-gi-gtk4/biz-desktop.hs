{-# LANGUAGE CPP #-}
-- Task: biz-desktop - customer records desktop client: load customers from the records server,
-- show them in a list and an edit form, validate and save two edits, read the widgets back.
--
-- GUI (third-party variant gui-gi-gtk4): GTK 4 through gi-gtk4 4.0.13 (haskell-gi bindings
-- generated at build time from GTK's GObject-introspection data; Hackage). GTK itself comes from
-- the system: MSYS2 UCRT64 on Windows, Homebrew on macOS, apt on Linux, so this runs on Linux
-- too. The flow (`run`) is the standard-library version's; makeUI builds the same UI record
-- from GTK widgets: a GtkListView over a GtkStringList of "<id> <name>" items with a
-- GtkSingleSelection (a GtkSignalListItemFactory gives each visible row a GtkLabel), GtkLabels,
-- GtkEntry fields, a GtkCheckButton, a GtkTextView in a GtkScrolledWindow for the notes and a
-- Save GtkButton. Values go in with gtk_editable_set_text / gtk_check_button_set_active /
-- gtk_text_buffer_set_text and come back with the matching getters; a list item is renamed with
-- gtk_string_list_splice and read back with gtk_string_list_get_string. There is no
-- GtkApplication: gtk_init and GLib's default main context driven directly; "painted" is the
-- window's GdkFrameClock `after-paint` signal. The Save step is the function the Save button
-- would run, called directly (as a UI test would), so no input events are synthesised.
--
-- HTTP: GHC's boot packages have no HTTP client (http-client and network are third-party), so as
-- the spec allows for such languages BOTH customers go over the raw path: hand-written HTTP/1.1
-- requests ("Connection: close", Content-Length bodies) on TCP sockets of the operating system
-- (Winsock / BSD sockets through the FFI, as in http.hs), one connection per request. JSON is
-- parsed and written by small hand-written routines; request bodies carry non-ASCII text as raw
-- UTF-8. With BENCH_HOLD_MS set (for screenshots only) the window stays up after the output with
-- GLib's main loop running (a GLib timeout).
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
import System.Environment (getArgs, lookupEnv)
import System.IO (hFlush, hSetBinaryMode, hSetEncoding, stderr, stdout)
import qualified System.IO as IO
import Control.Monad (zipWithM_)
import Data.IORef
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified GI.GLib as GLib
import qualified GI.GObject as GObject
import qualified GI.Gdk as Gdk
import qualified GI.Gio as Gio
import qualified GI.Gtk as Gtk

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

-- ---- GTK 4 ----

makeUI :: [String] -> IO UI
makeUI items = do
  Gtk.init
  win <- Gtk.windowNew
  Gtk.windowSetTitle win (Just (T.pack "Customers"))
  Gtk.windowSetDefaultSize win 800 600
  -- the list: all items in one gtk_string_list_new call
  -- gtk_single_selection_new and gtk_list_view_new take over their model (transfer full), so the
  -- model and the selection are fetched back from the view below before they are used again
  initialModel <- Gtk.stringListNew (Just (map T.pack items))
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
  list <- Gtk.listViewNew (Just initialSelection) (Just factory)
  selection <- Gtk.listViewGetModel list >>= maybe (fail "list without model") (Gtk.unsafeCastTo Gtk.SingleSelection)
  model <- Gtk.singleSelectionGetModel selection >>= maybe (fail "selection without model") (Gtk.unsafeCastTo Gtk.StringList)
  listScroll <- Gtk.scrolledWindowNew
  Gtk.scrolledWindowSetChild listScroll (Just list)
  Gtk.widgetSetSizeRequest listScroll 300 (-1)
  -- the form: labels in column 0, widgets in column 1
  form <- Gtk.gridNew
  Gtk.gridSetRowSpacing form 8
  Gtk.gridSetColumnSpacing form 12
  let place w col row = Gtk.gridAttach form w col row 1 1
      caption t row = Gtk.labelNew (Just t) >>= \l -> Gtk.labelSetXalign l 0 >> place l 0 row
      entry row = do
        e <- Gtk.entryNew
        Gtk.widgetSetHexpand e True
        place e 1 row
        return e
  zipWithM_ caption (map T.pack ["Id", "Name", "Email", "Phone", "Credit limit", "", "Notes"]) [0 ..]
  idLabel <- Gtk.labelNew Nothing
  Gtk.labelSetXalign idLabel 0
  place idLabel 1 0
  name <- entry 1
  email <- entry 2
  phone <- entry 3
  credit <- entry 4
  active <- Gtk.checkButtonNewWithLabel (Just (T.pack "Active"))
  place active 1 5
  notes <- Gtk.textViewNew
  notesScroll <- Gtk.scrolledWindowNew
  Gtk.scrolledWindowSetChild notesScroll (Just notes)
  Gtk.widgetSetSizeRequest notesScroll 350 200
  place notesScroll 1 6
  save <- Gtk.buttonNewWithLabel (T.pack "Save")
  Gtk.widgetSetHalign save Gtk.AlignEnd
  place save 1 7
  body <- Gtk.boxNew Gtk.OrientationHorizontal 12
  mapM_ (\set -> set body 8) [Gtk.widgetSetMarginTop, Gtk.widgetSetMarginBottom, Gtk.widgetSetMarginStart, Gtk.widgetSetMarginEnd]
  Gtk.boxAppend body listScroll
  Gtk.boxAppend body form
  Gtk.windowSetChild win (Just body)
  Gtk.windowPresent win
  waitPainted win
  buffer <- Gtk.textViewGetBuffer notes
  let select i = do
        Gtk.singleSelectionSetSelected selection (fromIntegral (i - 1))
        Gtk.listViewScrollTo list (fromIntegral (i - 1)) [] Nothing
      setText e t = Gtk.editableSetText e (T.pack t)
      textOf e = T.unpack <$> Gtk.editableGetText e
      set e = case e of
        EName t -> setText name t
        EEmail t -> setText email t
        EPhone t -> setText phone t
        ECredit t -> setText credit t
        EActive b -> Gtk.checkButtonSetActive active b
        ENotes t -> Gtk.textBufferSetText buffer (T.pack t) (-1)
      notesText = do
        start <- Gtk.textBufferGetStartIter buffer
        end <- Gtk.textBufferGetEndIter buffer
        T.unpack <$> Gtk.textBufferGetText buffer start end False
  return
    UI
      { selectItem = select,
        setFields = mapM_ set,
        readForm = Values <$> textOf name <*> textOf email <*> textOf phone <*> textOf credit <*> Gtk.checkButtonGetActive active <*> notesText,
        relabel = \i n -> Gtk.stringListSplice model (fromIntegral (i - 1)) 1 (Just [T.pack (show i ++ " " ++ n)]) >> select i,
        setIdLabel = Gtk.labelSetText idLabel . T.pack,
        idLabelText = T.unpack <$> Gtk.labelGetText idLabel,
        windowTitle = maybe "" T.unpack <$> Gtk.windowGetTitle win,
        itemCount = fromIntegral <$> Gio.listModelGetNItems model,
        itemTextAt = \k -> maybe "" T.unpack <$> Gtk.stringListGetString model (fromIntegral k),
        -- the rename (a splice) drops the list's scroll position; after one frame the rows are
        -- laid out again, so the selection is scrolled into view then and painted once more
        settle = do
          waitPainted win
          k <- Gtk.singleSelectionGetSelected selection
          Gtk.listViewScrollTo list k [] Nothing
          waitPainted win,
        holdUI = holdFor,
        closeUI = closeWindow win
      }

-- | Keeps the window up for that many milliseconds with GLib's main loop running.
holdFor :: Int -> IO ()
holdFor ms = do
  up <- newIORef False
  _ <- GLib.timeoutAdd GLib.PRIORITY_DEFAULT (fromIntegral ms) (writeIORef up True >> return False)
  spinUntil up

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

-- | Destroys the window and lets GTK finish what that queued.
closeWindow :: Gtk.Window -> IO ()
closeWindow win = do
  Gtk.windowDestroy win
  let drain = GLib.mainContextPending Nothing >>= \p -> when p (GLib.mainContextIteration Nothing False >> drain)
  drain

-- ---- the flow ----

run :: Int -> [J] -> J -> IO ()
run port customers edits = do
  ui <- makeUI [show (int "id" c) ++ " " ++ str "name" c | c <- customers]
  let a = fromMaybe (error "no a") (field "a" edits)
      b = fromMaybe (error "no b") (field "b" edits)
      aid = fromInteger (int "id" a) :: Int
      bid = fromInteger (int "id" b) :: Int
      editsAt k e = maybe [] editsOf (field k e)
      save i = do
        v <- readForm ui
        unless (null (validate v)) $ ioError (userError ("customer " ++ show i ++ ": valid edit failed validation"))
        (status, _) <- rawRequest port "PUT" ("/customers/" ++ show i) (Just (bodyFor i v))
        relabel ui i (vName v)
        return status
  -- customer A
  selectItem ui aid
  setIdLabel ui (show aid)
  setFields ui (recordEdits (customers !! (aid - 1)))
  setFields ui (editsAt "invalid" a)
  aErrors <- validate <$> readForm ui
  setFields ui (editsAt "valid" a)
  aStatus <- save aid
  -- customer B: loaded again from the server
  selectItem ui bid
  (status, body) <- rawRequest port "GET" ("/customers/" ++ show bid) Nothing
  when (status /= 200) $ ioError (userError ("GET /customers/" ++ show bid ++ ": status " ++ show status))
  record <- maybe (ioError (userError "invalid record JSON")) return (parseJson body)
  setIdLabel ui (show (int "id" record))
  setFields ui (recordEdits record)
  setFields ui (editsAt "valid" b)
  bStatus <- save bid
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
  hSetEncoding stderr IO.utf8 -- GHC and haskell-gi error messages contain non-ASCII characters
  [portText, editsPath] <- take 2 <$> getArgs
  let port = read portText
  edits <- B.readFile editsPath >>= maybe (ioError (userError "invalid edits JSON")) return . parseJson . decodeUtf8
  (status, body) <- rawRequest port "GET" "/customers" Nothing
  when (status /= 200) $ ioError (userError ("GET /customers: status " ++ show status))
  customers <- case parseJson body >>= field "customers" of
    Just (JArr cs) -> return cs
    _ -> ioError (userError "no customers array")
  run port customers edits
