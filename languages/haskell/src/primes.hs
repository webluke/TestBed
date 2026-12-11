{-# LANGUAGE BangPatterns #-}
-- Task: primes - Sieve of Eratosthenes up to N.
--
-- Approach: a mutable unboxed array of N+1 Bool flags (STUArray, built in the ST monad and
-- frozen with runSTUArray). Multiples of each prime i are cleared from i*i with step i; then a
-- strict loop over the frozen UArray counts, sums and finds the largest prime.
--
-- Haskell notes: uses the `array` boot package that ships with every GHC. An unboxed Bool
-- array is bit-packed by GHC (N/8 bytes). unsafeRead/unsafeWrite/unsafeAt (Data.Array.Base)
-- skip bounds checks inside loops whose indices are already bounded by the loop condition.
module Main (main) where

import Control.Monad (forM_, when)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.ST (newArray, runSTUArray)
import Data.Array.Unboxed (UArray)
import System.Environment (getArgs)

sieve :: Int -> UArray Int Bool
sieve n = runSTUArray $ do
  flags <- newArray (0, n) True
  forM_ [0, 1] $ \i -> when (i <= n) $ unsafeWrite flags i False
  let outer !i
        | i * i > n = return ()
        | otherwise = do
            isPrime <- unsafeRead flags i
            when isPrime $ clear (i * i) i
            outer (i + 1)
      clear !j !step
        | j > n = return ()
        | otherwise = unsafeWrite flags j False >> clear (j + step) step
  outer 2
  return flags

main :: IO ()
main = do
  [arg] <- getArgs
  let n = read arg :: Int
      flags = sieve n
      -- strict accumulation of (count, sum, largest) over indices 0..n
      go !p !count !total !largest
        | p > n = (count, total, largest)
        | unsafeAt flags p = go (p + 1) (count + 1) (total + p) p
        | otherwise = go (p + 1) count total largest
      (c, s, l) = go 0 (0 :: Int) (0 :: Int) (0 :: Int)
  putStrLn ("count=" ++ show c)
  putStrLn ("sum=" ++ show s)
  putStrLn ("last=" ++ show l)
