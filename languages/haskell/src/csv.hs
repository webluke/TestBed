{-# LANGUAGE BangPatterns #-}
-- Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
--
-- Approach: the file is read as one strict ByteString and split into records by a small
-- hand-written RFC 4180 parser: an unquoted field runs to the next ',', CR or LF; a quoted
-- field runs to the closing quote, where "" stands for one quote and commas and line breaks
-- are plain data. Fields are zero-copy slices unless they contain doubled quotes. A record
-- ends at CRLF (or a bare LF). Money is integer cents throughout; per-category and
-- per-customer totals live in Data.Map.Strict keyed by the field bytes, so the category
-- order is byte order.
--
-- Haskell notes: there is no CSV reader in `base` or the GHC boot packages (cassava is a
-- third-party Hackage package), so the parser is written here. Uses `base`, `bytestring`
-- and `containers`.
module Main (main) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import Data.List (elemIndex, foldl')
import qualified Data.Map.Strict as M
import Data.Maybe (fromJust)
import System.Environment (getArgs)
import System.IO (stdout)

-- | Parse one field: (field text, rest starting at the delimiter).
field :: BS.ByteString -> (BS.ByteString, BS.ByteString)
field s = case BS.uncons s of
  Just (34, body) -> quoted body []
  _ -> BS.break (\c -> c == 44 || c == 13 || c == 10) s
  where
    quoted body acc = case BS.elemIndex 34 body of
      Nothing -> error "unterminated quoted field"
      Just k ->
        let piece = BS.take k body
            after = BS.drop (k + 1) body
         in case BS.uncons after of
              Just (34, more) -> quoted more (BC.singleton '"' : piece : acc) -- "" = one quote
              _ -> (BS.concat (reverse (piece : acc)), after)

-- | Parse one record: (fields, rest after the line break).
record :: BS.ByteString -> ([BS.ByteString], BS.ByteString)
record = go []
  where
    go acc s =
      let (f, rest) = field s
          acc' = f : acc
       in case BS.uncons rest of
            Nothing -> (reverse acc', BS.empty)
            Just (44, r) -> go acc' r
            Just (13, r) -> (reverse acc', if BS.take 1 r == BC.singleton '\n' then BS.drop 1 r else r)
            Just (_, r) -> (reverse acc', r) -- LF

records :: BS.ByteString -> [[BS.ByteString]]
records s
  | BS.null s = []
  | otherwise = let (r, rest) = record s in r : records rest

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
  input <- BS.readFile path
  let header : rows = records input
      col name = fromJust (elemIndex (BC.pack name) header)
      [ci, qi, pi', ui, mi] = map col ["category", "quantity", "unit_price", "customer", "comment"]
      step (Acc n multi cats custs) rec =
        let qty = readInt (rec !! qi)
            revenue = qty * cents (rec !! pi')
            comment = rec !! mi
            isMulti = BS.elem 10 comment || BS.elem 13 comment
            add (Cat a b c) (Cat x y z) = Cat (a + x) (b + y) (c + z)
         in Acc
              (n + 1)
              (if isMulti then multi + 1 else multi)
              (M.insertWith add (rec !! ci) (Cat 1 qty revenue) cats)
              (M.insertWith (+) (rec !! ui) revenue custs)
      Acc count multiline cats custs = foldl' step (Acc 0 0 M.empty M.empty) rows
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
