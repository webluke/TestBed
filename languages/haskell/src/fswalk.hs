{-# LANGUAGE BangPatterns #-}
-- Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
--
-- Approach: an explicit stack of (path, relative path, depth). listDirectory returns the
-- names in a folder (without . and ..); each entry is classified with doesDirectoryExist,
-- files are sized with getFileSize. A directory that is a symbolic link is not followed (it
-- is counted as a file, like Python's os.scandir); the benchmark tree has none. Statistics
-- are accumulated in one strict record; per-extension totals in a Data.Map.Strict.
--
-- Haskell notes: uses `base`, `containers`, `directory` and `filepath`, all GHC boot packages.
-- On Windows `directory` calls the wide-character (W) Win32 APIs, so non-ASCII names work;
-- FilePath is a String of code points on every OS.
module Main (main) where

import Control.Monad (foldM)
import Data.Char (toLower)
import Data.List (sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import System.Directory (doesDirectoryExist, getFileSize, listDirectory, pathIsSymbolicLink)
import System.Environment (getArgs)
import System.FilePath ((</>))
import System.IO (hSetEncoding, stdout, utf8)

data Stats = Stats
  { dirs, files :: !Int
  , total :: !Integer
  , emptyDirs, nonAscii, maxDepth :: !Int
  , largest :: !(String, Integer)
  , byExt :: !(M.Map String (Int, Integer))
  }

extension :: String -> String
extension name = case break (== '.') (reverse name) of
  (rext, _ : rbase) | not (null rext), not (null rbase) -> map toLower (reverse rext)
  _ -> "(none)"

walk :: Stats -> [(FilePath, String, Int)] -> IO Stats
walk st [] = return st
walk st ((path, rel, depth) : stack) = do
  names <- listDirectory path
  let st0 = if null names && depth > 0 then st {emptyDirs = emptyDirs st + 1} else st
  (st', pushed) <- foldM visit (st0, stack) names
  walk st' pushed
  where
    visit (!s, todo) name = do
      let full = path </> name
          childRel = if null rel then name else rel ++ "/" ++ name
          d = depth + 1
          s1 =
            s
              { maxDepth = max (maxDepth s) d
              , nonAscii = if any (> '\x7f') name then nonAscii s + 1 else nonAscii s
              }
      isDir <- doesDirectoryExist full
      isLink <- if isDir then pathIsSymbolicLink full else return False
      if isDir && not isLink
        then return (s1 {dirs = dirs s1 + 1}, (full, childRel, d) : todo)
        else do
          size <- getFileSize full
          let addExt (n1, b1) (n2, b2) = let !n = n1 + n2; !b = b1 + b2 in (n, b)
          return
            ( s1
                { files = files s1 + 1
                , total = total s1 + size
                , largest = if size > snd (largest s1) then (childRel, size) else largest s1
                , byExt = M.insertWith addExt (extension name) (1, size) (byExt s1)
                }
            , todo
            )

main :: IO ()
main = do
  [root] <- getArgs
  hSetEncoding stdout utf8
  st <- walk (Stats 0 0 0 0 0 0 ("", -1) M.empty) [(root, "", 0)]
  let exts = take 10 (sortBy (comparing (\(e, (_, b)) -> (Down b, e))) (M.toList (byExt st)))
  putStr $
    unlines $
      [ "dirs=" ++ show (dirs st)
      , "files=" ++ show (files st)
      , "bytes=" ++ show (total st)
      , "empty_dirs=" ++ show (emptyDirs st)
      , "non_ascii=" ++ show (nonAscii st)
      , "max_depth=" ++ show (maxDepth st)
      , "largest=" ++ fst (largest st) ++ " " ++ show (snd (largest st))
      ]
        ++ ["ext=" ++ e ++ " " ++ show n ++ " " ++ show b | (e, (n, b)) <- exts]
