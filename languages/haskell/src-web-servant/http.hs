{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeOperators #-}
-- Task: http - a minimal HTTP/1.1 server: "/" (text), "/json?n=K" (generated JSON), "/shutdown".
--
-- Third-party variant web-servant: servant-server 0.20.3.0 on Warp 3.4.22 (Hackage). The routes
-- are a Servant API type; `n` comes from a QueryParam; the /json body is an aeson ToJSON value
-- encoded with toEncoding / pairs, which keeps the field order n, sum, items and writes no spaces.
-- Warp runs on GHC's threaded runtime with one capability per core (-threaded -with-rtsopts=-N):
-- a green thread per connection over the I/O manager. Warp honours the harness's
-- `Connection: close`, so each request still gets its own connection.
--
-- A small WAI middleware gives the task's 404: Servant answers an unknown path with an empty 404
-- and a known path with another method with 405, and its router would also accept a trailing "/".
-- `/shutdown` answers "bye" and then closes Warp's listening socket through
-- setInstallShutdownHandler; Warp's graceful shutdown lets that last connection finish, so
-- runSettings returns and the process exits with code 0.
--
-- Uses servant-server, warp, wai, http-types and aeson plus `base`, `bytestring` and `text`.
module Main (main) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Monad (void)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (ToJSON (..), object, pairs, (.=))
import qualified Data.ByteString as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import Data.IORef (modifyIORef', newIORef, readIORef)
import qualified Data.ByteString.Builder as BB
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Network.HTTP.Types (hContentLength, hContentType, status404, statusCode)
import Network.Wai (Application, Middleware, Response, rawPathInfo, responseLBS, responseStatus, responseToStream)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setGracefulShutdownTimeout, setHost, setInstallShutdownHandler, setPort)
import Servant
import System.Environment (getArgs)

-- ---- shared by the three web-servant programs ----

-- | Only paths Servant's router would not normalise reach it: "/" or segments without empty
-- ones (no "//", no trailing "/").
exactPath :: B.ByteString -> Bool
exactPath p = p == "/" || (BC.isPrefixOf "/" p && not (BC.isSuffixOf "/" p) && not ("//" `B.isInfixOf` p))

-- | Every Servant 404/405, and every path that is not exact, becomes the task's own 404.
notFoundAs :: Response -> Middleware
notFoundAs nf app req respond
  | not (exactPath (rawPathInfo req)) = respond nf
  | otherwise = app req $ \res ->
      if statusCode (responseStatus res) `elem` [404, 405] then respond nf else respond res

-- | Warp sends a builder body (all of Servant's responses) chunked; the task wants a
-- Content-Length on every response, so the body is collected first (they are small).
withContentLength :: Middleware
withContentLength app req respond = app req $ \res -> do
  let (st, hs, withBody) = responseToStream res
  acc <- newIORef mempty
  withBody $ \body -> body (\b -> modifyIORef' acc (<> b)) (return ())
  bytes <- BB.toLazyByteString <$> readIORef acc
  respond (responseLBS st ((hContentLength, BC.pack (show (BL.length bytes))) : filter ((/= hContentLength) . fst) hs) bytes)

-- | Serves the application on 127.0.0.1:<port> until `stop` is called, then returns.
serve' :: Int -> ((IO ()) -> Application) -> IO ()
serve' port mkApp = do
  stopVar <- newEmptyMVar
  let settings =
        setPort port $
          setHost "127.0.0.1" $
            setGracefulShutdownTimeout (Just 5) $
              setInstallShutdownHandler (\closeListen -> void (forkIO (takeMVar stopVar >> closeListen))) defaultSettings
  runSettings settings (mkApp (putMVar stopVar ()))

-- ---- the API ----

type API =
  Get '[PlainText] Text
    :<|> "json" :> QueryParam "n" Int :> Get '[JSON] Squares
    :<|> "shutdown" :> Get '[PlainText] Text

data Squares = Squares !Int

instance ToJSON Squares where
  toJSON (Squares k) = object ["n" .= k, "sum" .= sumSq k, "items" .= [object ["id" .= i, "sq" .= (i * i)] | i <- [0 .. k - 1]]]
  toEncoding (Squares k) =
    pairs ("n" .= k <> "sum" .= sumSq k <> "items" .= [Item i | i <- [0 .. k - 1]])

sumSq :: Int -> Integer
sumSq k = sum [toInteger i * toInteger i | i <- [0 .. k - 1]]

newtype Item = Item Int

instance ToJSON Item where
  toJSON (Item i) = object ["id" .= i, "sq" .= (i * i)]
  toEncoding (Item i) = pairs ("id" .= i <> "sq" .= (i * i))

server :: IO () -> Server API
server stop = hello :<|> json :<|> shutdown
  where
    hello = return "Hello, World!"
    json n = return (Squares (maybe 0 id n))
    shutdown = liftIO stop >> return "bye"

main :: IO ()
main = do
  [portText] <- take 1 <$> getArgs
  let nf = responseLBS status404 [(hContentType, "text/plain")] "Not Found"
  serve' (read portText) $ \stop ->
    withContentLength (notFoundAs nf (serve (Proxy :: Proxy API) (server stop)))
