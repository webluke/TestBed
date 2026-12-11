{-# LANGUAGE CPP #-}
-- Task: http - a minimal HTTP/1.1 server: "/" (text), "/json?n=K" (generated JSON), "/shutdown".
--
-- Approach: GHC's boot packages have no networking (the `network` package is third-party), so
-- the server calls the operating system's socket API directly through the FFI that is part of
-- Haskell 2010 and `base`: Winsock (ws2_32, which GHC's base already links) on Windows, the BSD
-- socket functions of the C library on Linux and macOS. CPP picks the platform's types and
-- struct layouts (SOCKET vs int, sockaddr_in with or without sin_len).
--
-- One request at a time, which the spec allows: accept, read the head up to the blank line
-- (plus any Content-Length body), answer with Content-Length and "Connection: close", close.
-- Blocking calls are fine because nothing else runs meanwhile, so no threaded runtime or I/O
-- manager is involved. The JSON body is generated with a ByteString Builder.
module Main (main) where

import Control.Exception (SomeException, try)
import Control.Monad (unless, when)
import Data.Bits (shiftR)
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString.Unsafe as BU
import Data.Word (Word16, Word8)
import Foreign.C.Types
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (Ptr, castPtr, nullPtr, plusPtr)
import Foreign.Storable (pokeByteOff)
import System.Environment (getArgs)
import System.Exit (exitSuccess)
import System.IO (hPutStrLn, stderr)

-- ---- sockets through the FFI (the same block is used by biz-web, orders-api, chat-server) ----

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
          len = sum [maybe 0 fst (BC.readInt (BC.dropWhile (== ' ') (B.drop 1 v)))
                    | l <- drop 1 ls, let (k, v) = BC.break (== ':') l, BC.map toLowerAscii k == BC.pack "content-length"]
          fill acc
            | B.length acc >= len = return (Just (B.take len acc))
            | otherwise = recvSome s 65536 >>= \c -> if B.null c then return Nothing else fill (B.append acc c)
      case BC.words (if null ls then B.empty else head ls) of
        (m : t : _) -> fmap (\b -> (m, t, b)) <$> fill rest
        _ -> return Nothing
    toLowerAscii c = if c >= 'A' && c <= 'Z' then toEnum (fromEnum c + 32) else c

respond :: Sock -> Int -> String -> BL.ByteString -> IO ()
respond s status contentType body =
  sendAll s $ BL.toStrict $ BB.toLazyByteString $
    BB.string7 ("HTTP/1.1 " ++ show status ++ (if status == 200 then " OK" else " Not Found"))
      <> BB.string7 ("\r\nContent-Type: " ++ contentType ++ "\r\nContent-Length: ")
      <> BB.int64Dec (BL.length body) <> BB.string7 "\r\nConnection: close\r\n\r\n" <> BB.lazyByteString body

-- | {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]}
jsonBody :: Int -> BL.ByteString
jsonBody k =
  BB.toLazyByteString $
    BB.string7 "{\"n\":" <> BB.intDec k <> BB.string7 ",\"sum\":" <> BB.integerDec (sum [toInteger i * toInteger i | i <- [0 .. k - 1]])
      <> BB.string7 ",\"items\":[" <> mconcat (commas [BB.string7 "{\"id\":" <> BB.intDec i <> BB.string7 ",\"sq\":" <> BB.intDec (i * i) <> BB.char7 '}' | i <- [0 .. k - 1]])
      <> BB.string7 "]}"
  where
    commas (x : xs) = x : map (BB.char7 ',' <>) xs
    commas [] = []

-- | The n=K parameter of a query string (the first one), or 0.
queryN :: B.ByteString -> Int
queryN q = case [v | p <- BC.split '&' q, Just v <- [B.stripPrefix (BC.pack "n=") p]] of
  (v : _) -> maybe 0 fst (BC.readInt v)
  [] -> 0

main :: IO ()
main = do
  [portText] <- take 1 <$> getArgs
  server <- listenOn (read portText)
  let loop = do
        c <- acceptConn server
        result <- try $ do
          req <- readRequest c
          case req of
            Nothing -> return False
            Just (_, target, _) -> do
              let (path, query) = BC.break (== '?') target
              case BC.unpack path of
                "/" -> False <$ respond c 200 "text/plain" (BL.fromStrict (BC.pack "Hello, World!"))
                "/json" -> False <$ respond c 200 "application/json" (jsonBody (queryN (B.drop 1 query)))
                "/shutdown" -> True <$ respond c 200 "text/plain" (BL.fromStrict (BC.pack "bye"))
                _ -> False <$ respond c 404 "text/plain" (BL.fromStrict (BC.pack "Not Found"))
        _ <- closeSock c
        case result of
          Right True -> exitSuccess
          Right False -> loop
          Left e -> hPutStrLn stderr ("http: " ++ show (e :: SomeException)) >> loop
  loop
