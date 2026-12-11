{-# LANGUAGE DataKinds #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeOperators #-}
-- Task: orders-api - JSON REST service for orders with a status workflow and an append-only
-- journal that is replayed on start-up.
--
-- Third-party variant web-servant: servant-server 0.20.3.0 on Warp 3.4.22 with aeson 2.3.3.0
-- (Hackage). The routes are a Servant API type. Warp runs on GHC's threaded runtime with one
-- capability per core (-threaded -with-rtsopts=-N), a green thread per connection.
--
-- Library details that the contract pins down:
--  * Request bodies arrive through ReqBody '[JSON] as raw bytes (a MimeUnrender instance that
--    never fails) and are decoded with aeson inside the handler, so the checks run in the
--    contract's order with its error codes; Servant's own JSON decoding would answer with a
--    plain-text 400 of its own.
--  * "Integer" is a Scientific whose base-10 exponent is 0. aeson keeps the digits as written
--    (2.0 is 20e-1, so it is refused), but its Value has no lexical form left: a number written
--    with an exponent that cancels the fraction (2e0, 2.5e1) is read as an integer. The
--    standard-library version, whose parser sees the text, refuses those too.
--  * Ids are captured as Text and checked here (digits only), so "abc" is the task's 404 rather
--    than Servant's 400; `limit` is the last of QueryParams "limit".
--  * Orders and journal entries are ToJSON instances written with toEncoding / pairs, which keeps
--    the contract's field order (aeson's Value objects would sort the keys).
--  * One MVar guards the orders, the per-customer index, the id counter and the journal: a change
--    takes it, applies the change, writes its journal line and hFlush-es it (the bytes reach the
--    OS; no fsync), and lets go before the response is sent.
--  * A WAI middleware turns Servant's empty 404 and its 405 (a known path, another method), and
--    any path Servant would normalise ("//", a trailing "/"), into {"error":"not_found"}; a second
--    one buffers each body so every response carries Content-Length (Warp would send a builder
--    body chunked).
--  * /shutdown answers "bye", then Warp's listening socket is closed (setInstallShutdownHandler)
--    and its graceful shutdown lets the open connections finish, so main returns (exit code 0).
--
-- Uses servant-server, warp, wai, http-types, aeson and scientific plus `base`, `bytestring`,
-- `containers` and `text`.
module Main (main) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (MVar, modifyMVar, newEmptyMVar, newMVar, putMVar, readMVar, takeMVar)
import Control.Monad (foldM, unless, void)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (Parser, parseMaybe)
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import Data.Char (isAsciiUpper, isDigit)
import Data.IORef (modifyIORef', newIORef, readIORef)
import qualified Data.Map.Strict as M
import Data.Proxy (Proxy (..))
import Data.Scientific (base10Exponent, coefficient)
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Vector as V
import Network.HTTP.Types (hContentLength, hContentType, status404, statusCode)
import Network.Wai (Application, Middleware, Response, rawPathInfo, responseLBS, responseStatus, responseToStream)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setGracefulShutdownTimeout, setHost, setInstallShutdownHandler, setPort)
import Servant
import System.Directory (doesFileExist)
import System.Environment (getArgs)
import System.IO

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
serve' :: Int -> (IO () -> Application) -> IO ()
serve' port mkApp = do
  stopVar <- newEmptyMVar
  let settings =
        setPort port $
          setHost "127.0.0.1" $
            setGracefulShutdownTimeout (Just 5) $
              setInstallShutdownHandler (\closeListen -> void (forkIO (takeMVar stopVar >> closeListen))) defaultSettings
  runSettings settings (mkApp (putMVar stopVar ()))

-- ---- orders ----

data Order = Order
  { oId :: !Integer,
    oCustomer :: !Integer,
    oStatus :: !Text,
    oLines :: ![(Text, Integer)],
    oTotal :: !Integer
  }

instance ToJSON Order where
  toJSON o = object ["id" .= oId o, "customer_id" .= oCustomer o, "status" .= oStatus o, "lines" .= map line (oLines o), "total_qty" .= oTotal o]
    where
      line (s, q) = object ["sku" .= s, "qty" .= q]
  toEncoding o =
    pairs ("id" .= oId o <> "customer_id" .= oCustomer o <> "status" .= oStatus o <> "lines" .= map Line (oLines o) <> "total_qty" .= oTotal o)

newtype Line = Line (Text, Integer)

instance ToJSON Line where
  toJSON (Line (s, q)) = object ["sku" .= s, "qty" .= q]
  toEncoding (Line (s, q)) = pairs ("sku" .= s <> "qty" .= q)

instance FromJSON Order where
  parseJSON = withObject "order" $ \o ->
    Order <$> o .: "id" <*> o .: "customer_id" <*> o .: "status" <*> (o .: "lines" >>= mapM line) <*> o .: "total_qty"
    where
      line = withObject "line" $ \l -> (,) <$> l .: "sku" <*> l .: "qty"

-- | One journal line: {"op":"create","order":{...}} or {"op":"status","id":7,"status":"paid"}.
data Entry = Create Order | SetStatus Integer Text

instance ToJSON Entry where
  toJSON (Create o) = object ["op" .= ("create" :: Text), "order" .= o]
  toJSON (SetStatus i s) = object ["op" .= ("status" :: Text), "id" .= i, "status" .= s]
  toEncoding (Create o) = pairs ("op" .= ("create" :: Text) <> "order" .= o)
  toEncoding (SetStatus i s) = pairs ("op" .= ("status" :: Text) <> "id" .= i <> "status" .= s)

instance FromJSON Entry where
  parseJSON = withObject "journal entry" $ \e -> do
    op <- e .: "op"
    case op :: Text of
      "create" -> Create <$> e .: "order"
      "status" -> SetStatus <$> e .: "id" <*> e .: "status"
      _ -> fail "unknown op"

data CustomerOrders = CustomerOrders Integer [Order]

instance ToJSON CustomerOrders where
  toJSON (CustomerOrders c os) = object ["customer_id" .= c, "orders" .= os]
  toEncoding (CustomerOrders c os) = pairs ("customer_id" .= c <> "orders" .= os)

-- | Everything the MVar guards.
data Store = Store
  { sOrders :: !(M.Map Integer Order),
    sByCustomer :: !(M.Map Integer [Integer]), -- newest first
    sNext :: !Integer,
    sJournal :: !Handle
  }

apply :: Store -> Entry -> Store
apply st (Create o) =
  st
    { sOrders = M.insert (oId o) o (sOrders st),
      sByCustomer = M.insertWith (++) (oCustomer o) [oId o] (sByCustomer st),
      sNext = max (sNext st) (oId o + 1)
    }
apply st (SetStatus i s) = st {sOrders = M.adjust (\o -> o {oStatus = s}) i (sOrders st)}

-- | Appends one journal line and flushes it to the OS (no fsync).
journal :: Store -> Entry -> IO ()
journal st e = BL.hPut (sJournal st) (encode e <> "\n") >> hFlush (sJournal st)

-- | Replays the journal: every complete line, in order (a last line without '\n' is ignored).
replay :: FilePath -> Store -> IO Store
replay path st = do
  exists <- doesFileExist path
  if not exists
    then return st
    else do
      pieces <- BC.split '\n' <$> B.readFile path
      let complete = if null pieces then [] else init pieces
      foldM (\s line -> either (\err -> ioError (userError ("bad journal line: " ++ err))) (return . apply s) (eitherDecodeStrict' line)) st complete

-- ---- request checks ----

-- | A JSON integer: a number whose base-10 exponent is 0 (see the header).
integer :: Value -> Maybe Integer
integer (Number s) | base10Exponent s == 0 = Just (coefficient s)
integer _ = Nothing

-- | ^[A-Z]{3}-[0-9]{4}$, ASCII only.
isSku :: Text -> Bool
isSku s = case T.unpack s of
  [a, b, c, '-', d, e, f, g] -> all isAsciiUpper [a, b, c] && all isDigit [d, e, f, g]
  _ -> False

pathId :: Text -> Maybe Integer
pathId t = if not (T.null t) && T.all isDigit t then Just (read (T.unpack t)) else Nothing

transitions :: [(Text, Text)]
transitions = [("new", "paid"), ("paid", "shipped"), ("new", "cancelled")]

-- ---- the API ----

-- | A request body exactly as received; decoded in the handlers.
newtype RawBody = RawBody BL.ByteString

instance {-# OVERLAPPING #-} MimeUnrender JSON RawBody where
  mimeUnrender _ = Right . RawBody

type API =
  "orders" :> ReqBody '[JSON] RawBody :> PostCreated '[JSON] (Headers '[Header "Location" Text] Order)
    :<|> "orders" :> Capture "id" Text :> Get '[JSON] Order
    :<|> "orders" :> Capture "id" Text :> ReqBody '[JSON] RawBody :> Patch '[JSON] Order
    :<|> "customers" :> Capture "id" Text :> "orders" :> QueryParams "limit" Text :> Get '[JSON] CustomerOrders
    :<|> "shutdown" :> Get '[PlainText] Text

failWith :: ServerError -> Text -> Handler a
failWith e code = throwError e {errBody = encode (object ["error" .= code]), errHeaders = [(hContentType, "application/json")]}

server :: S.Set Integer -> MVar Store -> IO () -> Server API
server customers store stop = create :<|> readOrder :<|> patch :<|> list :<|> shutdown
  where
    create (RawBody body) = do
      (cid, ls) <- case decode body of
        Just (Object o)
          | Just cid <- KM.lookup "customer_id" o >>= integer,
            Just (Array items) <- KM.lookup "lines" o,
            Just ls <- mapM line (V.toList items) ->
              return (cid, ls)
        _ -> failWith err400 "bad_request"
      unless (S.member cid customers) (failWith err422 "unknown_customer")
      unless (length ls >= 1 && length ls <= 50) (failWith err422 "invalid_lines")
      case concatMap lineError ls of
        e : _ -> failWith err422 e
        [] -> return ()
      o <- liftIO $ modifyMVar store $ \st -> do
        let o = Order (sNext st) cid "new" ls (sum (map snd ls))
        journal st (Create o)
        return (apply st (Create o), o)
      return (addHeader ("/orders/" <> T.pack (show (oId o))) o)
      where
        line (Object l)
          | Just (String sku) <- KM.lookup "sku" l, Just q <- KM.lookup "qty" l >>= integer = Just (sku, q)
        line _ = Nothing
        lineError (sku, q)
          | not (isSku sku) = ["invalid_sku"]
          | q < 1 || q > 999 = ["invalid_qty"]
          | otherwise = [] :: [Text]

    readOrder t = do
      st <- liftIO (readMVar store)
      maybe (failWith err404 "not_found") return (pathId t >>= (`M.lookup` sOrders st))

    patch t (RawBody body) = do
      result <- liftIO $ modifyMVar store $ \st ->
        case pathId t >>= (`M.lookup` sOrders st) of
          Nothing -> return (st, Left (err404, "not_found"))
          Just o -> case decode body >>= parseMaybe statusField of
            Just to
              | to `elem` ["new", "paid", "shipped", "cancelled"] ->
                  if (oStatus o, to) `elem` transitions
                    then do
                      let e = SetStatus (oId o) to
                      journal st e
                      return (apply st e, Right o {oStatus = to})
                    else return (st, Left (err409, "invalid_transition"))
            _ -> return (st, Left (err400, "bad_request"))
      either (uncurry failWith) return result
      where
        statusField :: Value -> Parser Text
        statusField = withObject "patch" (.: "status")

    list t limits = do
      cid <- case pathId t of
        Just c | S.member c customers -> return c
        _ -> failWith err404 "not_found"
      let limit = if null limits then "10" else last limits
      n <- case pathId limit of
        Just n | n >= 1 && n <= 100 -> return n
        _ -> failWith err400 "bad_request"
      st <- liftIO (readMVar store)
      let ids = take (fromInteger n) (M.findWithDefault [] cid (sByCustomer st))
      return (CustomerOrders cid [sOrders st M.! i | i <- ids])

    shutdown = liftIO stop >> return "bye"

newtype CustomerIds = CustomerIds [Integer]

instance FromJSON CustomerIds where
  parseJSON = withObject "customers file" $ \o -> CustomerIds <$> (o .: "customers" >>= mapM (withObject "customer" (.: "id")))

main :: IO ()
main = do
  [portText, customersPath, journalPath] <- take 3 <$> getArgs
  CustomerIds ids <- either error id . eitherDecodeStrict' <$> B.readFile customersPath
  st0 <- replay journalPath (Store M.empty M.empty 1 stdout)
  h <- openBinaryFile journalPath AppendMode
  hSetBuffering h (BlockBuffering Nothing)
  store <- newMVar st0 {sJournal = h}
  let nf = responseLBS status404 [(hContentType, "application/json")] "{\"error\":\"not_found\"}"
  serve' (read portText) $ \stop ->
    withContentLength (notFoundAs nf (serve (Proxy :: Proxy API) (server (S.fromList ids) store stop)))
  hClose h
