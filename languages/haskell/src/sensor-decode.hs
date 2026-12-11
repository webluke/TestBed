{-# LANGUAGE BangPatterns #-}
-- Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
--
-- Approach: the file is read with hGetSome in 65,536-byte chunks; the unscanned tail of the
-- previous chunk (less than one packet) is prepended to the next one, so memory stays bounded
-- and packets may straddle chunk boundaries. The scan follows the spec's rule exactly: a byte
-- other than 0xA5 is skipped (elemIndex jumps to the next sync byte); a 0xA5 byte starts a
-- candidate that is truncated, has a bad header, a bad CRC, or is valid and taken whole. A
-- rejected candidate costs one byte. Skipped bytes are counted and grouped into gaps.
--
-- The CRC-16/CCITT-FALSE is hand-written and table-driven (a UArray of 256 entries). Payload
-- fields are assembled from bytes (little-endian) and sign-extended by hand. Counters and the
-- per-field min/max/sum live in one unboxed mutable array (IOUArray Int Int), updated from a
-- strict loop over byte positions; the mean is rounded half away from zero in integers.
--
-- Haskell notes: uses `base`, `bytestring` and `array` (GHC boot packages). Bytes are read
-- with unsafeIndex only at positions the loop has already checked against the length.
module Main (main) where

import Control.Monad (forM_, when)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.IO (IOUArray, newListArray, getElems)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits (shiftL, shiftR, xor, (.&.), (.|.))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Unsafe as BU
import Data.IORef
import System.Environment (getArgs)
import System.IO

crcTable :: UArray Int Int
crcTable = listArray (0, 255) [entry n | n <- [0 .. 255]]
  where
    entry n = iterate step (n `shiftL` 8) !! 8 .&. 0xFFFF
    step c = if c .&. 0x8000 /= 0 then (c `shiftL` 1) `xor` 0x1021 else c `shiftL` 1

payloadLength :: Int -> Int
payloadLength t = case t of 1 -> 2; 2 -> 6; 3 -> 8; 4 -> 2; _ -> -1

-- Layout of the statistics array.
--   0..3   packet count per type 1..4
--   4..8   bad_header, bad_crc, truncated, gaps, skipped_bytes
--   9+3f   field f (0 temp, 1-3 accel x y z, 4-5 gps lat lon, 6 battery): min, max, sum
cBadHeader, cBadCrc, cTruncated, cGaps, cSkipped :: Int
cBadHeader = 4
cBadCrc = 5
cTruncated = 6
cGaps = 7
cSkipped = 8

fieldBase :: Int -> Int
fieldBase f = 9 + 3 * f

main :: IO ()
main = do
  [path] <- getArgs
  st <- newListArray (0, 9 + 3 * 7 - 1) (replicate 9 0 ++ concat (replicate 7 [maxBound, minBound, 0])) :: IO (IOUArray Int Int)
  inGap <- newIORef False
  totalBytes <- newIORef (0 :: Int)
  let bump i k = unsafeRead st i >>= unsafeWrite st i . (+ k)
      addField f v = do
        let b = fieldBase f
        lo <- unsafeRead st b
        when (v < lo) (unsafeWrite st b v)
        hi <- unsafeRead st (b + 1)
        when (v > hi) (unsafeWrite st (b + 1) v)
        bump (b + 2) v
      skip k = do
        g <- readIORef inGap
        when (not g) (bump cGaps 1 >> writeIORef inGap True)
        bump cSkipped k

      -- Scan BUF from POS; returns where scanning stopped (at the end, or less than one packet
      -- before the end when more data may follow).
      scan :: BS.ByteString -> Bool -> Int -> IO Int
      scan buf eof = go
        where
          len = BS.length buf
          at i = fromIntegral (BU.unsafeIndex buf i) :: Int
          u16 i = at i .|. (at (i + 1) `shiftL` 8)
          s16 i = let v = u16 i in if v >= 0x8000 then v - 0x10000 else v
          s32 i = let v = u16 i .|. (u16 (i + 2) `shiftL` 16) in if v >= 0x80000000 then v - 0x100000000 else v
          crc16 from to = loop from 0xFFFF
            where
              loop !i !c
                | i >= to = c
                | otherwise = loop (i + 1) (((c `shiftL` 8) .&. 0xFFFF) `xor` unsafeAt crcTable ((c `shiftR` 8) `xor` at i))
          go !pos
            | not eof && len - pos < 13 = return pos
            | pos >= len = return pos
            | at pos /= 0xA5 = do
                let next = maybe len (pos +) (BS.elemIndex 0xA5 (BU.unsafeDrop pos buf))
                skip (next - pos)
                go next
            | otherwise = do
                let avail = len - pos
                    ptype = if avail >= 3 then at (pos + 1) else 0
                    plen = payloadLength ptype
                    reject counter = bump counter 1 >> skip 1 >> go (pos + 1)
                if avail < 3
                  then reject cTruncated
                  else
                    if plen /= at (pos + 2)
                      then reject cBadHeader
                      else
                        if avail < 3 + plen + 2
                          then reject cTruncated
                          else
                            if crc16 (pos + 1) (pos + 3 + plen) /= (at (pos + 3 + plen) `shiftL` 8 .|. at (pos + 4 + plen))
                              then reject cBadCrc
                              else do
                                let p = pos + 3
                                bump (ptype - 1) 1
                                case ptype of
                                  1 -> addField 0 (s16 p)
                                  2 -> addField 1 (s16 p) >> addField 2 (s16 (p + 2)) >> addField 3 (s16 (p + 4))
                                  3 -> addField 4 (s32 p) >> addField 5 (s32 (p + 4))
                                  _ -> addField 6 (u16 p)
                                writeIORef inGap False
                                go (pos + 3 + plen + 2)

  withBinaryFile path ReadMode $ \h ->
    let loop carry = do
          chunk <- BS.hGetSome h 65536
          if BS.null chunk
            then () <$ scan carry True 0
            else do
              modifyIORef' totalBytes (+ BS.length chunk)
              let buf = carry <> chunk
              stop <- scan buf False 0
              loop (BS.copy (BS.drop stop buf))
     in loop BS.empty

  s <- getElems st
  bytes <- readIORef totalBytes
  let count t = s !! (t - 1)
      field f = let b = fieldBase f in (s !! b, s !! (b + 1), s !! (b + 2))
      mean total n = let q = (2 * abs total + n) `div` (2 * n) in if total < 0 then negate q else q
      fixed d v =
        let txt = show (abs v)
            padded = replicate (d + 1 - length txt) '0' ++ txt
            (w, f) = splitAt (length padded - d) padded
         in (if v < 0 then "-" else "") ++ w ++ "." ++ f
      triple conv n f = let (lo, hi, total) = field f in conv lo ++ "/" ++ conv hi ++ "/" ++ conv (mean total n)
      typeLine name t body = name ++ " count=" ++ show (count t) ++ (if count t > 0 then body (count t) else "")
  hSetBinaryMode stdout True
  forM_
    [ "bytes=" ++ show bytes,
      "packets=" ++ show (sum (map count [1 .. 4])),
      typeLine "temperature" 1 $ \n -> let (lo, hi, total) = field 0 in " min=" ++ fixed 2 lo ++ " max=" ++ fixed 2 hi ++ " mean=" ++ fixed 2 (mean total n),
      typeLine "accel" 2 $ \n -> concat [" " ++ axis ++ "=" ++ triple show n f | (axis, f) <- zip ["x", "y", "z"] [1, 2, 3]],
      typeLine "gps" 3 $ \n -> concat [" " ++ name ++ "=" ++ triple (fixed 7) n f | (name, f) <- zip ["lat", "lon"] [4, 5]],
      typeLine "battery" 4 $ \n -> let (lo, hi, total) = field 6 in " min=" ++ show lo ++ " max=" ++ show hi ++ " mean=" ++ show (mean total n),
      "bad_header=" ++ show (s !! cBadHeader),
      "bad_crc=" ++ show (s !! cBadCrc),
      "truncated=" ++ show (s !! cTruncated),
      "gaps=" ++ show (s !! cGaps),
      "skipped_bytes=" ++ show (s !! cSkipped)
    ]
    $ \l -> hPutStr stdout (l ++ "\n")
