{-# LANGUAGE BangPatterns #-}
-- Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
--
-- Approach: the PPM is read as one strict ByteString and its header parsed with
-- Data.ByteString.Char8 helpers. Grayscale uses g = (299R + 587G + 114B) `div` 1000. The blur
-- is separable: a horizontal 3-tap sum per row (clamped at the edges) into an unboxed Int
-- array, then a vertical 3-tap sum of those (clamped rows) divided by 9 - identical to summing
-- all 9 neighbours. The output pixels are generated straight into a ByteString with
-- BS.unfoldrN, written after the "P5" header, and summed with a strict fold.
--
-- Haskell notes: the grayscale and row-sum images are unboxed UArray Int Int values (from the
-- `array` boot package) built with listArray from list comprehensions, which is the plain
-- declarative form and fast enough here because GHC -O2 fuses the comprehension into the
-- array fill. unsafeAt / unsafeIndex skip bounds checks for indices the code already clamps.
-- Uses `base`, `bytestring` and `array` only.
module Main (main) where

import Data.Array.Base (unsafeAt)
import Data.Array.Unboxed (UArray, listArray)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Unsafe as BU
import Data.Char (isSpace)
import System.Environment (getArgs)

-- | Parse "P6 <w> <h> <maxval><one whitespace byte>" and return (w, h, pixel bytes).
parsePpm :: BS.ByteString -> (Int, Int, BS.ByteString)
parsePpm input =
  let field s = BC.span (not . isSpace) (BC.dropWhile isSpace s)
      (magic, r1) = field input
      (ws, r2) = field r1
      (hs, r3) = field r2
      (_maxval, r4) = field r3
      readInt s = maybe (error "bad PPM header") fst (BC.readInt s)
  in if magic /= BC.pack "P6"
       then error "not a binary PPM"
       else (readInt ws, readInt hs, BS.drop 1 r4)

main :: IO ()
main = do
  [inPath, outPath] <- getArgs
  (w, h, rgb) <- parsePpm <$> BS.readFile inPath
  let n = w * h
      byte i = fromIntegral (BU.unsafeIndex rgb i) :: Int
      gray = listArray (0, n - 1)
               [ (299 * byte p + 587 * byte (p + 1) + 114 * byte (p + 2)) `div` 1000
               | i <- [0 .. n - 1], let p = 3 * i ] :: UArray Int Int
      -- horizontal pass: g[x-1] + g[x] + g[x+1] with x clamped to the row
      hsum = listArray (0, n - 1)
               [ g (max (x - 1) 0) + g x + g (min (x + 1) (w - 1))
               | y <- [0 .. h - 1], let row = y * w, let g x' = unsafeAt gray (row + x')
               , x <- [0 .. w - 1] ] :: UArray Int Int
      -- vertical pass over the row sums with y clamped, then / 9
      pixel i =
        let (y, x) = i `quotRem` w
            up = max (y - 1) 0 * w
            down = min (y + 1) (h - 1) * w
        in (unsafeAt hsum (up + x) + unsafeAt hsum (i) + unsafeAt hsum (down + x)) `div` 9
      out = fst (BS.unfoldrN n (\i -> Just (fromIntegral (pixel i), i + 1)) 0)
      header = BC.pack ("P5\n" ++ show w ++ " " ++ show h ++ "\n255\n")
      sumLoop !i !s !wsum
        | i == n = (s, wsum)
        | otherwise =
            let v = fromIntegral (BU.unsafeIndex out i) :: Int
            in sumLoop (i + 1) (s + v) (wsum + v * (i `mod` 251 + 1))
      (total, weighted) = sumLoop 0 0 0
  BS.writeFile outPath (header <> out)
  putStrLn ("width=" ++ show w)
  putStrLn ("height=" ++ show h)
  putStrLn ("sum=" ++ show total)
  putStrLn ("weighted=" ++ show weighted)
