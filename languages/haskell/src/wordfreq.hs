{-# LANGUAGE BangPatterns #-}
-- Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
--
-- Approach: the file is read in one go as a strict ByteString and lower-cased with one
-- BS.map. A strict loop then repeatedly drops separators and spans the next run of letters;
-- each word is a zero-copy slice of the buffer. Counts go into a Data.Map.Strict keyed by
-- ByteString (byte-wise Ord). The distinct words are sorted by (count descending, word
-- ascending) and the first 10 printed.
--
-- Haskell notes: GHC's boot packages have no hash map (Data.HashMap lives in the third-party
-- unordered-containers package), so the standard associative container is Data.Map.Strict,
-- a size-balanced binary tree with O(log n) lookups. Uses `base`, `bytestring` and
-- `containers`, which ship with every GHC installation.
module Main (main) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BC
import Data.List (sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import Data.Word (Word8)
import System.Environment (getArgs)

isUpper, isLower, isLetter :: Word8 -> Bool
isUpper b = b >= 65 && b <= 90
isLower b = b >= 97 && b <= 122
isLetter b = isUpper b || isLower b

toLowerAscii :: Word8 -> Word8
toLowerAscii b = if isUpper b then b + 32 else b

-- | Count every word: returns (total words, word -> count).
countWords :: BS.ByteString -> (Int, M.Map BS.ByteString Int)
countWords = go 0 M.empty
  where
    go !total !counts s
      | BS.null rest = (total, counts)
      | otherwise = go (total + 1) (M.insertWith (+) word 1 counts) after
      where
        rest = BS.dropWhile (not . isLetter) s
        (word, after) = BS.span isLetter rest

main :: IO ()
main = do
  [path] <- getArgs
  text <- BS.readFile path
  let (total, counts) = countWords (BS.map toLowerAscii text)
      top = take 10 (sortBy (comparing (\(w, c) -> (Down c, w))) (M.toList counts))
  putStrLn ("total=" ++ show total)
  putStrLn ("unique=" ++ show (M.size counts))
  mapM_ (\(w, c) -> BC.putStrLn (BC.concat [w, BC.pack (' ' : show c)])) top
