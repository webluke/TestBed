"""Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a
tkinter window; one pixel read back from the displayed image; the result saved as PPM.

Third-party variant image-pillow: Pillow does the byte-exact steps. Image.open decodes the PPM;
Image.point applies brightness and contrast as one 256-entry table per band (the stdlib row's
table); Image.crop cuts the rectangle; Image.save with format PPM writes exactly
"P6\\n<w> <h>\\n255\\n"; ImageTk.PhotoImage puts the result into the tkinter window and
ImageTk.getimage reads the centre pixel back from that PhotoImage. The Gaussian blur stays the
stdlib row's hand-written separable pass with exact sums, on Pillow's bytes: Pillow's
ImageFilter.Kernel has the right sums (the weights are multiples of 1/256) but leaves a 2-pixel
border unfiltered instead of clamping, so its output differs at the edges. The window is tkinter,
as in the stdlib row (the gui group is separate).
"""
import os
import sys
import tkinter as tk

from PIL import Image, ImageTk


def build_lut() -> bytes:
    """Brightness +20 (clamped), then contrast x1.2 around 128, as one table."""
    lut = bytearray(256)
    for v in range(256):
        b = min(255, v + 20)
        t = 6 * b - 128
        lut[v] = 0 if t <= 0 else min(255, t // 5)
    return bytes(lut)


def blur(w: int, h: int, px: bytes) -> list[list[int]]:
    """5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping; returns rows."""
    stride = w * 3
    hsum = []
    for y in range(h):
        row = list(px[y * stride:(y + 1) * stride])
        r = row[:3] * 2 + row + row[-3:] * 2    # two copies of the edge pixel on each side
        hsum.append([a + 4 * (b + d) + 6 * c + e
                     for a, b, c, d, e in zip(r, r[3:], r[6:], r[9:], r[12:])])
    out = []
    last = h - 1
    for y in range(h):
        r0 = hsum[max(0, y - 2)]
        r1 = hsum[max(0, y - 1)]
        r2 = hsum[y]
        r3 = hsum[min(last, y + 1)]
        r4 = hsum[min(last, y + 2)]
        out.append([(a + 4 * (b + d) + 6 * c + e + 128) >> 8
                    for a, b, c, d, e in zip(r0, r1, r2, r3, r4)])
    return out


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    cx, cy, cw, ch = (int(a) for a in sys.argv[3:7])
    with Image.open(src) as img:
        img.load()
    if img.mode != "RGB":
        raise ValueError(f"expected an RGB PPM, got mode {img.mode}")
    w, h = img.size

    img = img.point(list(build_lut()) * 3)                    # steps 2 and 3 on the whole image
    rows = blur(w, h, img.tobytes())                           # step 4 on the whole image
    blurred = Image.frombytes("RGB", (w, h), b"".join(bytes(r) for r in rows))
    cropped = blurred.crop((cx, cy, cx + cw, cy + ch))         # step 5
    pixels = cropped.tobytes()

    root = tk.Tk()
    root.title("Photo")
    root.geometry(f"{cw}x{ch}")
    photo = ImageTk.PhotoImage(cropped)
    label = tk.Label(root, image=photo, borderwidth=0, highlightthickness=0)
    label.pack()

    def painted() -> None:
        px_x, px_y = cw // 2, ch // 2
        r, g, b = ImageTk.getimage(photo).getpixel((px_x, px_y))[:3]   # from the PhotoImage shown
        cropped.save(dst, format="PPM")
        sums = [sum(pixels[k::3]) for k in range(3)]
        sys.stdout.write(
            f"window={root.title()}\nwidth={cw}\nheight={ch}\n"
            f"sum_r={sums[0]}\nsum_g={sums[1]}\nsum_b={sums[2]}\n"
            f"center={px_x},{px_y}:{r},{g},{b}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Tk's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        if hold:
            root.after(int(hold), root.destroy)
        else:
            root.destroy()

    root.update()                                              # map the window and handle the first paint
    root.after_idle(painted)
    root.mainloop()


if __name__ == "__main__":
    main()
