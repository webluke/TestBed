"""Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5), with Pillow.

Third-party variant image-pillow: Pillow decodes the PPM (Image.open) and encodes the PGM
(Image.save with format PPM writes exactly "P5\\n<w> <h>\\n255\\n"). The pixel maths stays
hand-written on the bytes Pillow hands out (Image.tobytes), as in the stdlib row, because
Pillow's own steps round differently from the spec: convert("L") rounds the weighted sum
((19595R + 38470G + 7471B + 0x8000) >> 16) instead of flooring (299R + 587G + 114B) / 1000, and
BoxBlur rounds after each separable pass. Grayscale is floor division, the blur a separable
3-tap sum with clamped edges divided by 9 once at the end.
"""
import sys

from PIL import Image


def main() -> None:
    with Image.open(sys.argv[1]) as img:
        img.load()
    if img.mode != "RGB":
        raise ValueError(f"expected an RGB PPM, got mode {img.mode}")
    w, h = img.size
    rgb = img.tobytes()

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

    Image.frombytes("L", (w, h), bytes(out)).save(sys.argv[2], format="PPM")

    total = sum(out)
    weighted = sum(v * (i % 251 + 1) for i, v in enumerate(out))
    print(f"width={w}")
    print(f"height={h}")
    print(f"sum={total}")
    print(f"weighted={weighted}")


if __name__ == "__main__":
    main()
