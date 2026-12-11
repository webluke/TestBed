# Task 7: `image` (image file processing)

**Arguments:** `input.ppm output.pgm` (input: `data/image-small.ppm` = 64x48,
`data/image-default.ppm` = 1600x1200, created by `bench gen`).

1. **Parse** a binary PPM (`P6`): the magic `P6`, then width, height and maxval (always 255) as
   ASCII decimals separated by whitespace, then **one** whitespace byte, then `width*height*3`
   bytes of RGB. (The generated files have no `#` comments.)
2. **Grayscale** each pixel with integer math: `g = (299*R + 587*G + 114*B) / 1000`, using
   integer (floor) division.
3. **Blur**: a 3x3 box blur over the grayscale image. Coordinates outside the image are
   **clamped** to the nearest edge pixel. `out = (sum of the 9 values) / 9`, again with integer
   division. Any method that gives the same result is allowed (e.g. separable running sums).
4. **Write** a binary PGM: the ASCII header `P5\n<width> <height>\n255\n` followed by the
   `width*height` output bytes.
5. Compute `sum` = sum of all output pixels and `weighted` = sum of `out[i] * ((i mod 251) + 1)`,
   where `i` is the zero-based row-major pixel index.

**Output** (exactly four lines):

```
width=<width>
height=<height>
sum=<sum>
weighted=<weighted>
```

The harness also checks the SHA-256 of the written PGM file.
