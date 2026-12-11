# Task 6: `fileio` (binary file processing)

**Arguments:** `input-path output-path` (input: `data/blob-small.bin` = 64 KiB,
`data/blob-default.bin` = 32 MiB of pseudo-random bytes).

1. Open the input for binary reading and the output for binary writing (create or truncate).
2. Loop: read up to **65536 bytes**, update the CRC with those bytes, write them to the output.
3. Close both files. (The harness checks that the output is byte-identical to the input, then
   deletes it.)

**CRC-32** (IEEE 802.3, as used by zip/PNG) must be implemented by hand. Do not call a built-in
or library CRC:

```
table[n] for n in 0..255:
    c = n
    repeat 8 times: c = (c & 1) ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
    table[n] = c
crc = 0xFFFFFFFF
for each byte b: crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8)
crc = crc ^ 0xFFFFFFFF
```

**Output** (exactly two lines; crc as 8 lower-case hex digits):

```
bytes=<number of bytes copied>
crc32=<crc, e.g. 0a1b2c3d>
```

(Check value: the CRC-32 of the ASCII string `123456789` is `cbf43926`.)
