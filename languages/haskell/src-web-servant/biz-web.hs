{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeOperators #-}
-- Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
-- urlencoded posts, 303 after a save, 422 with errors).
--
-- Third-party variant web-servant: servant-server 0.20.3.0 on Warp 3.4.22, pages rendered with
-- lucid 2 through servant-lucid's HTML content type, the form decoded by http-api-data's
-- FormUrlEncoded into a FromForm instance, and the customers file read with aeson (all Hackage).
-- Warp runs on GHC's threaded runtime with one capability per core (-threaded -with-rtsopts=-N),
-- a green thread per connection, so the customers live in an IORef'd IntMap: a save is one
-- atomicModifyIORef', a page reads one snapshot.
--
-- Library details that the contract pins down:
--  * The query values come from QueryParams (every occurrence, in order), so the last one wins;
--    the form fields from Form.lookupAll, also last one wins (lookupUnique would reject repeats).
--    An absent text field is "", `active` is true when the key is present.
--  * Ids are captured as Text and checked here (digits, in range): a Capture of Int would turn
--    "abc" into Servant's 400 instead of the task's 404.
--  * lucid escapes & < > " ' in text and attribute values. It writes an attribute whose value
--    is empty as a bare name, which gives the checkbox's exact `checked` but would turn an empty
--    text field into `value` instead of the contract's value="", so that tag is written raw.
--  * A WAI middleware turns Servant's empty 404 and its 405 (a known path, another method), and
--    any path Servant would normalise ("//", a trailing "/"), into the task's text/plain 404;
--    a second one buffers each body so every response carries Content-Length (Warp would send
--    a builder body chunked). A rejected form is a ServerError 422 whose body is the edit page.
--  * /shutdown answers "bye", then Warp's listening socket is closed (setInstallShutdownHandler)
--    and its graceful shutdown lets the open connections finish, so main returns (exit code 0).
--
-- Uses servant-server, servant-lucid, lucid, http-api-data, warp, wai, http-types and aeson plus
-- `base`, `bytestring`, `containers` and `text`.
module Main (main) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Monad (forM_, unless, void, when)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), eitherDecodeStrict', withObject, (.!=), (.:), (.:?))
import qualified Data.ByteString as B
import qualified Data.ByteString.Builder as BB
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import Data.Char (isDigit)
import qualified Data.IntMap.Strict as IM
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import qualified Data.Text as T
import Lucid
import Network.HTTP.Types (hContentLength, hContentType, status404, statusCode)
import Network.Wai (Application, Middleware, Response, rawPathInfo, responseLBS, responseStatus, responseToStream)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setGracefulShutdownTimeout, setHost, setInstallShutdownHandler, setPort)
import Servant
import Servant.HTML.Lucid (HTML)
import System.Environment (getArgs)
import Web.FormUrlEncoded (FromForm (..), lookupAll)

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

-- ---- customers ----

data Customer = Customer
  { cName, cEmail, cPhone :: !Text,
    cLimit :: !Integer,
    cActive :: !Bool,
    cNotes :: !Text
  }

instance FromJSON Customer where
  parseJSON = withObject "customer" $ \o ->
    Customer <$> o .: "name" <*> o .: "email" <*> o .: "phone" <*> o .: "credit_limit" <*> o .:? "active" .!= False <*> o .: "notes"

newtype CustomersFile = CustomersFile [Customer]

instance FromJSON CustomersFile where
  parseJSON = withObject "customers file" $ \o -> CustomersFile <$> o .: "customers"

-- ---- forms and validation ----

-- | A submitted edit form: (name, email, phone, credit-limit text, active, notes).
data Submitted = Submitted !Text !Text !Text !Text !Bool !Text

instance FromForm Submitted where
  fromForm f = pure (Submitted (field "name") (field "email") (field "phone") (field "credit_limit") (not (null (lookupAll "active" f))) (field "notes"))
    where
      field k = case lookupAll k f of
        [] -> ""
        vs -> last vs

allDigits :: Text -> Bool
allDigits s = not (T.null s) && T.all isDigit s

-- | The failing fields, in the order name, email, credit_limit (rules shared with biz-desktop).
validate :: Text -> Text -> Text -> [Text]
validate name email credit =
  ["name" | not (T.length name >= 1 && T.length name <= 100)]
    ++ ["email" | not emailOk]
    ++ ["credit_limit" | not (T.length credit >= 1 && T.length credit <= 7 && allDigits credit && read (T.unpack credit) <= (1000000 :: Integer))]
  where
    (local, rest) = T.break (== '@') email
    domain = T.drop 1 rest
    emailOk =
      T.count "@" email == 1
        && not (T.null local)
        && T.length domain > 2
        && T.any (== '.') (T.take (T.length domain - 2) (T.drop 1 domain))

messageFor :: Text -> Text
messageFor "name" = "Name must be 1 to 100 characters."
messageFor "email" = "Email must look like name@example.com."
messageFor _ = "Credit limit must be a whole number from 0 to 1000000."

-- ---- pages (lucid) ----

pageSize :: Int
pageSize = 50

shown :: Show a => a -> Text
shown = T.pack . show

listPage :: Int -> Int -> Int -> [(Int, Customer)] -> Html ()
listPage page pages total chunk = do
  doctype_
  html_ $ do
    head_ (meta_ [charset_ "utf-8"] >> title_ "Customers")
    body_ $ do
      h1_ "Customers"
      table_ [data_ "page" (shown page), data_ "pages" (shown pages), data_ "total" (shown total)] $ do
        tr_ (th_ "Name" >> th_ "Email" >> th_ "Credit limit" >> th_ "Active" >> th_ "")
        forM_ chunk $ \(i, c) ->
          tr_ [data_ "id" (shown i)] $ do
            td_ [data_ "field" "name"] (toHtml (cName c))
            td_ [data_ "field" "email"] (toHtml (cEmail c))
            td_ [data_ "field" "credit_limit"] (toHtml (shown (cLimit c)))
            td_ [data_ "field" "active"] (if cActive c then "yes" else "no")
            td_ (a_ [href_ ("/customers/" <> shown i <> "/edit")] "Edit")
      p_ $ do
        when (page > 1) $ a_ [href_ ("/?page=" <> shown (page - 1))] "Previous" >> " "
        when (page < pages) $ a_ [href_ ("/?page=" <> shown (page + 1))] "Next"

editPage :: Int -> Submitted -> Bool -> [Text] -> Html ()
editPage i (Submitted name email phone credit active notes) saved errors = do
  doctype_
  html_ $ do
    head_ (meta_ [charset_ "utf-8"] >> title_ (toHtml ("Edit customer " <> shown i)))
    body_ $ do
      h1_ (toHtml ("Customer " <> shown i))
      when saved $ p_ [data_ "saved" "1"] "Saved"
      unless (null errors) $
        ul_ [data_ "errors" (shown (length errors))] $
          forM_ errors $ \f -> li_ [data_ "error" f] (toHtml (messageFor f))
      form_ [method_ "post", action_ ("/customers/" <> shown i)] $ do
        input "Name" "name" name
        input "Email" "email" email
        input "Phone" "phone" phone
        input "Credit limit" "credit_limit" credit
        label_ (input_ ([type_ "checkbox", name_ "active", value_ "1"] ++ [checked_ | active]) >> " Active")
        br_ []
        label_ ("Notes " >> textarea_ [name_ "notes"] (toHtml notes))
        br_ []
        button_ [type_ "submit"] "Save"
      p_ (a_ [href_ "/"] "Back to the list")
  where
    input :: Text -> Text -> Text -> Html ()
    input label key v = label_ (toHtml (label <> " ") >> field) >> br_ []
      where
        -- lucid writes an attribute with an empty value as a bare name (`value`); the contract
        -- wants value="" there, so that one tag is written raw (key is a constant, v is empty)
        field
          | T.null v = toHtmlRaw ("<input type=\"text\" name=\"" <> key <> "\" value=\"\">")
          | otherwise = input_ [type_ "text", name_ key, value_ v]

-- ---- the API ----

type API =
  QueryParams "page" Text :> Get '[HTML] (Html ())
    :<|> "customers" :> Capture "id" Text :> "edit" :> QueryParams "saved" Text :> Get '[HTML] (Html ())
    :<|> "customers" :> Capture "id" Text :> ReqBody '[FormUrlEncoded] Submitted :> Verb 'POST 303 '[PlainText] (Headers '[Header "Location" Text] NoContent)
    :<|> "shutdown" :> Get '[PlainText] Text

notFound :: ServerError
notFound = err404 {errBody = "Not Found", errHeaders = [(hContentType, "text/plain")]}

server :: IORef (IM.IntMap Customer) -> Int -> IO () -> Server API
server store total stop = list :<|> edit :<|> save :<|> shutdown
  where
    pages = (total + pageSize - 1) `div` pageSize
    customerId t
      | allDigits t, let v = read (T.unpack t) :: Integer, v >= 1 && v <= toInteger total = return (fromInteger v)
      | otherwise = throwError notFound
    lastOr d vs = if null vs then d else last vs

    list ps = do
      let p = lastOr "1" ps
      unless (allDigits p && read (T.unpack p) >= (1 :: Integer) && read (T.unpack p) <= toInteger pages) (throwError notFound)
      let page = read (T.unpack p)
      cs <- liftIO (readIORef store)
      return (listPage page pages total [(i, cs IM.! i) | i <- [pageSize * (page - 1) + 1 .. min (pageSize * page) total]])

    edit t saved = do
      i <- customerId t
      c <- (IM.! i) <$> liftIO (readIORef store)
      let form = Submitted (cName c) (cEmail c) (cPhone c) (shown (cLimit c)) (cActive c) (cNotes c)
      return (editPage i form (lastOr "" saved == "1") [])

    save t form@(Submitted name email phone credit active notes) = do
      i <- customerId t
      case validate name email credit of
        [] -> do
          let c = Customer name email phone (read (T.unpack credit)) active notes
          liftIO (atomicModifyIORef' store (\m -> (IM.insert i c m, ())))
          return (addHeader ("/customers/" <> shown i <> "/edit?saved=1") NoContent)
        errors ->
          throwError
            err422
              { errBody = renderBS (editPage i form False errors),
                errHeaders = [(hContentType, "text/html; charset=utf-8")]
              }

    shutdown = liftIO stop >> return "bye"

main :: IO ()
main = do
  [portText, customersPath] <- take 2 <$> getArgs
  CustomersFile list <- either error id . eitherDecodeStrict' <$> B.readFile customersPath
  store <- newIORef (IM.fromList (zip [1 ..] list))
  let nf = responseLBS status404 [(hContentType, "text/plain")] "Not Found"
  serve' (read portText) $ \stop ->
    withContentLength (notFoundAs nf (serve (Proxy :: Proxy API) (server store (length list) stop)))
