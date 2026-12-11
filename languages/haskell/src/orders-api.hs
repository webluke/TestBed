{-# LANGUAGE CPP #-}
-- Task: orders-api - JSON REST service for orders with a status workflow and an append-only
-- journal that is replayed on start-up.
--
-- Approach: a hand-written HTTP/1.1 server on the operating system's sockets, called through the
-- FFI that is part of Haskell 2010 and `base` (as in http.hs and biz-web.hs): one request at a
-- time, read the head up to the blank line and Content-Length bytes of body, route, answer with
-- Content-Length and "Connection: close". Serving one request at a time makes every change
-- atomic for free: apply it, write its journal line and hFlush (the bytes reach the OS; no
-- fsync), then answer. So ids are dense and the journal order is the change order.
--
-- Request bodies must be valid UTF-8 and are parsed by a strict hand-written RFC 8259 parser; a
-- number is an integer only when its text has no fraction and no exponent (so 2.0 and 2e0 are
-- not integers). On start-up the journal is replayed line by line (a last line without a
-- newline is ignored) with the same parser. Responses are serialised by hand with a Builder in
-- the spec's field order. State lives in IORefs holding Data.Map maps (containers).
module Main (main) where

import Control.Exception (SomeException, try)
import Control.Monad (unless, when)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString.Unsafe as BU
import Data.Char (chr, isDigit, ord)
import Data.IORef
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Word (Word16, Word8)
import Foreign.C.Types
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (Ptr, castPtr, nullPtr, plusPtr)
import Foreign.Storable (pokeByteOff)
import System.Directory (doesFileExist)
import System.Environment (getArgs)
import System.Exit (exitSuccess)
import System.IO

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

-- ---- UTF-8 ----

-- | Decode UTF-8; an invalid or truncated sequence becomes one U+FFFD (or `bad`) and decoding goes on
-- after its first byte.
decodeUtf8 :: B.ByteString -> String
decodeUtf8 = decodeUtf8With '\xFFFD'

decodeUtf8With :: Char -> B.ByteString -> String
decodeUtf8With bad bs = go 0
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
      | otherwise = bad : go (i + 1)
      where
        b = at i

-- ---- JSON (strict RFC 8259; used for the customers file, request bodies and the journal) ----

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

-- | Strict UTF-8: Nothing for any invalid sequence. The lenient decoder above never produces a
-- surrogate from valid input, so a surrogate as the replacement marks an error.
decodeStrict :: B.ByteString -> Maybe String
decodeStrict bs = let s = decodeUtf8With '\xDFFF' bs in if '\xDFFF' `elem` s then Nothing else Just s

-- ---- state ----

data Order = Order
  { oId :: !Integer,
    oCustomer :: !Integer,
    oStatus :: !String,
    oLines :: [(String, Integer)],
    oTotal :: !Integer
  }

data State = State
  { customerIds :: S.Set Integer,
    orders :: IORef (M.Map Integer Order),
    byCustomer :: IORef (M.Map Integer [Integer]), -- order ids, newest first
    nextId :: IORef Integer,
    journal :: Handle
  }

orderJson :: Order -> BB.Builder
orderJson o =
  BB.string7 "{\"id\":" <> BB.integerDec (oId o) <> BB.string7 ",\"customer_id\":" <> BB.integerDec (oCustomer o)
    <> BB.string7 ",\"status\":\"" <> BB.stringUtf8 (oStatus o) <> BB.string7 "\",\"lines\":["
    <> commas [BB.string7 "{\"sku\":\"" <> BB.stringUtf8 sku <> BB.string7 "\",\"qty\":" <> BB.integerDec q <> BB.char7 '}' | (sku, q) <- oLines o]
    <> BB.string7 "],\"total_qty\":" <> BB.integerDec (oTotal o) <> BB.char7 '}'

commas :: [BB.Builder] -> BB.Builder
commas [] = mempty
commas (x : xs) = x <> foldMap (BB.char7 ',' <>) xs

applyCreate :: State -> Order -> IO ()
applyCreate st o = do
  modifyIORef' (orders st) (M.insert (oId o) o)
  modifyIORef' (byCustomer st) (M.insertWith (++) (oCustomer o) [oId o])
  modifyIORef' (nextId st) (max (oId o + 1))

writeJournal :: State -> BB.Builder -> IO ()
writeJournal st line = BB.hPutBuilder (journal st) (line <> BB.char7 '\n') >> hFlush (journal st) -- no fsync

replay :: State -> FilePath -> IO ()
replay st path = do
  exists <- doesFileExist path
  when exists $ do
    bytes <- B.readFile path
    let pieces = BC.split '\n' bytes
        complete = if null pieces then [] else init pieces -- a last line without \n is ignored
    mapM_ entry complete
  where
    bad = ioError (userError "corrupt journal line")
    int k v = case field k v of Just (JInt n) -> return n; _ -> bad
    text k v = case field k v of Just (JStr t) -> return t; _ -> bad
    entry line = case decodeStrict line >>= parseJson of
      Nothing -> bad
      Just e -> do
        op <- text "op" e
        if op == "create"
          then do
            o <- maybe bad return (field "order" e)
            i <- int "id" o
            c <- int "customer_id" o
            s <- text "status" o
            ls <- case field "lines" o of
              Just (JArr ls) -> mapM (\l -> (,) <$> text "sku" l <*> int "qty" l) ls
              _ -> bad
            t <- int "total_qty" o
            applyCreate st (Order i c s ls t)
          else do
            i <- int "id" e
            s <- text "status" e
            modifyIORef' (orders st) (M.adjust (\o -> o {oStatus = s}) i)

-- ---- request checks ----

-- | ^[A-Z]{3}-[0-9]{4}$, ASCII only.
isSku :: String -> Bool
isSku s = case s of
  [a, b, c, '-', d, e, f, g] -> all (\x -> x >= 'A' && x <= 'Z') [a, b, c] && all isDigit [d, e, f, g]
  _ -> False

-- | Left (status, error code) for a rejected request, or Right (customer id, lines).
checkOrder :: State -> B.ByteString -> Either (Int, String) (Integer, [(String, Integer)])
checkOrder st body = case decodeStrict body >>= parseJson of
  Just req@(JObj _)
    | Just (JInt cid) <- field "customer_id" req,
      Just (JArr ls) <- field "lines" req,
      Just lines' <- mapM line ls ->
        if not (S.member cid (customerIds st))
          then Left (422, "unknown_customer")
          else
            if length lines' < 1 || length lines' > 50
              then Left (422, "invalid_lines")
              else case concatMap lineError lines' of
                e : _ -> Left (422, e)
                [] -> Right (cid, lines')
  _ -> Left (400, "bad_request")
  where
    line l@(JObj _) | Just (JStr sku) <- field "sku" l, Just (JInt q) <- field "qty" l = Just (sku, q)
    line _ = Nothing
    lineError (sku, q)
      | not (isSku sku) = ["invalid_sku"]
      | q < 1 || q > 999 = ["invalid_qty"]
      | otherwise = []

transitions :: [(String, String)]
transitions = [("new", "paid"), ("paid", "shipped"), ("new", "cancelled")]

-- ---- HTTP ----

-- | Read one request: (method, target, body); Nothing if the peer closed early.
readRequest :: Sock -> IO (Maybe (B.ByteString, B.ByteString, B.ByteString))
readRequest s = go B.empty
  where
    go acc = case B.breakSubstring (BC.pack "\r\n\r\n") acc of
      (headBytes, rest) | not (B.null rest) -> body headBytes (B.drop 4 rest)
      _ -> recvSome s 65536 >>= \chunk -> if B.null chunk then return Nothing else go (B.append acc chunk)
    body headBytes rest = do
      let ls = BC.lines (BC.filter (/= '\r') headBytes)
          len =
            sum
              [ maybe 0 fst (BC.readInt (BC.dropWhile (== ' ') (B.drop 1 v)))
              | l <- drop 1 ls,
                let (k, v) = BC.break (== ':') l,
                BC.map lower k == BC.pack "content-length"
              ]
          fill acc
            | B.length acc >= len = return (Just (B.take len acc))
            | otherwise = recvSome s 65536 >>= \c -> if B.null c then return Nothing else fill (B.append acc c)
      case BC.words (if null ls then B.empty else head ls) of
        (m : t : _) -> fmap (\b -> (m, t, b)) <$> fill rest
        _ -> return Nothing
    lower c = if c >= 'A' && c <= 'Z' then chr (ord c + 32) else c

respond :: Sock -> Int -> String -> Maybe String -> BL.ByteString -> IO ()
respond s status contentType location body =
  sendAll s $
    BL.toStrict $
      BB.toLazyByteString $
        BB.string7 ("HTTP/1.1 " ++ show status ++ " " ++ reason ++ "\r\nContent-Type: " ++ contentType ++ "\r\n")
          <> maybe mempty (\l -> BB.string7 ("Location: " ++ l ++ "\r\n")) location
          <> BB.string7 "Content-Length: " <> BB.int64Dec (BL.length body) <> BB.string7 "\r\nConnection: close\r\n\r\n"
          <> BB.lazyByteString body
  where
    reason = case status of
      200 -> "OK"
      201 -> "Created"
      400 -> "Bad Request"
      409 -> "Conflict"
      422 -> "Unprocessable Content"
      _ -> "Not Found"

allDigits :: String -> Bool
allDigits s = not (null s) && all isDigit s

-- | The last value of a key in an a=b&c=d query string (no decoding needed for the digits
-- checked here); a key without '=' has the value "".
queryValue :: B.ByteString -> String -> String -> String
queryValue query key def =
  case [BC.unpack (B.drop 1 v) | pair <- BC.split '&' query, let (k, v) = BC.break (== '=') pair, BC.unpack k == key] of
    [] -> def
    vs -> last vs

-- | Serve one request. Returns True when the server is to shut down.
handle :: State -> Sock -> IO Bool
handle st s = do
  req <- readRequest s
  case req of
    Nothing -> return False
    Just (method, target, body) -> do
      let (path, q) = BC.break (== '?') target
          segs = map BC.unpack (BC.split '/' path)
          json status b loc = False <$ respond s status "application/json" loc (BB.toLazyByteString b)
          err status code = json status (BB.string7 ("{\"error\":\"" ++ code ++ "\"}")) Nothing
          pathId t = if allDigits t then Just (read t :: Integer) else Nothing
      case BC.unpack method of
        "GET"
          | path == BC.pack "/shutdown" -> True <$ respond s 200 "text/plain" Nothing (BL.fromStrict (BC.pack "bye"))
          | [_, "orders", t] <- segs -> do
              os <- readIORef (orders st)
              case pathId t >>= (`M.lookup` os) of
                Just o -> json 200 (orderJson o) Nothing
                Nothing -> err 404 "not_found"
          | [_, "customers", t, "orders"] <- segs -> do
              let limit = queryValue (B.drop 1 q) "limit" "10"
              case pathId t of
                Just cid | S.member cid (customerIds st) ->
                  if allDigits limit && read limit >= (1 :: Integer) && read limit <= 100
                    then do
                      ids <- M.findWithDefault [] cid <$> readIORef (byCustomer st)
                      os <- readIORef (orders st)
                      json 200 (BB.string7 "{\"customer_id\":" <> BB.integerDec cid <> BB.string7 ",\"orders\":["
                                  <> commas [orderJson (os M.! i) | i <- take (read limit) ids] <> BB.string7 "]}") Nothing
                    else err 400 "bad_request"
                _ -> err 404 "not_found"
          | otherwise -> err 404 "not_found"
        "POST"
          | target == BC.pack "/orders" -> case checkOrder st body of
              Left (status, code) -> err status code
              Right (cid, ls) -> do
                i <- readIORef (nextId st)
                let o = Order i cid "new" ls (sum (map snd ls))
                applyCreate st o
                writeJournal st (BB.string7 "{\"op\":\"create\",\"order\":" <> orderJson o <> BB.char7 '}')
                json 201 (orderJson o) (Just ("/orders/" ++ show i))
        "PATCH"
          | B.null q, [_, "orders", t] <- segs -> do
              os <- readIORef (orders st)
              case pathId t >>= \i -> fmap ((,) i) (M.lookup i os) of
                Nothing -> err 404 "not_found"
                Just (i, o) -> case decodeStrict body >>= parseJson of
                  Just r@(JObj _)
                    | Just (JStr status) <- field "status" r,
                      status `elem` ["new", "paid", "shipped", "cancelled"] ->
                        if (oStatus o, status) `elem` transitions
                          then do
                            let o' = o {oStatus = status}
                            modifyIORef' (orders st) (M.insert i o')
                            writeJournal st (BB.string7 "{\"op\":\"status\",\"id\":" <> BB.integerDec i
                                               <> BB.string7 ",\"status\":\"" <> BB.string7 status <> BB.string7 "\"}")
                            json 200 (orderJson o') Nothing
                          else err 409 "invalid_transition"
                  _ -> err 400 "bad_request"
        _ -> err 404 "not_found" -- any other method or path (its body was read)

main :: IO ()
main = do
  [portText, customersPath, journalPath] <- take 3 <$> getArgs
  doc <- B.readFile customersPath >>= maybe (ioError (userError "invalid customers JSON")) return . (\b -> parseJson (decodeUtf8 b))
  let ids = case field "customers" doc of
        Just (JArr cs) -> S.fromList [i | c <- cs, Just (JInt i) <- [field "id" c]]
        _ -> S.empty
  st0 <- State ids <$> newIORef M.empty <*> newIORef M.empty <*> newIORef 1 <*> return stdout
  replay st0 journalPath
  h <- openBinaryFile journalPath AppendMode
  hSetBuffering h (BlockBuffering Nothing)
  let st = st0 {journal = h}
  server <- S.size ids `seq` listenOn (read portText)
  let loop = do
        c <- acceptConn server
        result <- try (handle st c)
        _ <- closeSock c
        case result of
          Right True -> hClose h >> exitSuccess
          Right False -> loop
          Left e -> hPutStrLn stderr ("orders-api: " ++ show (e :: SomeException)) >> loop
  loop
