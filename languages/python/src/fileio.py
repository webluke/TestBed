"""Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.

The CRC is deliberately computed in Python (not zlib.crc32) so this measures the language's
byte-loop speed, as the task spec requires.
"""
import sys

CHUNK = 65536


def make_table() -> list[int]:
    table = []
    for n in range(256):
        c = n
        for _ in range(8):
            c = (0xEDB88320 ^ (c >> 1)) if c & 1 else (c >> 1)
        table.append(c)
    return table


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    table = make_table()
    crc = 0xFFFFFFFF
    total = 0
    with open(src, "rb") as fin, open(dst, "wb") as fout:
        while chunk := fin.read(CHUNK):
            for b in chunk:
                crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8)
            fout.write(chunk)
            total += len(chunk)
    crc ^= 0xFFFFFFFF
    print(f"bytes={total}")
    print(f"crc32={crc:08x}")


if __name__ == "__main__":
    main()
