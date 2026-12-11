{-# LANGUAGE BangPatterns #-}
-- Task: log-analyzer - web access log statistics (combined log format + response time).
--
-- Approach: the log is streamed one line at a time with Data.ByteString.hGetLine. Each line is
-- checked by a HAND-WRITTEN left-to-right scanner that implements the spec's regular expression
-- field by field, as a chain of Maybe steps over byte positions: IP (four 1-3 digit groups),
-- " - ", user, "[DD/Mon/YYYY:HH:MM:SS +zzzz]", the quoted request, status, bytes, two quoted
-- strings and the response time up to the end of the line. Every part of the expression ends at
-- a fixed delimiter that the part itself cannot contain (a space, a quote, a non-digit), so one
-- forward scan without backtracking accepts exactly the lines the regex accepts. Lines that fail
-- are counted as malformed.
--
-- Totals are kept in a strict accumulator: a Data.Set of client IPs, Data.Map.Strict maps for
-- the hours (keyed by the "YYYY-MM-DDTHH" bytes, so the map order is the output order) and for
-- the URLs (a list of response times each; sorted at the end for the nearest-rank p95).
--
-- Haskell notes: no regular expression engine ships with GHC (regex-posix, regex-tdfa are
-- third-party Hackage packages), hence the hand-written parser. Uses `base`, `bytestring` and
-- `containers`. Keys are BS.copy'd so they do not keep whole line buffers alive.
module Main (main) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Unsafe as BU
import Data.List (elemIndex, sort, sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import qualified Data.Set as S
import Data.Word (Word8)
import System.Environment (getArgs)
import System.IO

data Entry = Entry !BS.ByteString !BS.ByteString !BS.ByteString !Int !Int !Int -- ip, hour key, url, status class, bytes, micros

months :: [BS.ByteString]
months = map BC.pack ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

isDigit :: Word8 -> Bool
isDigit c = c >= 48 && c <= 57

-- | Scan one line (without its newline); Nothing if it is malformed.
parseLine :: BS.ByteString -> Maybe Entry
parseLine s = do
  ipEnd <- digits 1 3 0 >>= lit "." >>= digits 1 3 >>= lit "." >>= digits 1 3 >>= lit "." >>= digits 1 3
  ddStart <- lit " - " ipEnd >>= until1 32 >>= lit " ["
  monStart <- digits 2 2 ddStart >>= lit "/"
  month <- elemIndex (slice monStart 3) months
  yyyyStart <- lit "/" (monStart + 3)
  hhStart <- digits 4 4 yyyyStart >>= lit ":"
  reqStart <-
    digits 2 2 hhStart >>= lit ":" >>= digits 2 2 >>= lit ":" >>= digits 2 2 >>= lit " "
      >>= sign >>= digits 4 4 >>= lit "] \""
  targetStart <- upper1 reqStart >>= lit " "
  targetEnd <- until1 32 targetStart
  statusStart <- lit " HTTP/" targetEnd >>= digits 1 1 >>= lit "." >>= digits 1 1 >>= lit "\" "
  statusEnd <- digits 3 3 statusStart
  let first = BU.unsafeIndex s statusStart
  if first < 49 || first > 53 then Nothing else Just ()
  bytesStart <- lit " " statusEnd
  (bytesEnd, nBytes) <-
    if bytesStart < n && BU.unsafeIndex s bytesStart == 45
      then Just (bytesStart + 1, 0)
      else do
        e <- digits 1 maxBound bytesStart
        Just (e, number bytesStart e)
  microsStart <- lit " \"" bytesEnd >>= quoteEnd >>= lit "\" \"" >>= quoteEnd >>= lit "\" "
  microsEnd <- digits 1 maxBound microsStart
  if microsEnd /= n then Nothing else Just ()
  let target = slice targetStart (targetEnd - targetStart)
      url = maybe target (`BS.take` target) (BS.elemIndex 63 target)
      two k = if k < 10 then BC.pack ('0' : show k) else BC.pack (show k)
      hour = BS.concat [slice yyyyStart 4, BC.singleton '-', two (month + 1), BC.singleton '-', slice ddStart 2, BC.singleton 'T', slice hhStart 2]
  Just (Entry (BS.copy (BS.take ipEnd s)) hour (BS.copy url) (fromIntegral first - 48) nBytes (number microsStart microsEnd))
  where
    n = BS.length s
    slice i k = BS.take k (BS.drop i s)
    -- a run of mn..mx digits at i; every digit group is followed by a non-digit, so a longer run never matches
    digits mn mx i =
      let j = i + BS.length (BS.takeWhile isDigit (BS.drop i s))
       in if j - i >= mn && j - i <= mx then Just j else Nothing
    lit str i =
      let t = BC.pack str
       in if t `BS.isPrefixOf` BS.drop i s then Just (i + BS.length t) else Nothing
    -- one or more bytes other than c; stops on c
    until1 c i = case BS.elemIndex c (BS.drop i s) of
      Just k | k > 0 -> Just (i + k)
      _ -> Nothing
    upper1 i =
      let k = BS.length (BS.takeWhile (\c -> c >= 65 && c <= 90) (BS.drop i s))
       in if k > 0 then Just (i + k) else Nothing
    sign i = if i < n && (BU.unsafeIndex s i == 43 || BU.unsafeIndex s i == 45) then Just (i + 1) else Nothing
    -- any bytes except '"' (possibly none); stops on the quote
    quoteEnd i = fmap (i +) (BS.elemIndex 34 (BS.drop i s))
    number i j = BS.foldl' (\acc c -> acc * 10 + fromIntegral c - 48) 0 (slice i (j - i))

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
          if eof then return a else BS.hGetLine h >>= loop . step a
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
