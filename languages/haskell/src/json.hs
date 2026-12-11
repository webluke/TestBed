{-# LANGUAGE BangPatterns #-}
-- Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
--
-- Approach: a hand-written recursive-descent parser (RFC 8259) works on the strict ByteString
-- of the whole file by index. Strings become Data.Text: an escape-free string is a single
-- UTF-8 decode of its byte slice, otherwise the pieces between escapes are decoded and joined,
-- with \uXXXX surrogate pairs combined into one code point. Numbers keep their exact decimal
-- mantissa and exponent until the end, then become a correctly rounded Double (fast path for
-- small exponents, fromRational otherwise). One strict fold computes the statistics; the
-- output file is produced with a ByteString Builder and a small hand-written serializer.
--
-- Haskell notes: neither `base` nor any GHC boot package has JSON support (aeson is a
-- third-party Hackage package), so parser and serializer are written here. Uses `base`,
-- `bytestring`, `containers` (Map/Set) and `text` (code-point strings: T.length counts code
-- points), all of which ship with GHC.
module Main (main) where

import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Unsafe as BU
import Data.Char (chr, ord)
import Data.List (foldl', sortBy)
import qualified Data.Map.Strict as M
import Data.Ord (Down (..), comparing)
import Data.Ratio ((%))
import qualified Data.Set as S
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Word (Word8)
import Numeric (showFFloat)
import System.Environment (getArgs)
import System.IO (IOMode (..), stdout, withBinaryFile)

data Value
  = JNull
  | JBool !Bool
  | JNum !Double
  | JStr !T.Text
  | JArr [Value]
  | JObj [(T.Text, Value)]

-- | A parse result: the value and the index just after it.
data R a = R !a {-# UNPACK #-} !Int

------------------------------------------------------------------------------------------
-- Parser

parseJSON :: BS.ByteString -> Value
parseJSON s = case value (skipWs 0) of
  R v i
    | skipWs i == n -> v
    | otherwise -> failAt i "trailing data after the document"
  where
    n = BS.length s
    at i = if i < n then BU.unsafeIndex s i else 0
    failAt :: Int -> String -> a
    failAt i msg = error ("invalid JSON at byte " ++ show i ++ ": " ++ msg)

    isWs c = c == 32 || c == 10 || c == 13 || c == 9
    skipWs !i
      | i < n && isWs (BU.unsafeIndex s i) = skipWs (i + 1)
      | otherwise = i

    value i = case at i of
      123 -> object (skipWs (i + 1))
      91 -> array (skipWs (i + 1))
      34 -> case string (i + 1) of R t j -> R (JStr t) j
      116 -> literal i "true" (JBool True)
      102 -> literal i "false" (JBool False)
      110 -> literal i "null" JNull
      c | c == 45 || isDigit c -> number i
      _ -> failAt i "unexpected character"

    literal i word v
      | BC.pack word `BS.isPrefixOf` BU.unsafeDrop i s = R v (i + length word)
      | otherwise = failAt i "bad literal"

    object i
      | at i == 125 = R (JObj []) (i + 1)
      | otherwise = members [] i
      where
        members acc j
          | at j /= 34 = failAt j "expected a string key"
          | otherwise =
              case string (j + 1) of
                R k j1 ->
                  let j2 = skipWs j1
                   in if at j2 /= 58
                        then failAt j2 "expected ':'"
                        else case value (skipWs (j2 + 1)) of
                          R v j3 ->
                            let j4 = skipWs j3
                                acc' = (k, v) : acc
                             in case at j4 of
                                  44 -> members acc' (skipWs (j4 + 1))
                                  125 -> R (JObj (reverse acc')) (j4 + 1)
                                  _ -> failAt j4 "expected ',' or '}'"

    array i
      | at i == 93 = R (JArr []) (i + 1)
      | otherwise = elements [] i
      where
        elements acc j = case value j of
          R v j1 ->
            let j2 = skipWs j1
             in case at j2 of
                  44 -> elements (v : acc) (skipWs (j2 + 1))
                  93 -> R (JArr (reverse (v : acc))) (j2 + 1)
                  _ -> failAt j2 "expected ',' or ']'"

    -- i is just after the opening quote
    string i = scan i False
      where
        scan !j !escaped
          | j >= n = failAt i "unterminated string"
          | otherwise = case BU.unsafeIndex s j of
              34 ->
                let raw = BU.unsafeTake (j - i) (BU.unsafeDrop i s)
                 in R (if escaped then unescape raw else TE.decodeUtf8 raw) (j + 1)
              92 -> scan (j + 2) True
              c | c < 32 -> failAt j "control character in string"
              _ -> scan (j + 1) escaped

    -- The body of a string that contains backslashes.
    unescape raw = T.concat (go raw)
      where
        go r = case BS.break (== 92) r of
          (plain, rest)
            | BS.null rest -> [TE.decodeUtf8 plain]
            | otherwise -> TE.decodeUtf8 plain : escape (BU.unsafeTail rest)
        escape r = case BS.uncons r of
          Just (c, r')
            | c == 117 -> unicode (hex4 r') (BS.drop 4 r')
            | otherwise -> T.singleton (simple c) : go r'
          Nothing -> error "invalid JSON: bad escape"
        unicode hi r
          | hi >= 0xD800 && hi < 0xDC00
          , BS.take 2 r == BC.pack "\\u"
          , lo <- hex4 (BS.drop 2 r)
          , lo >= 0xDC00 && lo < 0xE000 =
              T.singleton (chr (0x10000 + (hi - 0xD800) * 0x400 + (lo - 0xDC00))) : go (BS.drop 6 r)
          | otherwise = T.singleton (chr hi) : go r -- a lone surrogate becomes U+FFFD in Text
        simple c = case c of
          34 -> '"'
          92 -> '\\'
          47 -> '/'
          98 -> '\b'
          102 -> '\f'
          110 -> '\n'
          114 -> '\r'
          116 -> '\t'
          _ -> error "invalid JSON: bad escape"
        hex4 r
          | BS.length r < 4 = error "invalid JSON: short \\u escape"
          | otherwise = BS.foldl' (\acc c -> acc * 16 + hexDigit c) 0 (BS.take 4 r)
        hexDigit c
          | isDigit c = fromIntegral c - 48
          | c >= 97 && c <= 102 = fromIntegral c - 87
          | c >= 65 && c <= 70 = fromIntegral c - 55
          | otherwise = error "invalid JSON: bad hex digit"

    -- -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
    number i0 =
      let neg = at i0 == 45
          i1 = if neg then i0 + 1 else i0
          (intDigits, i2) = digits i1 0
          (fracDigits, mant, i3) =
            if at i2 == 46
              then let (fd, j) = digits (i2 + 1) intDigits in (j - i2 - 1, fd, j)
              else (0, intDigits, i2)
          (expo, i4) =
            if at i3 == 101 || at i3 == 69
              then
                let sgn = at (i3 + 1)
                    k = if sgn == 43 || sgn == 45 then i3 + 2 else i3 + 1
                    (e, j) = digits k 0
                 in if j == k then failAt j "bad exponent" else (if sgn == 45 then negate e else e, j)
              else (0, i3)
          d = toDouble mant (fromInteger expo - fracDigits)
       in if i2 == i1 || (at i1 == 48 && i2 > i1 + 1) || (at i2 == 46 && i3 == i2 + 1)
            then failAt i0 "bad number"
            else R (JNum (if neg then negate d else d)) i4
      where
        digits :: Int -> Integer -> (Integer, Int)
        digits !j !acc
          | isDigit (at j) = digits (j + 1) (acc * 10 + fromIntegral (at j - 48))
          | otherwise = (acc, j)

isDigit :: Word8 -> Bool
isDigit c = c >= 48 && c <= 57

-- | mantissa * 10^e, correctly rounded.
toDouble :: Integer -> Int -> Double
toDouble m e
  | m == 0 = 0
  | m < 2 ^ (53 :: Int) && e >= 0 && e <= 22 = fromInteger m * 10 ^ e
  | m < 2 ^ (53 :: Int) && e < 0 && e >= -22 = fromInteger m / 10 ^ negate e
  | e > 400 = 1 / 0
  | e < -800 = 0
  | e >= 0 = fromInteger (m * 10 ^ e)
  | otherwise = fromRational (m % (10 ^ negate e))

------------------------------------------------------------------------------------------
-- Accessors

field :: String -> Value -> Value
field k (JObj kvs) = maybe JNull id (lookup (T.pack k) kvs)
field _ _ = JNull

num :: Value -> Double
num (JNum d) = d
num _ = 0

text :: Value -> T.Text
text (JStr t) = t
text _ = T.empty

isTrue :: Value -> Bool
isTrue (JBool b) = b
isTrue _ = False

------------------------------------------------------------------------------------------
-- Serializer

jsonString :: T.Text -> B.Builder
jsonString t = B.char7 '"' <> T.foldr (\c b -> esc c <> b) mempty t <> B.char7 '"'
  where
    esc '"' = B.string7 "\\\""
    esc '\\' = B.string7 "\\\\"
    esc c
      | ord c < 32 = B.string7 "\\u00" <> B.word8HexFixed (fromIntegral (ord c))
      | otherwise = B.charUtf8 c

jsonNumber :: Double -> B.Builder
jsonNumber d
  | d == fromInteger r && abs d < 1e15 = B.integerDec r
  | otherwise = B.string7 (show d) -- e.g. 95.5 or 1.0e-2: both valid JSON
  where
    r = round d

------------------------------------------------------------------------------------------

data Stats = Stats
  { sCount :: !Int
  , sActive :: !Int
  , sScore :: !Double
  , sTags :: !(S.Set T.Text)
  , sNoteCps :: !Int
  , sCities :: !(M.Map T.Text Int)
  }

addRecord :: Stats -> Value -> Stats
addRecord (Stats c a sc tags cps cities) r =
  Stats
    (c + 1)
    (if isTrue (field "active" r) then a + 1 else a)
    (sc + num (field "score" r))
    (case field "tags" r of
       JArr ts -> foldl' (\set t -> S.insert (text t) set) tags ts
       _ -> tags)
    (case field "notes" r of
       JStr t -> cps + T.length t
       _ -> cps)
    (M.insertWith (+) (text (field "city" (field "address" r))) 1 cities)

main :: IO ()
main = do
  [src, dst] <- getArgs
  doc <- parseJSON <$> BS.readFile src
  let records = case field "records" doc of
        JArr rs -> rs
        _ -> error "no records array"
      Stats count active scoreSum tags noteCps cities =
        foldl' addRecord (Stats 0 0 0 S.empty 0 M.empty) records
      top = take 5 (sortBy (comparing (\(name, k) -> (Down k, name))) (M.toList cities))
      picked =
        sortBy (comparing (\r -> (Down (num (field "score" r)), num (field "id" r))))
          [r | r <- records, isTrue (field "active" r), num (field "score" r) >= 90]
      entry r =
        B.string7 "{\"id\":" <> jsonNumber (num (field "id" r))
          <> B.string7 ",\"name\":" <> jsonString (text (field "name" r))
          <> B.string7 ",\"city\":" <> jsonString (text (field "city" (field "address" r)))
          <> B.string7 ",\"score\":" <> jsonNumber (num (field "score" r))
          <> B.char7 '}'
      outJson = B.char7 '[' <> mconcat (zipWith (\k r -> (if k == 0 then mempty else B.char7 ',') <> entry r) [0 :: Int ..] picked) <> B.char7 ']'
  withBinaryFile dst WriteMode $ \h -> B.hPutBuilder h outJson
  B.hPutBuilder stdout $
    B.string7 "records=" <> B.intDec count <> B.char7 '\n'
      <> B.string7 "active=" <> B.intDec active <> B.char7 '\n'
      <> B.string7 "score_sum=" <> B.string7 (showFFloat (Just 2) scoreSum "") <> B.char7 '\n'
      <> B.string7 "unique_tags=" <> B.intDec (S.size tags) <> B.char7 '\n'
      <> B.string7 "note_codepoints=" <> B.intDec noteCps <> B.char7 '\n'
      <> mconcat [B.string7 "city=" <> TE.encodeUtf8Builder name <> B.char7 ' ' <> B.intDec k <> B.char7 '\n' | (name, k) <- top]
