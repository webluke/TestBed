# Task 12: `gunzip` (decompression)

**Arguments:** `input-path`. The input is `data/archive-small.gz` (146 KB) or `data/archive-default.gz` (18 MB,
which expands to 34 MB).

Compressed data is everywhere on the desktop: zip, docx/xlsx, PNG, browser caches, installers.
The file is a single-member gzip stream ([RFC 1952](https://www.rfc-editor.org/rfc/rfc1952)) with the `FNAME` header flag
set. The deflate data ([RFC 1951](https://www.rfc-editor.org/rfc/rfc1951)) contains Huffman-coded blocks (the text part)
and stored blocks (the random part at the end).

Use the standard library's gzip/deflate support if it has one. If it doesn't, either:
- implement the decompression (inflate) yourself (about 150–300 lines; the code counts toward code size), or
- mark the task `unsupported` in `lang.json` with the reason. Do this only where writing it by hand is clearly unreasonable for the language.

Don't shell out to `gzip`.

## What to do

1. Parse the gzip header. Remember the original file name from the `FNAME` field. Handle the other optional fields (`FEXTRA`, `FCOMMENT`, `FHCRC`) if their flags are set; this file doesn't set them.
2. Decompress. Stream it, or decompress into memory.
3. Verify the trailer: CRC-32 and size (mod 2^32) must match the decompressed data. If the standard library checks the trailer itself (most do), that is enough. Otherwise compute the CRC-32 as described in the [`fileio`](../fileio/README.md) task. If they don't match, exit with an error.
4. Count the bytes and the number of `\n` (0x0A) bytes in the decompressed data.

## Output

```
name=<original file name from the header>
bytes=<decompressed size>
lines=<number of 0x0A bytes>
crc32=<CRC-32 from the trailer, 8 lower-case hex digits>
```
