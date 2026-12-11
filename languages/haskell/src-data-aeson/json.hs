{-# LANGUAGE OverloadedStrings #-}
-- Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
--
-- Third-party variant data-aeson: aeson 2.3.3.0 (Hackage). The whole file is decoded with
-- eitherDecodeStrict' straight into typed records (hand-written FromJSON instances: aeson parses
-- and validates the full RFC 8259 document, decodes escapes and surrogate pairs into Text, and
-- converts the numbers from Scientific). Unknown fields such as email, zip or geo are parsed and
-- discarded. The statistics are one strict fold as in the standard-library version; the output
-- array is a list of records encoded with toEncoding / pairs and written with aeson's encode.
--
-- Uses aeson plus `base`, `bytestring`, `containers` and `text`.
module Main (main) where

import Data.Aeson
import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Lazy as BL
import Data.List (foldl', sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import qualified Data.Set as S
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Numeric (showFFloat)
import System.Environment (getArgs)
import System.IO (stdout)

data Rec = Rec
  { rId :: !Int,
    rName :: !T.Text,
    rActive :: !Bool,
    rScore :: !Double,
    rTags :: ![T.Text],
    rCity :: !T.Text,
    rNotes :: !(Maybe T.Text)
  }

instance FromJSON Rec where
  parseJSON = withObject "record" $ \o ->
    Rec
      <$> o .: "id"
      <*> o .: "name"
      <*> o .: "active"
      <*> o .: "score"
      <*> o .: "tags"
      <*> (o .: "address" >>= withObject "address" (.: "city"))
      <*> o .:? "notes"

newtype Doc = Doc [Rec]

instance FromJSON Doc where
  parseJSON = withObject "document" $ \o -> Doc <$> o .: "records"

-- | One element of the output array.
newtype Out = Out Rec

instance ToJSON Out where
  toJSON (Out r) = object ["id" .= rId r, "name" .= rName r, "city" .= rCity r, "score" .= rScore r]
  toEncoding (Out r) = pairs ("id" .= rId r <> "name" .= rName r <> "city" .= rCity r <> "score" .= rScore r)

data Stats = Stats !Int !Int !Double !(S.Set T.Text) !Int !(M.Map T.Text Int)

addRecord :: Stats -> Rec -> Stats
addRecord (Stats c a sc tags cps cities) r =
  Stats
    (c + 1)
    (if rActive r then a + 1 else a)
    (sc + rScore r)
    (foldl' (flip S.insert) tags (rTags r))
    (maybe cps ((cps +) . T.length) (rNotes r))
    (M.insertWith (+) (rCity r) 1 cities)

main :: IO ()
main = do
  [src, dst] <- getArgs
  Doc records <- either (error . ("invalid JSON: " ++)) id . eitherDecodeStrict' <$> BS.readFile src
  let Stats count active scoreSum tags noteCps cities =
        foldl' addRecord (Stats 0 0 0 S.empty 0 M.empty) records
      top = take 5 (sortBy (comparing (\(name, k) -> (Down k, name))) (M.toList cities))
      picked =
        sortBy (comparing (\r -> (Down (rScore r), rId r)))
          [r | r <- records, rActive r, rScore r >= 90]
  BL.writeFile dst (encode (map Out picked))
  B.hPutBuilder stdout $
    B.string7 "records=" <> B.intDec count <> B.char7 '\n'
      <> B.string7 "active=" <> B.intDec active <> B.char7 '\n'
      <> B.string7 "score_sum=" <> B.string7 (showFFloat (Just 2) scoreSum "") <> B.char7 '\n'
      <> B.string7 "unique_tags=" <> B.intDec (S.size tags) <> B.char7 '\n'
      <> B.string7 "note_codepoints=" <> B.intDec noteCps <> B.char7 '\n'
      <> mconcat [B.string7 "city=" <> TE.encodeUtf8Builder name <> B.char7 ' ' <> B.intDec k <> B.char7 '\n' | (name, k) <- top]
