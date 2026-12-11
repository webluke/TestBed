{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE OverloadedStrings #-}
-- Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
--
-- Third-party variant data-aeson: cassava 0.5.4.1 (Hackage; last release 2025-09, over a year
-- ago). The file is read lazily and decoded with Data.Csv.Streaming.decodeByName into typed rows
-- (a FromNamedRecord instance picks the columns by header name), one record at a time; cassava
-- handles the quoting rules: quoted fields, "" for a quote, CRLF record ends and line breaks inside
-- quotes. quantity is converted to Int by cassava; unit_price stays bytes and is turned into
-- integer cents by hand, never through a float. Totals live in Data.Map.Strict keyed by the field
-- bytes, so the category order is byte order, as in the standard-library version.
--
-- Uses cassava plus `base`, `bytestring` and `containers`.
module Main (main) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Lazy as BL
import Data.Csv (FromNamedRecord (..), (.:))
import qualified Data.Csv.Streaming as CS
import Data.List (foldl')
import qualified Data.Map.Strict as M
import System.Environment (getArgs)
import System.IO (stdout)

data Row = Row !BS.ByteString !Int !BS.ByteString !BS.ByteString !BS.ByteString -- category, quantity, unit_price, customer, comment

instance FromNamedRecord Row where
  parseNamedRecord r = Row <$> r .: "category" <*> r .: "quantity" <*> r .: "unit_price" <*> r .: "customer" <*> r .: "comment"

cents :: BS.ByteString -> Int
cents price = case BC.split '.' price of
  [whole, frac] -> readInt whole * 100 + readInt frac
  _ -> error ("bad price: " ++ BC.unpack price)

readInt :: BS.ByteString -> Int
readInt b = case BC.readInt b of
  Just (n, rest) | BS.null rest -> n
  _ -> error ("bad integer: " ++ BC.unpack b)

money :: Int -> B.Builder
money c = B.intDec (c `div` 100) <> B.char7 '.' <> (if r < 10 then B.char7 '0' else mempty) <> B.intDec r
  where
    r = c `mod` 100

data Cat = Cat !Int !Int !Int -- rows, quantity, revenue (cents)

data Acc = Acc !Int !Int !(M.Map BS.ByteString Cat) !(M.Map BS.ByteString Int)

main :: IO ()
main = do
  [path] <- getArgs
  input <- BL.readFile path
  let rows = case CS.decodeByName input of
        Left err -> error ("bad CSV header: " ++ err)
        Right (_, rs) -> rs
      step (Acc n multi cats custs) (Row cat qty price cust comment) =
        let revenue = qty * cents price
            isMulti = BS.elem 10 comment || BS.elem 13 comment
            add (Cat a b c) (Cat x y z) = Cat (a + x) (b + y) (c + z)
         in Acc
              (n + 1)
              (if isMulti then multi + 1 else multi)
              (M.insertWith add (BS.copy cat) (Cat 1 qty revenue) cats)
              (M.insertWith (+) (BS.copy cust) revenue custs)
      -- Records stream lazily; a row cassava cannot convert stops the run.
      fold !acc (CS.Cons (Right r) more) = fold (step acc r) more
      fold _ (CS.Cons (Left err) _) = error ("bad CSV record: " ++ err)
      fold _ (CS.Nil (Just err) _) = error ("bad CSV: " ++ err)
      fold acc (CS.Nil Nothing _) = acc
      Acc count multiline cats custs = fold (Acc 0 0 M.empty M.empty) rows
      -- M.toList is in ascending key order, so keeping the first maximum breaks ties by name.
      (bestName, bestRev) =
        foldl' (\best@(_, br) (k, v) -> if v > br then (k, v) else best) (BS.empty, -1) (M.toList custs)
      line b = b <> B.char7 '\n'
  B.hPutBuilder stdout $
    line (B.string7 "rows=" <> B.intDec count)
      <> line (B.string7 "multiline=" <> B.intDec multiline)
      <> mconcat
        [ line (B.byteString cat <> B.char7 '|' <> B.intDec r <> B.char7 '|' <> B.intDec q <> B.char7 '|' <> money rev)
        | (cat, Cat r q rev) <- M.toList cats
        ]
      <> line (B.string7 "top_customer=" <> B.byteString bestName <> B.char7 '|' <> money bestRev)
