# Task 17: `photo-edit` (image editing with a GUI)

> **Screenshots:** honour `BENCH_HOLD_MS` as described in [`ui-window`](../ui-window/README.md#screenshot-hold-all-gui-tasks).

> **Contract version 1 (2026-12-10).** Changes to the output are listed here.
> - v1: first version.

**Arguments:** `input.ppm output.ppm x y w h`. The input is `data/photo-small.ppm` (160×120) or
`data/photo-default.ppm` (1920×1080), created by `bench gen`; `x y w h` is the crop rectangle
(small: `16 12 128 96`, default: `160 90 1600 900`).

What a simple photo editor does when you apply a few adjustments and crop: pixel maths over a
full-size image, then showing the result in a window. All maths is exact integer arithmetic, so
every language produces the same bytes.

## Toolkit

The same rules as [`ui-window`](../ui-window/README.md) (standard-distribution toolkit, else the
SDK's platform toolkit, else the raw OS windowing API; no third-party GUI or image libraries).
Display the image with the toolkit's own image/bitmap facility: tkinter `PhotoImage`, WinForms
`Bitmap` in a `PictureBox`, Swing `BufferedImage`, AppKit `NSBitmapImageRep`/`NSImageView`, Win32
a DIB section or `StretchDIBits`, Xlib `XPutImage`, ...

## What to do

1. **Parse** the binary PPM (`P6`) as in [`image`](../image/README.md): magic `P6`, width, height
   and maxval (always 255) as ASCII decimals separated by whitespace, **one** whitespace byte, then
   `width*height*3` bytes of RGB. No comments.
2. **Brightness +20**, every channel value: `v = min(255, v + 20)`.
3. **Contrast ×1.2 around 128**, every channel value, on the result of step 2:
   `t = 6*v - 128`; `v = 0` if `t <= 0`, else `v = min(255, t / 5)` with integer (floor) division.
   (This is `(v - 128) * 1.2 + 128`, rounded down, without negative division.)
4. **Gaussian blur 5×5**, each channel separately, on the result of step 3. Kernel = outer product
   of `[1 4 6 4 1]` with itself (sum 256):
   `out(x,y) = (Σ_{dy=-2..2} Σ_{dx=-2..2} k[dx]·k[dy]·in(clamp(x+dx), clamp(y+dy)) + 128) / 256`
   with integer (floor) division, where coordinates outside the image are **clamped** to the
   nearest edge pixel. Separable passes are fine if the intermediate sums stay exact (horizontal
   sums up to 4080, then the vertical sum up to 65280; round only at the end).
5. **Crop** to the rectangle: columns `x .. x+w-1`, rows `y .. y+h-1` of the blurred image. The
   rectangle always lies inside the image.

Apply each step to the **whole image**, as an editor does (it doesn't know the crop in advance);
don't limit the work to the crop rectangle. Any loop order or data layout is fine.

6. **Show** the cropped result in a window titled `Photo`, at 1:1 (the window's inner size about
   `w × h`), and wait until it has been painted, as in `ui-window`.
7. **Read back** the pixel at `(w/2, h/2)` (integer division, in the cropped image) **from the
   toolkit's image object the window shows** (`PhotoImage.get`, `Bitmap.GetPixel`,
   `BufferedImage.getRGB`, the DIB section's bits, `XGetImage`, ...). Where the toolkit has no
   readable image object, read it from your own buffer and say so in the header comment. Don't read
   the screen (display scaling and colour management would change it).
8. **Write** the cropped image to `output.ppm`: the header `P6\n<w> <h>\n255\n` and `w*h*3` bytes.
9. Compute the per-channel sums of the cropped image, print, close the window, exit with status 0.

## Output

```
window=<window title, read back from the window>
width=<w>
height=<h>
sum_r=<sum of all red values of the cropped image>
sum_g=<sum of all green values>
sum_b=<sum of all blue values>
center=<w/2>,<h/2>:<r>,<g>,<b>
```

The harness also checks the SHA-256 of `output.ppm`.
