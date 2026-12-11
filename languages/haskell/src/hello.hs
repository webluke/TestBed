-- Task: hello - print one line. Measures start-up cost of a GHC-compiled native executable
-- (the GHC runtime system initialises its heap and capabilities before main runs).
module Main (main) where

main :: IO ()
main = putStrLn "Hello, World!"
