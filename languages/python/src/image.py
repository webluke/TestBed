"""Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).

Approach: everything is flat lists of ints indexed y*w+x. The blur is separable: a horizontal
3-tap sum per row, then a vertical 3-tap sum of those, then integer division by 9. This gives
exactly the same result as summing the 9 neighbours directly, with a third of the work.
"""
import sys


def read_ppm(path: str) -> tuple[int, int, bytes]:
    with open(path, "rb") as f:
        data = f.read()
    # Header: "P6" <ws> width <ws> height <ws> maxval <single ws> pixels
    fields, pos = [], 0
    while len(fields) < 4:
        while data[pos] in b" \t\r\n":
            pos += 1
        start = pos
        while data[pos] not in b" \t\r\n":
            pos += 1
        fields.append(data[start:pos])
    pos += 1                                     # the single whitespace byte after maxval
    if fields[0] != b"P6":
        raise ValueError("not a binary PPM")
    w, h = int(fields[1]), int(fields[2])
    return w, h, data[pos : pos + w * h * 3]


def main() -> None:
    w, h, rgb = read_ppm(sys.argv[1])

    # grayscale: g = (299R + 587G + 114B) // 1000
    r, g, b = rgb[0::3], rgb[1::3], rgb[2::3]
    gray = [(299 * rr + 587 * gg + 114 * bb) // 1000 for rr, gg, bb in zip(r, g, b)]

    # horizontal pass with clamped edges
    hsum = [0] * (w * h)
    for y in range(h):
        row = y * w
        line = gray[row : row + w]
        padded = [line[0]] + line + [line[-1]]
        hsum[row : row + w] = [padded[x] + padded[x + 1] + padded[x + 2] for x in range(w)]

    # vertical pass with clamped edges, then /9
    out = bytearray(w * h)
    for y in range(h):
        up = hsum[max(y - 1, 0) * w : max(y - 1, 0) * w + w]
        mid = hsum[y * w : y * w + w]
        down = hsum[min(y + 1, h - 1) * w : min(y + 1, h - 1) * w + w]
        out[y * w : y * w + w] = bytes((a + m + d) // 9 for a, m, d in zip(up, mid, down))

    with open(sys.argv[2], "wb") as f:
        f.write(f"P5\n{w} {h}\n255\n".encode("ascii"))
        f.write(out)

    total = sum(out)
    weighted = sum(v * (i % 251 + 1) for i, v in enumerate(out))
    print(f"width={w}")
    print(f"height={h}")
    print(f"sum={total}")
    print(f"weighted={weighted}")


if __name__ == "__main__":
    main()
