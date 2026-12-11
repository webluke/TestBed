{-# LANGUAGE BangPatterns #-}
-- Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
--
-- Approach: both files are opened in binary mode; BS.hGetSome reads up to 65536 bytes into a
-- strict ByteString, a strict BS.foldl' feeds every byte through the 256-entry CRC table, and
-- BS.hPut writes the chunk to the output. The CRC is computed by hand as the spec requires.
--
-- Haskell notes: the table is an unboxed UArray Int Word32 (from the `array` boot package);
-- Word32 arithmetic wraps like the C reference. Uses `base`, `bytestring` and `array`.
module Main (main) where

import Data.Array.Base (unsafeAt)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits (shiftR, testBit, xor, (.&.))
import qualified Data.ByteString as BS
import Data.Word (Word32, Word8)
import System.Environment (getArgs)
import System.IO (IOMode (..), withBinaryFile)
import Text.Printf (printf)

chunkSize :: Int
chunkSize = 65536

crcTable :: UArray Int Word32
crcTable = listArray (0, 255) [step8 (fromIntegral n) | n <- [0 .. 255 :: Int]]
  where
    step8 c = iterate step c !! 8
    step c = if testBit c 0 then 0xEDB88320 `xor` (c `shiftR` 1) else c `shiftR` 1

updateCrc :: Word32 -> BS.ByteString -> Word32
updateCrc = BS.foldl' step
  where
    step :: Word32 -> Word8 -> Word32
    step !crc b = unsafeAt crcTable (fromIntegral ((crc `xor` fromIntegral b) .&. 0xFF)) `xor` (crc `shiftR` 8)

main :: IO ()
main = do
  [src, dst] <- getArgs
  (total, crc) <-
    withBinaryFile src ReadMode $ \hin ->
      withBinaryFile dst WriteMode $ \hout ->
        let loop !count !crc = do
              chunk <- BS.hGetSome hin chunkSize
              if BS.null chunk
                then return (count, crc)
                else do
                  BS.hPut hout chunk
                  loop (count + BS.length chunk) (updateCrc crc chunk)
        in loop (0 :: Int) 0xFFFFFFFF
  printf "bytes=%d\n" total
  printf "crc32=%08x\n" (crc `xor` 0xFFFFFFFF)
