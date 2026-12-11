{-# LANGUAGE CPP #-}
-- Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
-- urlencoded posts, 303 after a save, 422 with errors).
--
-- Approach: a hand-written HTTP/1.1 server on the operating system's sockets, called through the
-- FFI that is part of Haskell 2010 and `base` (Winsock on Windows, the C library's BSD sockets
-- on Linux and macOS; see http.hs: GHC's boot packages have no networking and the `network`
-- package is third-party). One request at a time, which the spec allows: accept, read the head
-- up to the blank line and Content-Length bytes of body, route, answer with Content-Length and
-- "Connection: close", close. With one request at a time no state can be corrupted by
-- concurrent requests, so the customers live in a plain IOArray indexed by id.
--
-- The customers file is parsed at start-up by a small hand-written JSON parser over the decoded
-- text. A Haskell Char is a Unicode code point, so `length` of a decoded name counts code points
-- as the validation rule requires. Form bodies and query strings are decoded as browsers encode
-- them ("+" -> space, %XX -> byte, then UTF-8 with U+FFFD for invalid bytes); the last value of
-- a repeated key wins (Data.Map.fromList keeps the last). Pages are built with a ByteString
-- Builder; every text from the data goes through htmlEscape. /shutdown answers "bye", closes
-- the connection and ends the process (code 0).
module Main (main) where

import Control.Exception (SomeException, try)
import Control.Monad (forM_, unless, when)
import Data.Array.IO (IOArray, getBounds, newListArray, readArray, writeArray)
import Data.Bits (shiftR, (.&.), (.|.), shiftL)
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString.Unsafe as BU
import Data.Char (chr, isDigit, ord)
import qualified Data.Map.Strict as M
import Data.Word (Word16, Word8)
import Foreign.C.Types
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (Ptr, castPtr, nullPtr, plusPtr)
import Foreign.Storable (pokeByteOff)
import System.Environment (getArgs)
import System.Exit (exitSuccess)
import System.IO (hPutStrLn, stderr)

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

-- ---- JSON (strict RFC 8259; only what the customers file needs is used) ----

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

-- ---- customers ----

data Customer = Customer
  { cName, cEmail, cPhone :: String,
    cLimit :: !Integer,
    cActive :: !Bool,
    cNotes :: String
  }

loadCustomers :: FilePath -> IO [Customer]
loadCustomers path = do
  bytes <- B.readFile path
  doc <- maybe (ioError (userError "invalid customers JSON")) return (parseJson (decodeUtf8 bytes))
  let text k c = case field k c of Just (JStr s) -> s; _ -> error ("customer without " ++ k)
      one c =
        Customer
          { cName = text "name" c, cEmail = text "email" c, cPhone = text "phone" c,
            cLimit = case field "credit_limit" c of Just (JInt v) -> v; _ -> error "customer without credit_limit",
            cActive = case field "active" c of Just (JBool v) -> v; _ -> False,
            cNotes = text "notes" c
          }
  case field "customers" doc of
    Just (JArr cs) -> return (map one cs)
    _ -> ioError (userError "no customers array")

-- ---- HTML, forms, validation ----

htmlEscape :: String -> BB.Builder
htmlEscape = foldMap esc
  where
    esc '&' = BB.string7 "&amp;"
    esc '<' = BB.string7 "&lt;"
    esc '>' = BB.string7 "&gt;"
    esc '"' = BB.string7 "&quot;"
    esc '\'' = BB.string7 "&#x27;"
    esc c = BB.charUtf8 c

-- | Browser form decoding: + -> space, %XX -> byte, then the bytes as UTF-8.
urlDecode :: B.ByteString -> String
urlDecode s = decodeUtf8 (B.pack (go 0))
  where
    n = B.length s
    at i = BU.unsafeIndex s i
    hexv w
      | w >= 48 && w <= 57 = Just (w - 48)
      | w >= 65 && w <= 70 = Just (w - 55)
      | w >= 97 && w <= 102 = Just (w - 87)
      | otherwise = Nothing
    go i
      | i >= n = []
      | at i == 43 = 32 : go (i + 1)
      | at i == 37, i + 3 <= n, Just h <- hexv (at (i + 1)), Just l <- hexv (at (i + 2)) = h * 16 + l : go (i + 3)
      | otherwise = at i : go (i + 1)

-- | The decoded key=value pairs; a repeated key keeps its last value, a key without '=' maps to "".
parsePairs :: B.ByteString -> M.Map String String
parsePairs s =
  M.fromList
    [ (urlDecode k, if B.null v then "" else urlDecode (B.drop 1 v))
    | pair <- BC.split '&' s,
      not (B.null pair),
      let (k, v) = BC.break (== '=') pair
    ]

allDigits :: String -> Bool
allDigits s = not (null s) && all isDigit s

-- | The failing fields, in the order name, email, credit_limit (rules shared with biz-desktop).
validate :: String -> String -> String -> [String]
validate name email credit =
  ["name" | not (length name >= 1 && length name <= 100)]
    ++ ["email" | not emailOk]
    ++ ["credit_limit" | not (length credit >= 1 && length credit <= 7 && allDigits credit && read credit <= (1000000 :: Integer))]
  where
    (local, rest) = break (== '@') email
    domain = drop 1 rest
    emailOk =
      length (filter (== '@') email) == 1
        && not (null local)
        && length domain > 2
        && '.' `elem` take (length domain - 2) (drop 1 domain)

messageFor :: String -> String
messageFor "name" = "Name must be 1 to 100 characters."
messageFor "email" = "Email must look like name@example.com."
messageFor _ = "Credit limit must be a whole number from 0 to 1000000."

pageSize :: Int
pageSize = 50

listPage :: Int -> Int -> Int -> [(Int, Customer)] -> BB.Builder
listPage page pages total chunk =
  BB.string7 "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n"
    <> BB.string7 "<table data-page=\"" <> BB.intDec page <> BB.string7 "\" data-pages=\"" <> BB.intDec pages
    <> BB.string7 "\" data-total=\"" <> BB.intDec total <> BB.string7 "\">\n"
    <> BB.string7 "<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n"
    <> foldMap row chunk
    <> BB.string7 "</table>\n<p>"
    <> (if page > 1 then BB.string7 "<a href=\"/?page=" <> BB.intDec (page - 1) <> BB.string7 "\">Previous</a> " else mempty)
    <> (if page < pages then BB.string7 "<a href=\"/?page=" <> BB.intDec (page + 1) <> BB.string7 "\">Next</a>" else mempty)
    <> BB.string7 "</p>\n</body></html>\n"
  where
    row (i, c) =
      BB.string7 "<tr data-id=\"" <> BB.intDec i <> BB.string7 "\"><td data-field=\"name\">" <> htmlEscape (cName c)
        <> BB.string7 "</td><td data-field=\"email\">" <> htmlEscape (cEmail c)
        <> BB.string7 "</td><td data-field=\"credit_limit\">" <> BB.integerDec (cLimit c)
        <> BB.string7 "</td><td data-field=\"active\">" <> BB.string7 (if cActive c then "yes" else "no")
        <> BB.string7 "</td><td><a href=\"/customers/" <> BB.intDec i <> BB.string7 "/edit\">Edit</a></td></tr>\n"

-- | The edit form: (name, email, phone, credit-limit text, active, notes).
data Form = Form String String String String Bool String

editPage :: Int -> Form -> Bool -> [String] -> BB.Builder
editPage i (Form name email phone credit active notes) saved errors =
  BB.string7 "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer " <> BB.intDec i
    <> BB.string7 "</title></head><body>\n<h1>Customer " <> BB.intDec i <> BB.string7 "</h1>\n"
    <> (if saved then BB.string7 "<p data-saved=\"1\">Saved</p>\n" else mempty)
    <> ( if null errors
           then mempty
           else
             BB.string7 "<ul data-errors=\"" <> BB.intDec (length errors) <> BB.string7 "\">\n"
               <> foldMap (\f -> BB.string7 ("<li data-error=\"" ++ f ++ "\">" ++ messageFor f ++ "</li>\n")) errors
               <> BB.string7 "</ul>\n"
       )
    <> BB.string7 "<form method=\"post\" action=\"/customers/" <> BB.intDec i <> BB.string7 "\">\n"
    <> input "Name" "name" name <> input "Email" "email" email <> input "Phone" "phone" phone
    <> input "Credit limit" "credit_limit" credit
    <> BB.string7 "<label><input type=\"checkbox\" name=\"active\" value=\"1\"" <> BB.string7 (if active then " checked" else "")
    <> BB.string7 "> Active</label><br>\n"
    <> BB.string7 "<label>Notes <textarea name=\"notes\">" <> htmlEscape notes <> BB.string7 "</textarea></label><br>\n"
    <> BB.string7 "<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n"
  where
    input label key v =
      BB.string7 ("<label>" ++ label ++ " <input type=\"text\" name=\"" ++ key ++ "\" value=\"") <> htmlEscape v
        <> BB.string7 "\"></label><br>\n"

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

respond :: Sock -> Int -> Maybe String -> Maybe String -> BL.ByteString -> IO ()
respond s status contentType location body =
  sendAll s $
    BL.toStrict $
      BB.toLazyByteString $
        BB.string7 ("HTTP/1.1 " ++ show status ++ " " ++ reason ++ "\r\n")
          <> maybe mempty (\t -> BB.string7 ("Content-Type: " ++ t ++ "\r\n")) contentType
          <> maybe mempty (\l -> BB.string7 ("Location: " ++ l ++ "\r\n")) location
          <> BB.string7 "Content-Length: " <> BB.int64Dec (BL.length body) <> BB.string7 "\r\nConnection: close\r\n\r\n"
          <> BB.lazyByteString body
  where
    reason = case status of
      200 -> "OK"
      303 -> "See Other"
      422 -> "Unprocessable Content"
      _ -> "Not Found"

-- | Serve one request. Returns True when the server is to shut down.
handle :: IOArray Int Customer -> Sock -> IO Bool
handle customers s = do
  req <- readRequest s
  (_, total) <- getBounds customers
  case req of
    Nothing -> return False
    Just (method, target, body) -> do
      let (path, q) = BC.break (== '?') target
          query = B.drop 1 q
          segs = map BC.unpack (BC.split '/' path)
          notFound = False <$ respond s 404 (Just "text/plain") Nothing (BL.fromStrict (BC.pack "Not Found"))
          html status b = False <$ respond s status (Just "text/html; charset=utf-8") Nothing (BB.toLazyByteString b)
          customerId t
            | allDigits t, let v = read t :: Integer, v >= 1 && v <= toInteger total = Just (fromInteger v)
            | otherwise = Nothing
      case BC.unpack method of
        "GET"
          | path == BC.pack "/" -> do
              let pages = (total + pageSize - 1) `div` pageSize
                  p = M.findWithDefault "1" "page" (parsePairs query)
              if allDigits p && read p >= (1 :: Integer) && read p <= toInteger pages
                then do
                  let page = read p
                      ids = [pageSize * (page - 1) + 1 .. min (pageSize * page) total]
                  chunk <- mapM (\i -> (,) i <$> readArray customers i) ids
                  html 200 (listPage page pages total chunk)
                else notFound
          | path == BC.pack "/shutdown" -> True <$ respond s 200 (Just "text/plain") Nothing (BL.fromStrict (BC.pack "bye"))
          | [_, "customers", t, "edit"] <- segs, Just i <- customerId t -> do
              c <- readArray customers i
              let form = Form (cName c) (cEmail c) (cPhone c) (show (cLimit c)) (cActive c) (cNotes c)
              html 200 (editPage i form (M.lookup "saved" (parsePairs query) == Just "1") [])
          | otherwise -> notFound
        "POST"
          | B.null q, [_, "customers", t] <- segs, Just i <- customerId t -> do
              let form = parsePairs body
                  get k = M.findWithDefault "" k form
                  submitted = Form (get "name") (get "email") (get "phone") (get "credit_limit") (M.member "active" form) (get "notes")
                  errors = validate (get "name") (get "email") (get "credit_limit")
              if null errors
                then do
                  writeArray customers i $
                    Customer (get "name") (get "email") (get "phone") (read (get "credit_limit")) (M.member "active" form) (get "notes")
                  False <$ respond s 303 Nothing (Just ("/customers/" ++ show i ++ "/edit?saved=1")) BL.empty
                else html 422 (editPage i submitted False errors)
        _ -> notFound -- any other method or path (its body was read)

main :: IO ()
main = do
  [portText, customersPath] <- take 2 <$> getArgs
  list <- loadCustomers customersPath
  customers <- newListArray (1, length list) list
  forM_ list (\c -> length (cName c) `seq` return ()) -- parse everything before serving
  server <- listenOn (read portText)
  let loop = do
        c <- acceptConn server
        result <- try (handle customers c)
        _ <- closeSock c
        case result of
          Right True -> exitSuccess
          Right False -> loop
          Left e -> hPutStrLn stderr ("biz-web: " ++ show (e :: SomeException)) >> loop
  loop
