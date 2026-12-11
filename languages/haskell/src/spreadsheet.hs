{-# LANGUAGE BangPatterns #-}
-- Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
--
-- Approach: every formula is split into tokens by a hand-written scanner over its ByteString and
-- parsed by recursive descent (one function per grammar level, each returning the rest of the
-- token list) into an Expr tree. The defined cells a formula mentions (refs and range members,
-- in every IF branch) are its static dependencies. Cells are evaluated in dependency order with
-- Kahn's algorithm: an explicit queue in an unboxed array and a mutable IOArray of values, so the
-- 10,000-cell chain cannot overflow anything; formula cells the queue never reaches are on, or
-- downstream of, a cycle and become #CYCLE. Only the evaluation of one formula's tree recurses,
-- bounded by the formula's text.
--
-- Haskell notes: a value is `V Double` or `E Err`. Number literals are converted with
-- fromRational from their exact decimal value (GHC rounds that correctly). (**) on Double is
-- C's pow from libm, so (-2)**0.5 is NaN and 10**400 is Infinity, which become #NUM. %.10g is
-- formatted exactly: toRational gives the double's exact value, scaled by a power of ten and
-- rounded with `round` (half-even, like C's printf on an exact tie). Uses `base`, `bytestring`,
-- `containers` and `array` (GHC boot packages).
module Main (main) where

import Control.Monad (forM_, when)
import Data.Array
import Data.Array.IO
import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Char8 as BC
import Data.IORef
import qualified Data.IntMap.Strict as IM
import qualified Data.IntSet as IS
import Data.List (foldl', sortOn)
import Data.Maybe (mapMaybe)
import Data.Ratio ((%))
import Data.Word (Word8)
import System.Environment (getArgs)
import System.IO (hSetBinaryMode, stdout)

data Err = Cycle | Div0 | NumErr deriving (Eq)

data Val = V !Double | E !Err

data Op = Add | Sub | Mul | Div | Pow | Lt | Gt | Le | Ge | Eq | Ne deriving (Eq)

data Expr
  = Num !Double
  | Ref !Int -- cell key
  | Range !Int !Int !Int !Int -- c1 r1 c2 r2, normalised
  | Neg Expr
  | Bin !Op Expr Expr
  | Fn !BS.ByteString [Expr]

data Tok = TNum !Double | TRef !Int !Int | TName !BS.ByteString | TOp !BS.ByteString | TEnd deriving (Eq)

cellKey :: Int -> Int -> Int
cellKey col row = col * 4294967296 + row

colIndex :: BS.ByteString -> Int
colIndex = BS.foldl' (\n c -> n * 26 + fromIntegral c - 64) 0

isDigit, isUpper :: Word8 -> Bool
isDigit c = c >= 48 && c <= 57
isUpper c = c >= 65 && c <= 90

-- | Correctly rounded double of [0-9]+(.[0-9]+)? with an optional leading '-'.
decimal :: BS.ByteString -> Double
decimal t = case BS.uncons t of
  Just (45, rest) -> negate (decimal rest)
  _ ->
    let (whole, frac) = BC.break (== '.') t
        digitsOf = BS.foldl' (\n c -> n * 10 + fromIntegral c - 48) (0 :: Integer)
        f = BS.drop 1 frac
     in fromRational (digitsOf (BS.append whole f) % (10 ^ BS.length f))

tokenize :: BS.ByteString -> [Tok]
tokenize s = case BS.uncons s of
  Nothing -> []
  Just (32, rest) -> tokenize rest
  Just (c, _)
    | isDigit c ->
        let (intPart, rest) = BS.span isDigit s
         in case BS.uncons rest of
              Just (46, more) | not (BS.null more) && isDigit (BS.head more) ->
                let (fracPart, rest') = BS.span isDigit more
                 in TNum (decimal (BS.concat [intPart, BC.singleton '.', fracPart])) : tokenize rest'
              _ -> TNum (decimal intPart) : tokenize rest
    | isUpper c ->
        let (letters, rest) = BS.span isUpper s
            (digits, rest') = BS.span isDigit rest
         in if BS.null digits
              then TName letters : tokenize rest
              else TRef (colIndex letters) (read (BC.unpack digits)) : tokenize rest'
    | BS.take 2 s `elem` map BC.pack ["<>", "<=", ">="] -> TOp (BS.take 2 s) : tokenize (BS.drop 2 s)
    | BC.elem (BC.head s) (BC.pack "+-*/^(),:<>=") -> TOp (BS.take 1 s) : tokenize (BS.drop 1 s)
    | otherwise -> error ("bad formula: " ++ BC.unpack s)

-- | Recursive descent; every level returns (tree, remaining tokens).
parseFormula :: BS.ByteString -> Expr
parseFormula text = case compareE (tokenize text) of
  (e, []) -> e
  _ -> error ("trailing tokens: " ++ BC.unpack text)
  where
    op t = TOp (BC.pack t)
    peek ts = case ts of [] -> TEnd; (t : _) -> t
    expect t ts = if peek ts == op t then drop 1 ts else error ("expected " ++ t ++ " in " ++ BC.unpack text)
    binOp t = lookup t [("+", Add), ("-", Sub), ("*", Mul), ("/", Div), ("<", Lt), (">", Gt), ("<=", Le), (">=", Ge), ("=", Eq), ("<>", Ne)]
    opOf ts allowed = case peek ts of
      TOp o | BC.unpack o `elem` allowed -> binOp (BC.unpack o)
      _ -> Nothing
    compareE ts =
      let (a, ts1) = additive ts
       in case opOf ts1 ["<", ">", "<=", ">=", "=", "<>"] of
            Just o -> let (b, ts2) = additive (drop 1 ts1) in (Bin o a b, ts2)
            Nothing -> (a, ts1)
    leftAssoc next allowed ts =
      let (a, ts1) = next ts
          go acc rest = case opOf rest allowed of
            Just o -> let (b, rest') = next (drop 1 rest) in go (Bin o acc b) rest'
            Nothing -> (acc, rest)
       in go a ts1
    additive = leftAssoc term ["+", "-"]
    term = leftAssoc unary ["*", "/"]
    unary ts
      | peek ts == op "-" = let (e, ts1) = unary (drop 1 ts) in (Neg e, ts1)
      | otherwise = power ts
    power ts =
      let (base, ts1) = primary ts
       in if peek ts1 == op "^"
            then let (ex, ts2) = unary (drop 1 ts1) in (Bin Pow base ex, ts2) -- right-associative
            else (base, ts1)
    primary ts = case ts of
      (TNum d : rest) -> (Num d, rest)
      (TRef c r : rest) -> (Ref (cellKey c r), rest)
      (TName name : rest) ->
        let (a, rest1) = argument (expect "(" rest)
            go acc r = if peek r == op "," then let (x, r') = argument (drop 1 r) in go (x : acc) r' else (reverse acc, r)
            (args, rest2) = go [a] rest1
         in (Fn name args, expect ")" rest2)
      (TOp o : rest) | o == BC.pack "(" -> let (e, rest1) = compareE rest in (e, expect ")" rest1)
      _ -> error ("unexpected token in " ++ BC.unpack text)
    argument ts = case ts of
      (TRef c1 r1 : TOp colon : TRef c2 r2 : rest) | colon == BC.pack ":" -> (Range (min c1 c2) (min r1 r2) (max c1 c2) (max r1 r2), rest)
      _ -> compareE ts

-- | C's %.10g, spelled out in the spec.
formatG :: Double -> String
formatG x
  | x == 0 = "0"
  | otherwise =
      let v = abs (toRational x)
          e0 = floor (logBase 10 (abs x)) :: Int
          up e = if v >= 10 ^^ (e + 1) then up (e + 1) else e
          down e = if v < 10 ^^ e then down (e - 1) else e
          e1 = up (down e0)
          d1 = round (v * 10 ^^ (9 - e1)) :: Integer
          (digits, e) = if d1 == 10 ^ (10 :: Int) then (10 ^ (9 :: Int), e1 + 1) else (d1, e1)
          trim s = if '.' `elem` s then let t = reverse (dropWhile (== '0') (reverse s)) in if last t == '.' then init t else t else s
          pad k s = replicate (k - length s) '0' ++ s
          body
            | e >= -4 && e < 10 =
                let decimals = 9 - e
                    (w, f) = digits `divMod` (10 ^ decimals)
                 in trim (show w ++ (if decimals > 0 then '.' : pad decimals (show f) else ""))
            | otherwise =
                let (w, f) = digits `divMod` (10 ^ (9 :: Int))
                 in trim (show w ++ '.' : pad 9 (show f)) ++ "e" ++ (if e < 0 then "-" else "+") ++ pad 2 (show (abs e))
       in (if x < 0 then "-" else "") ++ body

showVal :: Val -> String
showVal (V d) = formatG d
showVal (E Cycle) = "#CYCLE"
showVal (E Div0) = "#DIV/0"
showVal (E NumErr) = "#NUM"

finite :: Double -> Val
finite r = if isNaN r || isInfinite r then E NumErr else V r

main :: IO ()
main = do
  [path] <- getArgs
  text <- BS.readFile path
  let cellLines = filter (not . BS.null) (BC.split '\n' text)
      n = length cellLines
      parsed =
        [ (ref, col, row, BS.drop 1 content)
        | l <- cellLines,
          let (ref, content) = BC.break (== '=') l
              (letters, digits) = BS.span isUpper ref
              col = colIndex letters
              row = read (BC.unpack digits) :: Int
        ]
      refs = listArray (0, n - 1) [r | (r, _, _, _) <- parsed] :: Array Int BS.ByteString
      cols = listArray (0, n - 1) [c | (_, c, _, _) <- parsed] :: Array Int Int
      rows = listArray (0, n - 1) [r | (_, _, r, _) <- parsed] :: Array Int Int
      index = IM.fromList [(cellKey c r, i) | (i, (_, c, r, _)) <- zip [0 ..] parsed]
      asts = listArray (0, n - 1) [if BS.take 1 c == BC.pack "=" then Just (parseFormula (BS.drop 1 c)) else Nothing | (_, _, _, c) <- parsed] :: Array Int (Maybe Expr)
      numbers = [(i, decimal c) | (i, (_, _, _, c)) <- zip [0 ..] parsed, BS.take 1 c /= BC.pack "="]
      formulas = length [() | Just _ <- elems asts]
      -- defined cells of a range, row-major: rows top to bottom, columns left to right
      rangeCells c1 r1 c2 r2 = mapMaybe (`IM.lookup` index) [cellKey c r | r <- [r1 .. r2], c <- [c1 .. c2]]
      collect e = case e of
        Num _ -> []
        Ref k -> maybe [] pure (IM.lookup k index)
        Range c1 r1 c2 r2 -> rangeCells c1 r1 c2 r2
        Neg a -> collect a
        Bin _ a b -> collect a ++ collect b
        Fn _ args -> concatMap collect args
      deps = fmap (maybe [] (IS.toList . IS.fromList . collect)) asts -- distinct dependencies

  values <- newArray (0, n - 1) (E Cycle) :: IO (IOArray Int Val)
  forM_ numbers $ \(i, d) -> writeArray values i (V d)

  let ev :: Expr -> IO Val
      ev e = case e of
        Num d -> return (V d)
        Ref k -> maybe (return (V 0)) (readArray values) (IM.lookup k index)
        Neg a -> do
          x <- ev a
          return $ case x of V d -> V (negate d); err -> err
        Range {} -> error "a range outside a function"
        Fn name args -> call (BC.unpack name) args
        Bin o a b -> do
          x <- ev a
          case x of
            E err -> return (E err)
            V p -> do
              y <- ev b
              return $ case y of
                E err -> E err
                V q -> case o of
                  Add -> finite (p + q)
                  Sub -> finite (p - q)
                  Mul -> finite (p * q)
                  Div -> if q == 0 then E Div0 else finite (p / q)
                  Pow -> finite (p ** q)
                  Lt -> truth (p < q)
                  Gt -> truth (p > q)
                  Le -> truth (p <= q)
                  Ge -> truth (p >= q)
                  Eq -> truth (p == q)
                  Ne -> truth (p /= q)
      truth b = V (if b then 1 else 0)
      -- the numbers of SUM/AVG/MIN/MAX arguments in order, or the first error
      argValues :: [Expr] -> IO (Either Err [Double])
      argValues = go []
        where
          go acc [] = return (Right (reverse acc))
          go acc (Range c1 r1 c2 r2 : rest) = cells acc (rangeCells c1 r1 c2 r2) rest
          go acc (a : rest) = do
            x <- ev a
            case x of E err -> return (Left err); V d -> go (d : acc) rest
          cells acc [] rest = go acc rest
          cells acc (j : js) rest = do
            x <- readArray values j
            case x of E err -> return (Left err); V d -> cells (d : acc) js rest
      call :: String -> [Expr] -> IO Val
      call "IF" [c, a, b] = do
        x <- ev c
        case x of
          E err -> return (E err)
          V d -> if d /= 0 then ev a else ev b -- only the chosen branch
      call "ABS" [a] = do
        x <- ev a
        return $ case x of V d -> V (abs d); err -> err
      call "ROUND" [a, b] = do
        x <- ev a
        case x of
          E err -> return (E err)
          V d -> do
            y <- ev b
            return $ case y of
              E err -> E err
              V nd
                | abs nd >= 16 -> E NumErr -- |truncate nd| > 15
                | otherwise ->
                    let k = truncate nd :: Int
                        m = 10 ^ abs k :: Double
                        t = if k >= 0 then abs d * m + 0.5 else abs d / m + 0.5
                        fl = fromIntegral (floor t :: Integer) :: Double
                        r = if k >= 0 then fl / m else fl * m
                     in if isInfinite t || isNaN t then E NumErr else V (if d < 0 then negate r else r)
      call name args = do
        vs <- argValues args
        return $ case vs of
          Left err -> E err
          Right ds -> case name of
            "SUM" -> finite (foldl' (+) 0 ds)
            "AVG" -> if null ds then E Div0 else finite (foldl' (+) 0 ds / fromIntegral (length ds))
            "MIN" -> V (if null ds then 0 else minimum ds)
            "MAX" -> V (if null ds then 0 else maximum ds)
            _ -> error ("unknown function " ++ name)

  -- Kahn's algorithm over the formula cells
  let isFormula i = case asts ! i of Just _ -> True; Nothing -> False
      edges = [(j, i) | i <- [0 .. n - 1], isFormula i, j <- deps ! i, isFormula j]
      users = accumArray (flip (:)) [] (0, n - 1) edges :: Array Int [Int]
      waiting0 = accumArray (+) 0 (0, n - 1) [(i, 1) | (_, i) <- edges] :: Array Int Int
  waiting <- thaw waiting0 :: IO (IOUArray Int Int)
  queue <- newArray (0, max 0 (n - 1)) 0 :: IO (IOUArray Int Int)
  tailRef <- newIORef (0 :: Int)
  let push i = do
        t <- readIORef tailRef
        writeArray queue t i
        writeIORef tailRef (t + 1)
  forM_ [0 .. n - 1] $ \i -> when (isFormula i && waiting0 ! i == 0) (push i)
  let run !h = do
        t <- readIORef tailRef
        when (h < t) $ do
          i <- readArray queue h
          let Just e = asts ! i
          ev e >>= writeArray values i
          forM_ (users ! i) $ \u -> do
            w <- readArray waiting u
            writeArray waiting u (w - 1)
            when (w == 1) (push u)
          run (h + 1)
  run 0
  evaluated <- readIORef tailRef

  final <- freeze values :: IO (Array Int Val)
  let isErr v = case v of E _ -> True; V _ -> False
      errors = length (filter isErr (elems final))
      cycles = formulas - evaluated -- formula cells never reached keep their initial #CYCLE
      byCol = IM.fromListWith (++) [(cols ! i, [i]) | i <- [0 .. n - 1]]
      colLine (c, cells) =
        let ordered = sortOn (rows !) cells
            s = foldl' (\acc i -> case final ! i of V d -> acc + d; _ -> acc) 0 ordered
            errs = length (filter (isErr . (final !)) ordered)
            letters = BC.takeWhile (\ch -> ch >= 'A' && ch <= 'Z') (refs ! head cells)
         in B.string7 "col " <> B.byteString letters <> B.char7 ' ' <> B.string7 (formatG s) <> B.char7 ' ' <> B.intDec errs <> B.char7 '\n'
  hSetBinaryMode stdout True
  B.hPutBuilder stdout $
    B.string7 "cells=" <> B.intDec n <> B.char7 '\n'
      <> B.string7 "formulas=" <> B.intDec formulas <> B.char7 '\n'
      <> B.string7 "errors=" <> B.intDec errors <> B.char7 '\n'
      <> B.string7 "cycles=" <> B.intDec cycles <> B.char7 '\n'
      <> mconcat [B.string7 "cell " <> B.byteString (refs ! i) <> B.char7 ' ' <> B.string7 (showVal (final ! i)) <> B.char7 '\n' | i <- [0, 97 .. n - 1]]
      <> mconcat (map colLine (IM.toAscList byCol))
