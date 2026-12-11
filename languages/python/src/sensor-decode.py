"""Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.

The file is read in 64 KiB chunks into a small rolling buffer (bounded memory). The decoder
follows the spec's scan rule exactly: at each position, a 0xA5 byte starts a candidate packet that
is either valid (taken whole) or rejected (bad header, truncated or bad CRC: skip one byte).
bytes.find jumps over runs without a sync byte. The CRC-16/CCITT-FALSE is hand-written and
table-driven; statistics use integer arithmetic only.
"""
import struct
import sys

CHUNK = 64 * 1024
SYNC = 0xA5
PAYLOAD_LEN = {1: 2, 2: 6, 3: 8, 4: 2}
MAX_PACKET = 3 + 8 + 2


def make_table() -> list[int]:
    table = []
    for n in range(256):
        c = n << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) if c & 0x8000 else (c << 1)
        table.append(c & 0xFFFF)
    return table


TABLE = make_table()


def crc16(data, start: int, end: int) -> int:
    crc = 0xFFFF
    table = TABLE
    for i in range(start, end):
        crc = ((crc << 8) & 0xFFFF) ^ table[(crc >> 8) ^ data[i]]
    return crc


class Stat:
    """count, min, max and sum of one integer field."""

    __slots__ = ("lo", "hi", "total")

    def __init__(self):
        self.lo, self.hi, self.total = None, None, 0

    def add(self, v: int) -> None:
        if self.lo is None or v < self.lo:
            self.lo = v
        if self.hi is None or v > self.hi:
            self.hi = v
        self.total += v

    def mean(self, count: int) -> int:
        """sum / count rounded half away from zero."""
        q = (2 * abs(self.total) + count) // (2 * count)
        return -q if self.total < 0 else q


def fixed(v: int, decimals: int) -> str:
    """An integer in units of 10**-decimals as a decimal string, e.g. -5 -> "-0.05"."""
    s = str(abs(v)).rjust(decimals + 1, "0")
    return ("-" if v < 0 else "") + s[:-decimals] + "." + s[-decimals:]


def main() -> None:
    counts = {1: 0, 2: 0, 3: 0, 4: 0}
    temp, battery = Stat(), Stat()
    accel = [Stat(), Stat(), Stat()]
    gps = [Stat(), Stat()]
    total_bytes = bad_header = bad_crc = truncated = gaps = skipped = 0
    in_gap = False

    buf = bytearray()
    pos = 0                      # index into buf
    eof = False
    with open(sys.argv[1], "rb") as f:
        while True:
            # Keep at least one whole packet of look-ahead unless the file has ended.
            if not eof and len(buf) - pos < MAX_PACKET:
                del buf[:pos]
                pos = 0
                chunk = f.read(CHUNK)
                if chunk:
                    total_bytes += len(chunk)
                    buf += chunk
                    continue
                eof = True
            if pos >= len(buf):
                break
            if buf[pos] != SYNC:
                nxt = buf.find(SYNC, pos)
                if nxt < 0:
                    nxt = len(buf)
                if not in_gap:
                    gaps += 1
                    in_gap = True
                skipped += nxt - pos
                pos = nxt
                continue
            # Candidate packet at pos.
            avail = len(buf) - pos
            ok = False
            if avail < 3:
                truncated += 1
            else:
                ptype, plen = buf[pos + 1], buf[pos + 2]
                if PAYLOAD_LEN.get(ptype) != plen:
                    bad_header += 1
                elif avail < 3 + plen + 2:
                    truncated += 1
                elif crc16(buf, pos + 1, pos + 3 + plen) != (buf[pos + 3 + plen] << 8 | buf[pos + 4 + plen]):
                    bad_crc += 1
                else:
                    ok = True
            if not ok:
                if not in_gap:
                    gaps += 1
                    in_gap = True
                skipped += 1
                pos += 1
                continue
            p = pos + 3
            counts[ptype] += 1
            if ptype == 1:
                temp.add(struct.unpack_from("<h", buf, p)[0])
            elif ptype == 2:
                x, y, z = struct.unpack_from("<hhh", buf, p)
                accel[0].add(x)
                accel[1].add(y)
                accel[2].add(z)
            elif ptype == 3:
                lat, lon = struct.unpack_from("<ii", buf, p)
                gps[0].add(lat)
                gps[1].add(lon)
            else:
                battery.add(struct.unpack_from("<H", buf, p)[0])
            pos += 3 + plen + 2
            in_gap = False

    def triple(s: Stat, n: int, conv) -> str:
        return f"{conv(s.lo)}/{conv(s.hi)}/{conv(s.mean(n))}"

    out = [f"bytes={total_bytes}", f"packets={sum(counts.values())}"]
    n = counts[1]
    out.append(f"temperature count={n}" + (f" min={fixed(temp.lo, 2)} max={fixed(temp.hi, 2)} mean={fixed(temp.mean(n), 2)}" if n else ""))
    n = counts[2]
    out.append(f"accel count={n}" + (" " + " ".join(f"{axis}={triple(s, n, str)}" for axis, s in zip("xyz", accel)) if n else ""))
    n = counts[3]
    out.append(f"gps count={n}" + (" " + " ".join(f"{name}={triple(s, n, lambda v: fixed(v, 7))}" for name, s in zip(("lat", "lon"), gps)) if n else ""))
    n = counts[4]
    out.append(f"battery count={n}" + (f" min={battery.lo} max={battery.hi} mean={battery.mean(n)}" if n else ""))
    out += [f"bad_header={bad_header}", f"bad_crc={bad_crc}", f"truncated={truncated}", f"gaps={gaps}", f"skipped_bytes={skipped}"]
    print("\n".join(out))


if __name__ == "__main__":
    main()
