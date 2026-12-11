{-# LANGUAGE BangPatterns #-}
-- Task: sort - generate N LCG integers (seed 12345), sort them, print statistics.
--
-- Approach: the N values are produced as an ordinary Haskell list (the language's standard
-- sequence type; there is no separate "growable array" in base) and sorted with
-- Data.List.sort, the standard library sort (a bottom-up merge sort that exploits existing
-- runs). The sorted list is copied into an unboxed array so min/max/median are O(1) lookups,
-- and the checksum is one strict left fold.
--
-- Haskell notes: Data.List.sort is purely functional, so it allocates new cons cells on every
-- merge pass and each element is a boxed Int; that costs far more memory and time than an
-- in-place sort of an unboxed array would. An STUArray quicksort would be faster but is not
-- the standard library's sort, which the task asks for, so the idiomatic list sort is used.
-- Uses `base` and the `array` boot package only.
module Main (main) where

import Data.Array.Unboxed (UArray, listArray, (!))
import Data.List (foldl', sort)
import System.Environment (getArgs)

-- | The shared Park-Miller "minimal standard" LCG as an infinite stream.
lcg :: Int -> [Int]
lcg seed = drop 1 (iterate (\s -> s * 48271 `mod` 2147483647) seed)

main :: IO ()
main = do
  [arg] <- getArgs
  let n = read arg :: Int
      sorted = listArray (0, n - 1) (sort (take n (lcg 12345))) :: UArray Int Int
      checksum = foldl' (\ !acc i -> acc + (sorted ! i `mod` 1000) * (i `mod` 1000)) 0 [0 .. n - 1]
  putStrLn ("min=" ++ show (sorted ! 0))
  putStrLn ("max=" ++ show (sorted ! (n - 1)))
  putStrLn ("median=" ++ show (sorted ! (n `div` 2)))
  putStrLn ("checksum=" ++ show (checksum :: Int))
