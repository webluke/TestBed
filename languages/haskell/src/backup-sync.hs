{-# LANGUAGE BangPatterns #-}
-- Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
--
-- Approach: System.Directory (listDirectory + doesDirectoryExist, as in fswalk) walks both trees
-- recursively; every regular file is recorded under its relative path with "/" separators in a
-- Data.Map. Each file is read with hGetSome in 64 KiB chunks and hashed with a HAND-WRITTEN
-- SHA-256 (FIPS 180-4): the eight working variables are strict Word32 arguments of a loop over
-- the 64 rounds, the message schedule of each 64-byte block is an unboxed UArray built with
-- runSTUArray. The union of both path sets is walked in Map order; String compares code points,
-- which is the spec's UTF-8 byte order. COPY files are copied with System.Directory.copyFile
-- into output-dir/<path> after createDirectoryIfMissing.
--
-- Haskell notes: `base` has no SHA-256 (cryptohash-sha256 and friends are third-party), so it
-- is written here and counts toward code size. Uses `base`, `bytestring`, `containers`, `array`,
-- `directory` and `filepath` (GHC boot packages). `directory` uses the wide Win32 APIs, so
-- non-ASCII names work on Windows; stdout is written as UTF-8 bytes.
module Main (main) where

import Control.Monad (forM, forM_)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.ST (newArray, runSTUArray)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits (complement, rotateR, shiftL, shiftR, xor, (.&.), (.|.))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Unsafe as BU
import Data.List (foldl')
import qualified Data.Map.Strict as M
import Data.Word (Word32, Word64)
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.Environment (getArgs)
import System.FilePath (joinPath, takeDirectory, (</>))
import System.IO

-- ---- SHA-256 ----

data H = H !Word32 !Word32 !Word32 !Word32 !Word32 !Word32 !Word32 !Word32

k256 :: UArray Int Word32
k256 =
  listArray
    (0, 63)
    [ 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

h0 :: H
h0 = H 0x6a09e667 0xbb67ae85 0x3c6ef372 0xa54ff53a 0x510e527f 0x9b05688c 0x1f83d9ab 0x5be0cd19

-- | Compress the 64-byte block of B starting at offset OFF.
compress :: H -> BS.ByteString -> Int -> H
compress (H a0 b0 c0 d0 e0 f0 g0 h0') blk off = rounds 0 a0 b0 c0 d0 e0 f0 g0 h0'
  where
    byte i = fromIntegral (BU.unsafeIndex blk (off + i)) :: Word32
    w :: UArray Int Word32
    w = runSTUArray $ do
      arr <- newArray (0, 63) 0
      forM_ [0 .. 15] $ \i ->
        unsafeWrite arr i (byte (4 * i) `shiftL` 24 .|. byte (4 * i + 1) `shiftL` 16 .|. byte (4 * i + 2) `shiftL` 8 .|. byte (4 * i + 3))
      forM_ [16 .. 63] $ \i -> do
        w15 <- unsafeRead arr (i - 15)
        w2 <- unsafeRead arr (i - 2)
        w16 <- unsafeRead arr (i - 16)
        w7 <- unsafeRead arr (i - 7)
        let s0 = rotateR w15 7 `xor` rotateR w15 18 `xor` shiftR w15 3
            s1 = rotateR w2 17 `xor` rotateR w2 19 `xor` shiftR w2 10
        unsafeWrite arr i (w16 + s0 + w7 + s1)
      return arr
    rounds :: Int -> Word32 -> Word32 -> Word32 -> Word32 -> Word32 -> Word32 -> Word32 -> Word32 -> H
    rounds !i !a !b !c !d !e !f !g !h
      | i == 64 = H (a0 + a) (b0 + b) (c0 + c) (d0 + d) (e0 + e) (f0 + f) (g0 + g) (h0' + h)
      | otherwise =
          let s1 = rotateR e 6 `xor` rotateR e 11 `xor` rotateR e 25
              ch = (e .&. f) `xor` (complement e .&. g)
              t1 = h + s1 + ch + unsafeAt k256 i + unsafeAt w i
              s0 = rotateR a 2 `xor` rotateR a 13 `xor` rotateR a 22
              maj = (a .&. b) `xor` (a .&. c) `xor` (b .&. c)
           in rounds (i + 1) (t1 + s0 + maj) a b c (d + t1) e f g

-- | SHA-256 of a file (64 lower-case hex digits) and its size.
sha256File :: FilePath -> IO (String, Int)
sha256File path = withBinaryFile path ReadMode $ \hdl ->
  let loop !st !pending !total = do
        chunk <- BS.hGetSome hdl 65536
        if BS.null chunk
          then return (finish st pending total, total)
          else do
            let buf = pending <> chunk
                whole = 64 * (BS.length buf `div` 64)
                st' = foldl' (compress' buf) st [0, 64 .. whole - 64]
            loop st' (BS.copy (BS.drop whole buf)) (total + BS.length chunk)
   in loop h0 BS.empty 0
  where
    compress' buf st off = compress st buf off
    finish st pending total =
      let bits = fromIntegral total * 8 :: Word64
          padLen = (55 - BS.length pending) `mod` 64
          tailBytes = BS.concat [pending, BS.singleton 0x80, BS.replicate padLen 0, BS.pack [fromIntegral (bits `shiftR` (8 * s)) | s <- [7, 6 .. 0]]]
          H a b c d e f g h = foldl' (compress' tailBytes) st [0, 64 .. BS.length tailBytes - 64]
       in concatMap hex8 [a, b, c, d, e, f, g, h]
    hex8 x = [hexDigit ((x `shiftR` s) .&. 15) | s <- [28, 24 .. 0]]
    hexDigit n = "0123456789abcdef" !! fromIntegral n

-- ---- the trees ----

-- | Relative path ("/"-separated) -> (sha256, size, native path) for every file under ROOT.
scan :: FilePath -> IO (M.Map String (String, Int, FilePath))
scan root = M.fromList <$> walk root ""
  where
    walk dir rel = do
      names <- listDirectory dir
      concat
        <$> forM
          names
          ( \name -> do
              let full = dir </> name
                  childRel = if null rel then name else rel ++ "/" ++ name
              isDir <- doesDirectoryExist full
              if isDir
                then walk full childRel
                else do
                  (hash, size) <- sha256File full
                  return [(childRel, (hash, size, full))]
          )

splitSlash :: String -> [String]
splitSlash s = case break (== '/') s of
  (a, []) -> [a]
  (a, _ : rest) -> a : splitSlash rest

main :: IO ()
main = do
  [srcRoot, dstRoot, outRoot] <- getArgs
  src <- scan srcRoot
  dst <- scan dstRoot
  createDirectoryIfMissing True outRoot -- exists even if nothing is copied
  let paths = M.keys (M.union (() <$ src) (() <$ dst)) -- Map order = code point order = UTF-8 byte order
      decide rel = case (M.lookup rel src, M.lookup rel dst) of
        (Nothing, Just (h, _, _)) -> ("DELETE", h, Nothing)
        (Just (hs, _, _), Just (hd, _, _)) | hs == hd -> ("SAME", hs, Nothing)
        (Just (hs, size, full), _) -> ("COPY", hs, Just (size, full))
        (Nothing, Nothing) -> error "unreachable"
      plan = [(rel, decide rel) | rel <- paths]
  copied <- forM plan $ \(rel, (_, _, action)) -> case action of
    Just (size, full) -> do
      let target = outRoot </> joinPath (splitSlash rel)
      createDirectoryIfMissing True (takeDirectory target)
      copyFile full target
      return size
    Nothing -> return 0
  let count kind = length [() | (_, (k, _, _)) <- plan, k == kind]
      line s = B.stringUtf8 s <> B.char7 '\n'
  hSetBinaryMode stdout True
  B.hPutBuilder stdout $
    line ("src_files=" ++ show (M.size src))
      <> line ("dst_files=" ++ show (M.size dst))
      <> line ("copy=" ++ show (count "COPY"))
      <> line ("delete=" ++ show (count "DELETE"))
      <> line ("same=" ++ show (count "SAME"))
      <> line ("copied_bytes=" ++ show (sum copied))
      <> mconcat [line (kind ++ "\t" ++ rel ++ "\t" ++ hash) | (rel, (kind, hash, _)) <- plan]
