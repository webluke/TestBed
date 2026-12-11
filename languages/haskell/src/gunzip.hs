{-# LANGUAGE BangPatterns #-}
-- Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
--
-- Approach: the gzip header (RFC 1952) is parsed from the file bytes, then a hand-written
-- inflater (RFC 1951) decodes stored, fixed-Huffman and dynamic-Huffman blocks into one
-- growable output array (its initial size is the ISIZE field of the trailer). Huffman codes
-- are decoded with a single lookup table per code, indexed by the next maxLen input bits
-- (LSB first), whose entries hold symbol and code length. Back-references copy byte by byte,
-- which handles overlapping matches. Afterwards one pass over the output counts the '\n'
-- bytes and computes the CRC-32 (table-driven, as in fileio), which is checked against the
-- trailer together with the size.
--
-- Haskell notes: `base` and the GHC boot packages have no deflate/gzip support (the `zlib`
-- package is a third-party Hackage binding), so inflate is written here. The decoder state
-- (input position, bit buffer, bit count, output length/capacity) lives in a small unboxed
-- mutable array, the output in an IOUArray Word8; unsafeRead/unsafeWrite skip bounds checks
-- where the index is checked by the surrounding code. Uses `base`, `bytestring` and `array`.
module Main (main) where

import Control.Monad (forM_, unless, when)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.IO (IOUArray, newArray)
import Data.Array.ST (newArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, accumArray, listArray, (!))
import Data.Bits (complement, shiftL, shiftR, testBit, xor, (.&.), (.|.))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BC
import qualified Data.ByteString.Unsafe as BU
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.List (mapAccumL, sortOn)
import Data.Word (Word32, Word8)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (hPutStrLn, stderr)
import Text.Printf (printf)

------------------------------------------------------------------------------------------
-- Huffman tables

-- | Lookup table indexed by maxLen bit-reversed input bits: entry = symbol * 16 + length.
data Huff = Huff !(UArray Int Int) !Int

-- | Build the canonical Huffman decoding table from per-symbol code lengths (0 = unused).
buildHuff :: [Int] -> Huff
buildHuff lens = Huff table maxLen
  where
    maxLen = max 1 (maximum lens)
    -- canonical codes (RFC 1951 3.2.2): ordered by (length, symbol), consecutive values,
    -- shifted left whenever the length grows
    codes = snd (mapAccumL next (0, 0) (sortOn (\(sym, l) -> (l, sym)) [(sym, l) | (sym, l) <- zip [0 ..] lens, l > 0]))
    next (code, curLen) (sym, l) = let c = code `shiftL` (l - curLen) in ((c + 1, l), (sym, l, c))
    reverseBits code l = foldl (\acc i -> acc `shiftL` 1 .|. ((code `shiftR` i) .&. 1)) 0 [0 .. l - 1]
    table = runSTUArray $ do
      t <- newArray (0, (1 `shiftL` maxLen) - 1) 0
      forM_ codes $ \(sym, l, code) ->
        let rev = reverseBits code l
         in forM_ [rev, rev + (1 `shiftL` l) .. (1 `shiftL` maxLen) - 1] $ \k ->
              writeArray t k (sym * 16 + l)
      return t

fixedLit, fixedDist :: Huff
fixedLit = buildHuff (replicate 144 8 ++ replicate 112 9 ++ replicate 24 7 ++ replicate 8 8)
fixedDist = buildHuff (replicate 30 5)

lenBase, lenExtra, distBase, distExtra :: UArray Int Int
lenBase = listArray (0, 28) [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
lenExtra = listArray (0, 28) [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
distBase = listArray (0, 29) [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
distExtra = listArray (0, 29) [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

------------------------------------------------------------------------------------------
-- Inflater state

data Inflater = Inflater
  { input :: !BS.ByteString
  , regs :: !(IOUArray Int Int) -- see the r* indices below
  , outRef :: !(IORef (IOUArray Int Word8))
  }

rPos, rBits, rCount, rLen, rCap :: Int
rPos = 0 -- next input byte
rBits = 1 -- bit buffer (LSB = next bit)
rCount = 2 -- number of valid bits in the buffer
rLen = 3 -- bytes written to the output
rCap = 4 -- output capacity

-- | Make sure the bit buffer holds at least n bits (zero bits past the end of the input).
need :: Inflater -> Int -> IO ()
need (Inflater inp r _) n = do
  count <- unsafeRead r rCount
  when (count < n) $ do
    pos <- unsafeRead r rPos
    bits <- unsafeRead r rBits
    let fill !p !b !c
          | c >= n = (p, b, c)
          | otherwise =
              let byte = if p < BS.length inp then fromIntegral (BU.unsafeIndex inp p) else 0
               in fill (p + 1) (b .|. (byte `shiftL` c)) (c + 8)
        (p', b', c') = fill pos bits count
    unsafeWrite r rPos p'
    unsafeWrite r rBits b'
    unsafeWrite r rCount c'

drop' :: Inflater -> Int -> IO ()
drop' (Inflater _ r _) n = do
  bits <- unsafeRead r rBits
  count <- unsafeRead r rCount
  unsafeWrite r rBits (bits `shiftR` n)
  unsafeWrite r rCount (count - n)

getBits :: Inflater -> Int -> IO Int
getBits _ 0 = return 0
getBits inf n = do
  need inf n
  bits <- unsafeRead (regs inf) rBits
  drop' inf n
  return (bits .&. ((1 `shiftL` n) - 1))

decodeSym :: Inflater -> Huff -> IO Int
decodeSym inf (Huff table maxLen) = do
  need inf maxLen
  bits <- unsafeRead (regs inf) rBits
  let entry = unsafeAt table (bits .&. ((1 `shiftL` maxLen) - 1))
      len = entry .&. 15
  when (len == 0) $ failWith "invalid Huffman code"
  drop' inf len
  return (entry `shiftR` 4)

-- | Ensure room for `extra` more output bytes; returns the (possibly new) output array.
reserve :: Inflater -> Int -> Int -> IO (IOUArray Int Word8)
reserve (Inflater _ r ref) len extra = do
  cap <- unsafeRead r rCap
  out <- readIORef ref
  if len + extra <= cap
    then return out
    else do
      let cap' = max (len + extra) (cap * 2)
      bigger <- newArray (0, cap' - 1) 0
      forM_ [0 .. len - 1] $ \i -> unsafeRead out i >>= unsafeWrite bigger i
      writeIORef ref bigger
      unsafeWrite r rCap cap'
      return bigger

------------------------------------------------------------------------------------------
-- Blocks

inflate :: Inflater -> IO ()
inflate inf = do
  final <- getBits inf 1
  btype <- getBits inf 2
  case btype of
    0 -> stored inf
    1 -> codes inf fixedLit fixedDist
    2 -> dynamicTables inf >>= uncurry (codes inf)
    _ -> failWith "invalid block type"
  when (final == 0) (inflate inf)

stored :: Inflater -> IO ()
stored inf@(Inflater inp r _) = do
  count <- unsafeRead r rCount
  drop' inf (count .&. 7) -- skip to a byte boundary
  count' <- unsafeRead r rCount
  pos <- subtract (count' `div` 8) <$> unsafeRead r rPos -- un-read the buffered bytes
  unsafeWrite r rBits 0
  unsafeWrite r rCount 0
  when (pos + 4 > BS.length inp) $ failWith "truncated stored block"
  let byte i = fromIntegral (BS.index inp i) :: Int
      len = byte pos .|. byte (pos + 1) `shiftL` 8
      nlen = byte (pos + 2) .|. byte (pos + 3) `shiftL` 8
  when (len /= complement nlen .&. 0xFFFF) $ failWith "stored block length mismatch"
  when (pos + 4 + len > BS.length inp) $ failWith "truncated stored block"
  n <- unsafeRead r rLen
  out <- reserve inf n len
  forM_ [0 .. len - 1] $ \i -> unsafeWrite out (n + i) (BU.unsafeIndex inp (pos + 4 + i))
  unsafeWrite r rLen (n + len)
  unsafeWrite r rPos (pos + 4 + len)

codeLengthOrder :: [Int]
codeLengthOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

dynamicTables :: Inflater -> IO (Huff, Huff)
dynamicTables inf = do
  hlit <- (+ 257) <$> getBits inf 5
  hdist <- (+ 1) <$> getBits inf 5
  hclen <- (+ 4) <$> getBits inf 4
  clens <- mapM (const (getBits inf 3)) [1 .. hclen]
  let clArr = accumArray (\_ v -> v) 0 (0, 18) (zip codeLengthOrder clens) :: UArray Int Int
      clHuff = buildHuff [clArr ! i | i <- [0 .. 18]]
      -- read hlit + hdist code lengths (reversed accumulator; prev = last length read)
      readLens acc k prev
        | k >= hlit + hdist = return (reverse acc)
        | otherwise = do
            sym <- decodeSym inf clHuff
            case sym of
              _ | sym < 16 -> readLens (sym : acc) (k + 1) sym
              16 -> do
                when (k == 0) $ failWith "repeat with no previous length"
                rep <- (+ 3) <$> getBits inf 2
                readLens (replicate rep prev ++ acc) (k + rep) prev
              17 -> do
                rep <- (+ 3) <$> getBits inf 3
                readLens (replicate rep 0 ++ acc) (k + rep) 0
              _ -> do
                rep <- (+ 11) <$> getBits inf 7
                readLens (replicate rep 0 ++ acc) (k + rep) 0
  lens <- readLens [] 0 0
  when (length lens /= hlit + hdist) $ failWith "code lengths overrun"
  let (litLens, distLens) = splitAt hlit lens
  when (litLens !! 256 == 0) $ failWith "no end-of-block code"
  return (buildHuff litLens, buildHuff distLens)

codes :: Inflater -> Huff -> Huff -> IO ()
codes inf@(Inflater _ r _) lit dist = loop
  where
    loop = do
      sym <- decodeSym inf lit
      n <- unsafeRead r rLen
      if sym < 256
        then do
          out <- reserve inf n 1
          unsafeWrite out n (fromIntegral sym)
          unsafeWrite r rLen (n + 1)
          loop
        else unless (sym == 256) $ do
          let li = sym - 257
          when (li > 28) $ failWith "invalid length symbol"
          len <- (unsafeAt lenBase li +) <$> getBits inf (unsafeAt lenExtra li)
          dsym <- decodeSym inf dist
          when (dsym > 29) $ failWith "invalid distance symbol"
          d <- (unsafeAt distBase dsym +) <$> getBits inf (unsafeAt distExtra dsym)
          when (d > n) $ failWith "distance too far back"
          out <- reserve inf n len
          let copy !i
                | i < n + len = unsafeRead out (i - d) >>= unsafeWrite out i >> copy (i + 1)
                | otherwise = return ()
          copy n
          unsafeWrite r rLen (n + len)
          loop

------------------------------------------------------------------------------------------
-- CRC-32 (as in fileio)

crcTable :: UArray Int Word32
crcTable = listArray (0, 255) [iterate step (fromIntegral n) !! 8 | n <- [0 .. 255 :: Int]]
  where
    step c = if testBit c 0 then 0xEDB88320 `xor` (c `shiftR` 1) else c `shiftR` 1

-- | (number of '\n' bytes, CRC-32) of out[0..len-1].
scanOutput :: IOUArray Int Word8 -> Int -> IO (Int, Word32)
scanOutput out len = go 0 0 0xFFFFFFFF
  where
    go !i !lines !crc
      | i >= len = return (lines, crc `xor` 0xFFFFFFFF)
      | otherwise = do
          b <- unsafeRead out i
          let crc' = unsafeAt crcTable (fromIntegral ((crc `xor` fromIntegral b) .&. 0xFF)) `xor` (crc `shiftR` 8)
          go (i + 1) (if b == 10 then lines + 1 else lines) crc'

failWith :: String -> IO a
failWith msg = hPutStrLn stderr ("gunzip: " ++ msg) >> exitFailure

le32 :: BS.ByteString -> Int -> Word32
le32 s i = foldr (\k acc -> acc `shiftL` 8 .|. fromIntegral (BS.index s (i + k))) 0 [0 .. 3]

main :: IO ()
main = do
  [path] <- getArgs
  gz <- BS.readFile path
  unless (BS.length gz >= 18 && BS.take 3 gz == BS.pack [0x1f, 0x8b, 8]) $ failWith "not a gzip/deflate file"
  let flags = BS.index gz 3
      skipZ i = maybe (BS.length gz) (\k -> i + k + 1) (BS.elemIndex 0 (BS.drop i gz))
      p1 = if testBit flags 2 then 12 + fromIntegral (BS.index gz 10) + 256 * fromIntegral (BS.index gz 11) else 10
      p2 = if testBit flags 3 then skipZ p1 else p1
      name = if testBit flags 3 then BS.takeWhile (/= 0) (BS.drop p1 gz) else BS.empty
      p3 = if testBit flags 4 then skipZ p2 else p2
      start = if testBit flags 1 then p3 + 2 else p3
      isize = fromIntegral (le32 gz (BS.length gz - 4)) :: Int
  regsArr <- newArray (0, 4) 0
  out0 <- newArray (0, max 1 isize - 1) 0
  ref <- newIORef out0
  unsafeWrite regsArr rPos start
  unsafeWrite regsArr rCap (max 1 isize)
  let inf = Inflater gz regsArr ref
  inflate inf
  -- the trailer starts at the first whole byte after the deflate data
  count <- unsafeRead regsArr rCount
  trailer <- subtract (count `div` 8) <$> unsafeRead regsArr rPos
  when (trailer + 8 > BS.length gz) $ failWith "truncated trailer"
  size <- unsafeRead regsArr rLen
  out <- readIORef ref
  (lines, crc) <- scanOutput out size
  let wantCrc = le32 gz trailer
      wantSize = le32 gz (trailer + 4)
  when (crc /= wantCrc || fromIntegral size /= wantSize) $ failWith "gzip trailer mismatch"
  BC.putStr (BC.concat [BC.pack "name=", name, BC.pack "\n"])
  printf "bytes=%d\nlines=%d\ncrc32=%08x\n" size lines wantCrc
