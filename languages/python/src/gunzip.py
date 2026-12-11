"""Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.

The header is parsed by hand (the gzip module does not expose FNAME), then the deflate stream is
decompressed with zlib in chunks. zlib checks nothing in raw mode, so the trailer CRC-32 and size
are verified here. tasks/gunzip/README.md says a CRC the library does not check is computed the way
fileio does it: the same hand-written table loop, not zlib.crc32.
"""
import struct
import sys
import zlib

FTEXT, FHCRC, FEXTRA, FNAME, FCOMMENT = 1, 2, 4, 8, 16


def make_table() -> list[int]:
    table = []
    for n in range(256):
        c = n
        for _ in range(8):
            c = (0xEDB88320 ^ (c >> 1)) if c & 1 else (c >> 1)
        table.append(c)
    return table


def read_cstring(data: bytes, pos: int) -> tuple[bytes, int]:
    end = data.index(b"\0", pos)
    return data[pos:end], end + 1


def main() -> None:
    with open(sys.argv[1], "rb") as f:
        data = f.read()
    if data[:3] != b"\x1f\x8b\x08":
        sys.exit("not a gzip/deflate file")
    flags = data[3]
    pos = 10
    if flags & FEXTRA:
        (xlen,) = struct.unpack_from("<H", data, pos)
        pos += 2 + xlen
    name = b""
    if flags & FNAME:
        name, pos = read_cstring(data, pos)
    if flags & FCOMMENT:
        _, pos = read_cstring(data, pos)
    if flags & FHCRC:
        pos += 2

    inflater = zlib.decompressobj(-zlib.MAX_WBITS)      # raw deflate
    table = make_table()
    size = lines = 0
    crc = 0xFFFFFFFF
    view = memoryview(data)
    for start in range(pos, len(data), 1 << 20):
        chunk = inflater.decompress(view[start:start + (1 << 20)])
        size += len(chunk)
        lines += chunk.count(b"\n")
        for b in chunk:
            crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8)
        if inflater.eof:
            break
    crc ^= 0xFFFFFFFF
    rest = inflater.unused_data
    want_crc, want_size = struct.unpack("<II", rest[:8])
    if want_crc != crc or want_size != size % (1 << 32):
        sys.exit("gzip trailer mismatch")

    print(f"name={name.decode('latin-1')}")
    print(f"bytes={size}")
    print(f"lines={lines}")
    print(f"crc32={want_crc:08x}")


if __name__ == "__main__":
    main()
