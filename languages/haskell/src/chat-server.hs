{-# LANGUAGE CPP #-}
-- Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
--
-- Approach: the operating system's sockets through the FFI that is part of Haskell 2010 and
-- `base` (Winsock on Windows, the C library's BSD sockets on Linux and macOS; see http.hs: GHC's
-- boot packages have no networking). One thread and one poll() loop - WSAPoll on Windows - over
-- the listening socket and every client: a readable listener accepts one connection, a readable
-- client is read into its pending buffer, which is split into lines at \n (a trailing \r is
-- dropped) and each line handled. Lines stay ByteStrings: a MSG's text is copied byte for byte
-- into "<room> <name>: <text>\n", so any UTF-8 passes through unchanged.
--
-- Sends are blocking and made in place: with one thread every receiver sees one room's messages
-- in processing order and each sender's messages in the order it sent them, and a client that
-- joined gets exactly the messages handled after its OK. A full socket buffer blocks the whole
-- server until that client reads (the spec allows blocking the sender instead of dropping); a
-- failed send (the client has gone away) is ignored and the client is dropped at its next read.
-- Blocking sockets avoid fcntl, whose variadic C signature cannot be called through a fixed FFI
-- prototype on Apple arm64. SHUTDOWN answers BYE, closes every connection and ends the process.
module Main (main) where

import Control.Monad (forM, forM_, unless, when)
import Data.Bits (shiftR)
import qualified Data.ByteString as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Unsafe as BU
import Data.IORef
import qualified Data.Map.Strict as M
import Data.Word (Word16, Word8)
import Foreign.C.Types
import Foreign.Marshal.Alloc (allocaBytes)
import Foreign.Marshal.Utils (fillBytes)
import Foreign.Ptr (Ptr, castPtr, nullPtr, plusPtr)
import Foreign.Storable (peekByteOff, pokeByteOff)
import System.Environment (getArgs)
import System.Exit (exitSuccess)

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

-- ---- poll ----

#if defined(mingw32_HOST_OS)
foreign import ccall safe "WSAPoll" c_poll :: Ptr () -> CULong -> CInt -> IO CInt

pollSize, pollEventsOff, pollReventsOff :: Int
pollSize = 16 -- WSAPOLLFD: SOCKET fd; SHORT events; SHORT revents
pollEventsOff = 8
pollReventsOff = 10

pollIn :: Word16
pollIn = 0x0100 -- POLLRDNORM (WSAPoll rejects POLLPRI, part of POLLIN)

pokeFd :: Ptr () -> Int -> Sock -> IO ()
pokeFd = pokeByteOff
#else
#if defined(darwin_HOST_OS)
foreign import ccall safe "poll" c_poll :: Ptr () -> CUInt -> CInt -> IO CInt
#else
foreign import ccall safe "poll" c_poll :: Ptr () -> CULong -> CInt -> IO CInt
#endif

pollSize, pollEventsOff, pollReventsOff :: Int
pollSize = 8 -- struct pollfd: int fd; short events; short revents
pollEventsOff = 4
pollReventsOff = 6

pollIn :: Word16
pollIn = 1

pokeFd :: Ptr () -> Int -> Sock -> IO ()
pokeFd = pokeByteOff
#endif

-- | The sockets of the list that are readable (or hung up / in error), waiting as long as needed.
pollReadable :: [Sock] -> IO [Sock]
pollReadable socks = allocaBytes (pollSize * length socks) $ \p -> do
  fillBytes p 0 (pollSize * length socks)
  forM_ (zip [0 ..] socks) $ \(i, s) -> do
    pokeFd p (i * pollSize) s
    pokeByteOff p (i * pollSize + pollEventsOff) pollIn
  r <- c_poll p (fromIntegral (length socks)) (-1)
  if r <= 0
    then return []
    else fmap concat $ forM (zip [0 ..] socks) $ \(i, s) -> do
      rev <- peekByteOff p (i * pollSize + pollReventsOff) :: IO Word16
      return [s | rev /= 0]

-- ---- chat ----

data Client = Client
  { pending :: !B.ByteString,
    room :: Maybe B.ByteString,
    name :: B.ByteString
  }

maxLine :: Int
maxLine = 4096

-- | 1-32 characters of A-Z a-z 0-9 _ -.
isName :: B.ByteString -> Bool
isName s = B.length s >= 1 && B.length s <= 32 && BC.all ok s
  where
    ok c = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-'

data Outcome = Continue | Close | Shutdown

main :: IO ()
main = do
  [portText] <- take 1 <$> getArgs
  server <- listenOn (read portText)
  clients <- newIORef (M.empty :: M.Map Sock Client)
  rooms <- newIORef (M.empty :: M.Map B.ByteString [Sock])
  let send s bytes = sendAll s bytes -- errors (a client that has gone away) are ignored by sendAll
      leave s = do
        cs <- readIORef clients
        case M.lookup s cs >>= room of
          Just r -> modifyIORef' rooms (M.adjust (filter (/= s)) r)
          Nothing -> return ()
      drop' s = leave s >> modifyIORef' clients (M.delete s) >> () <$ closeSock s
      -- Handle one line; returns what to do with the connection.
      command s line = do
        me <- (M.! s) <$> readIORef clients
        case () of
          _
            | Just text <- B.stripPrefix (BC.pack "MSG ") line, Just r <- room me -> do
                let msg = B.concat [r, BC.pack " ", name me, BC.pack ": ", text, BC.pack "\n"]
                members <- M.findWithDefault [] r <$> readIORef rooms
                mapM_ (`send` msg) members
                return Continue
            | Just rest <- B.stripPrefix (BC.pack "JOIN ") line, Nothing <- room me -> do
                let (r, afterRoom) = BC.break (== ' ') rest
                    n = B.drop 1 afterRoom
                if not (B.null afterRoom) && isName r && isName n
                  then do
                    modifyIORef' clients (M.insert s me {room = Just r, name = n})
                    modifyIORef' rooms (M.insertWith (++) r [s])
                    send s (BC.pack "OK\n")
                  else send s (BC.pack "ERR\n")
                return Continue
            | line == BC.pack "QUIT" -> Close <$ send s (BC.pack "BYE\n")
            | line == BC.pack "SHUTDOWN" -> Shutdown <$ send s (BC.pack "BYE\n")
            | otherwise -> Continue <$ send s (BC.pack "ERR\n")
      -- Handle every complete line of the pending buffer.
      process s = do
        me <- (M.! s) <$> readIORef clients
        case BC.elemIndex '\n' (pending me) of
          Nothing
            | B.length (pending me) > maxLine + 2 -> return Close -- not the protocol: drop it
            | otherwise -> return Continue
          Just nl -> do
            let line0 = B.take nl (pending me)
                line = if not (B.null line0) && BC.last line0 == '\r' then B.init line0 else line0
            modifyIORef' clients (M.insert s me {pending = B.drop (nl + 1) (pending me)})
            outcome <- command s line
            case outcome of
              Continue -> process s
              _ -> return outcome
      readClient s = do
        chunk <- recvSome s 65536
        if B.null chunk
          then return Close -- disconnected without QUIT
          else do
            modifyIORef' clients (M.adjust (\c -> c {pending = B.append (pending c) chunk}) s)
            process s
      loop = do
        socks <- M.keys <$> readIORef clients
        ready <- pollReadable (server : socks)
        let step [] = loop
            step (s : rest)
              | s == server = do
                  c <- acceptConn server
                  modifyIORef' clients (M.insert c (Client B.empty Nothing B.empty))
                  step rest
              | otherwise = do
                  outcome <- readClient s
                  case outcome of
                    Continue -> step rest
                    Close -> drop' s >> step rest
                    Shutdown -> do
                      readIORef clients >>= mapM_ closeSock . M.keys
                      _ <- closeSock server
                      exitSuccess
        step ready
  loop
