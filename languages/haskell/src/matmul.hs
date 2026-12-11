{-# LANGUAGE BangPatterns #-}
-- Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
--
-- Approach: A and B are flat row-major unboxed Double arrays (UArray Int Double) filled from
-- one lazy stream of Park-Miller LCG values (seed 42): the first n*n values go to A, the next
-- n*n to B. B is transposed first so every C[i][j] is a dot product of two contiguous rows.
-- C itself is never stored: each element is added to the running total (and to the trace
-- when i == j) as soon as it is computed.
--
-- Haskell notes: uses the `array` boot package. Int is 64-bit, so the LCG product (< 2^47)
-- is exact. The inner loops are strict recursive functions over unboxed arrays (unsafeAt
-- skips bounds checks on indices the loops already bound), which GHC -O2 compiles to tight
-- unboxed Double arithmetic.
module Main (main) where

import Data.Array.Base (unsafeAt)
import Data.Array.Unboxed (UArray, listArray)
import System.Environment (getArgs)
import Text.Printf (printf)

-- | The shared Park-Miller "minimal standard" LCG as an infinite stream.
lcg :: Int -> [Int]
lcg seed = drop 1 (iterate (\s -> s * 48271 `mod` 2147483647) seed)

main :: IO ()
main = do
  [arg] <- getArgs
  let n = read arg :: Int
      nn = n * n
      values = map (\v -> fromIntegral v / 2147483647.0) (lcg 42) :: [Double]
      (aList, rest) = splitAt nn values
      a = listArray (0, nn - 1) aList :: UArray Int Double
      b = listArray (0, nn - 1) (take nn rest) :: UArray Int Double
      -- bt[j*n + k] = b[k*n + j]
      bt = listArray (0, nn - 1) [unsafeAt b (k * n + j) | j <- [0 .. n - 1], k <- [0 .. n - 1]]
             :: UArray Int Double

      dot !i !j = go 0 0
        where
          ai = i * n
          bj = j * n
          go !k !acc
            | k == n = acc
            | otherwise = go (k + 1) (acc + unsafeAt a (ai + k) * unsafeAt bt (bj + k))

      loop !i !j !tr !total
        | i == n = (tr, total)
        | j == n = loop (i + 1) 0 tr total
        | otherwise =
            let c = dot i j
            in loop i (j + 1) (if i == j then tr + c else tr) (total + c)

      (trace, total) = loop 0 0 0 0
  printf "trace=%.6f\n" trace
  printf "sum=%.6f\n" total
