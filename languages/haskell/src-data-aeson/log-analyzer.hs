{-# LANGUAGE BangPatterns #-}
-- Task: log-analyzer - web access log statistics (combined log format + response time).
--
-- Third-party variant data-aeson: the lines are matched with regex-tdfa 1.3.2.7 (Hackage, a pure
-- Haskell POSIX extended regular expression engine; the standard-library version has a
-- hand-written scanner because no regex engine ships with GHC). The spec's expression is used
-- with its syntax adapted to POSIX ERE: \d -> [0-9], \S -> [^ ] (the file has no tabs), and the
-- (?:...) group becomes a plain group, which shifts the later group numbers by one. regex-tdfa
-- picks the leftmost-longest match rather than Perl's leftmost-first, but every part of this
-- anchored expression ends at a delimiter it cannot contain, so both accept the same lines with
-- the same groups. A line matches only if the month group is also one of the twelve names.
--
-- The log is streamed one line at a time with Data.ByteString.Char8.hGetLine; the totals are the
-- standard-library version unchanged: a Data.Set of client IPs, Data.Map.Strict maps for the
-- hours (keyed by the "YYYY-MM-DDTHH" bytes, so the map order is the output order) and for the
-- URLs (a list of response times each; sorted at the end for the nearest-rank p95).
--
-- Uses regex-tdfa plus `base`, `array`, `bytestring` and `containers`.
module Main (main) where

import Data.Array ((!))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import Data.List (elemIndex, sort, sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import qualified Data.Set as S
import System.Environment (getArgs)
import System.IO
import Text.Regex.TDFA (Regex, makeRegex, matchOnce)
import Text.Regex.TDFA.ByteString ()

data Entry = Entry !BS.ByteString !BS.ByteString !BS.ByteString !Int !Int !Int -- ip, hour key, url, status class, bytes, micros

months :: [BS.ByteString]
months = map BC.pack ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

-- | The spec's expression in POSIX ERE syntax. Groups: 1 ip, 2 (inner ip group), 3 user, 4 day,
-- 5 month, 6 year, 7 hour, 8 minute, 9 second, 10 zone, 11 method, 12 target, 13 protocol,
-- 14 status, 15 bytes, 16 referer, 17 user agent, 18 response time.
lineRegex :: Regex
lineRegex =
  makeRegex
    ( "^([0-9]{1,3}(\\.[0-9]{1,3}){3}) - ([^ ]+) \\[([0-9]{2})/([A-Z][a-z]{2})/([0-9]{4}):([0-9]{2}):([0-9]{2}):([0-9]{2}) ([+-][0-9]{4})\\] "
        ++ "\"([A-Z]+) ([^ ]+) (HTTP/[0-9]\\.[0-9])\" ([1-5][0-9][0-9]) ([0-9]+|-) \"([^\"]*)\" \"([^\"]*)\" ([0-9]+)$" ::
        String
    )

-- | Match one line (without its newline); Nothing if it is malformed.
parseLine :: BS.ByteString -> Maybe Entry
parseLine s = do
  m <- matchOnce lineRegex s
  let grp k = let (off, len) = m ! k in BS.take len (BS.drop off s)
  month <- elemIndex (grp 5) months
  let target = grp 12
      url = maybe target (`BS.take` target) (BS.elemIndex 63 target)
      two k = if k < 10 then BC.pack ('0' : show k) else BC.pack (show k)
      hour = BS.concat [grp 6, BC.singleton '-', two (month + 1), BC.singleton '-', grp 4, BC.singleton 'T', grp 7]
      bytesText = grp 15
      nBytes = if bytesText == BC.singleton '-' then 0 else number bytesText
  Just (Entry (BS.copy (grp 1)) hour (BS.copy url) (fromIntegral (BS.head (grp 14)) - 48) nBytes (number (grp 18)))
  where
    number = BS.foldl' (\acc c -> acc * 10 + fromIntegral c - 48) 0

data Acc = Acc
  { aLines :: !Int,
    aMalformed :: !Int,
    aBytes :: !Int,
    aIps :: !(S.Set BS.ByteString),
    aStatus :: !(M.Map Int Int),
    aHours :: !(M.Map BS.ByteString Int),
    aTimes :: !(M.Map BS.ByteString [Int])
  }

step :: Acc -> BS.ByteString -> Acc
step acc line = case parseLine line of
  Nothing -> acc {aLines = aLines acc + 1, aMalformed = aMalformed acc + 1}
  Just (Entry ip hour url cls nBytes micros) ->
    acc
      { aLines = aLines acc + 1,
        aBytes = aBytes acc + nBytes,
        aIps = S.insert ip (aIps acc),
        aStatus = M.insertWith (+) cls 1 (aStatus acc),
        aHours = M.insertWith (+) hour 1 (aHours acc),
        aTimes = M.insertWith (\_ old -> micros : old) url [micros] (aTimes acc)
      }

-- | count/total as a percentage with two decimals, rounded half-up in integer arithmetic.
pct :: Int -> Int -> B.Builder
pct count total = B.intDec (h `div` 100) <> B.char7 '.' <> (if h `mod` 100 < 10 then B.char7 '0' else mempty) <> B.intDec (h `mod` 100)
  where
    h = if total == 0 then 0 else (count * 20000 + total) `div` (2 * total)

main :: IO ()
main = do
  [path] <- getArgs
  acc <- withBinaryFile path ReadMode $ \h ->
    let loop !a = do
          eof <- hIsEOF h
          if eof then return a else BC.hGetLine h >>= loop . step a
     in loop (Acc 0 0 0 S.empty M.empty M.empty M.empty)
  let requests = aLines acc - aMalformed acc
      urls = M.toList (aTimes acc)
      byCount = take 10 (sortBy (comparing (\(u, ts) -> (Down (length ts), u))) urls)
      p95 =
        take 10 $
          sortBy
            (comparing (\(p, _, u) -> (Down p, u)))
            [ (sorted !! ((95 * k + 99) `div` 100 - 1), k, u) -- nearest rank: ceil(0.95 k)
            | (u, ts) <- urls,
              let k = length ts,
              k >= 20,
              let sorted = sort ts
            ]
      line a = a <> B.char7 '\n'
  hSetBinaryMode stdout True
  B.hPutBuilder stdout $
    mconcat
      [ line (B.string7 "lines=" <> B.intDec (aLines acc)),
        line (B.string7 "requests=" <> B.intDec requests),
        line (B.string7 "malformed=" <> B.intDec (aMalformed acc)),
        line (B.string7 "unique_ips=" <> B.intDec (S.size (aIps acc))),
        line (B.string7 "bytes=" <> B.intDec (aBytes acc))
      ]
      <> mconcat
        [ line (B.string7 "status " <> B.intDec c <> B.string7 "xx " <> B.intDec k <> B.char7 ' ' <> pct k requests)
        | c <- [1 .. 5],
          let k = M.findWithDefault 0 c (aStatus acc)
        ]
      <> mconcat [line (B.string7 "hour " <> B.byteString k <> B.char7 ' ' <> B.intDec v) | (k, v) <- M.toAscList (aHours acc)]
      <> mconcat
        [ line (B.string7 "top_count " <> B.intDec r <> B.char7 ' ' <> B.intDec (length ts) <> B.char7 ' ' <> B.byteString u)
        | (r, (u, ts)) <- zip [1 :: Int ..] byCount
        ]
      <> mconcat
        [ line (B.string7 "top_p95 " <> B.intDec r <> B.char7 ' ' <> B.intDec p <> B.char7 ' ' <> B.intDec k <> B.char7 ' ' <> B.byteString u)
        | (r, (p, k, u)) <- zip [1 :: Int ..] p95
        ]
