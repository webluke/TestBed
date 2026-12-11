<?php
// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
// Third-party variant: Imagick 3.8.1 (PECL, PHP-3.01) over ImageMagick (Windows: 7.1.1 Q16 from
// the PECL DLL zip; Ubuntu: php-imagick 3.7.0 on ImageMagick 6.9.12 Q16).
//
// ImageMagick decodes the PPM (new Imagick($path)) and encodes the PGM (writeImage with the PGM
// coder, which writes exactly "P5\n<w> <h>\n255\n" for an 8-bit gray image without a comment).
// The pixels cross between ImageMagick and PHP as raw 8-bit strings: getImageBlob() with the
// "rgb" format and depth 8, and readImageBlob() with the "gray" format and an explicit size.
// ImageMagick keeps 16-bit samples (Q16), and 8 -> 16 -> 8 bits (x257, /257) is exact.
// Grayscale and the blur stay hand-written, as in the standard-library source: ImageMagick's
// own grayscale and convolution work in floating point and round differently from the spec.
// The blur is separable: a horizontal 3-tap sum per row, then a vertical 3-tap sum of those,
// then intdiv by 9.
declare(strict_types=1);

/** @return array{int, int, string} width, height and the RGB bytes, decoded by ImageMagick */
function read_ppm(string $path): array
{
    $im = new Imagick($path);
    if ($im->getImageFormat() !== 'PPM') {
        throw new RuntimeException('not a PPM');
    }
    $im->setFormat('rgb');                    // raw samples out: 8 bits each, no header
    $im->setImageFormat('rgb');
    $im->setImageDepth(8);
    return [$im->getImageWidth(), $im->getImageHeight(), $im->getImageBlob()];
}

/** Writes 8-bit gray pixels as a binary PGM with ImageMagick's PGM coder. */
function write_pgm(string $path, int $w, int $h, string $gray): void
{
    $im = new Imagick();
    $im->setSize($w, $h);
    $im->setOption('depth', '8');
    $im->setFormat('gray');                   // raw 8-bit samples in
    $im->readImageBlob($gray);
    $im->setFormat('pgm');
    $im->setImageFormat('pgm');
    $im->setImageDepth(8);
    $im->writeImage($path);
}

function main(string $src, string $dst): void
{
    [$w, $h, $rgb] = read_ppm($src);
    $npix = $w * $h;

    // grayscale: g = (299R + 587G + 114B) div 1000 (unpack('C*') is 1-based)
    $bytes = unpack('C*', $rgb);
    $gray = [];
    for ($i = 1, $end = $npix * 3; $i <= $end; $i += 3) {
        $gray[] = intdiv(299 * $bytes[$i] + 587 * $bytes[$i + 1] + 114 * $bytes[$i + 2], 1000);
    }
    unset($bytes);

    // horizontal pass with clamped edges
    $hsum = [];
    for ($y = 0; $y < $h; $y++) {
        $row = $y * $w;
        $last = $row + $w - 1;
        for ($x = $row; $x <= $last; $x++) {
            $l = $x > $row ? $x - 1 : $row;
            $r = $x < $last ? $x + 1 : $last;
            $hsum[] = $gray[$l] + $gray[$x] + $gray[$r];
        }
    }

    // vertical pass with clamped edges, then /9; sums are accumulated on the way
    $out = [];
    $sum = 0;
    $weighted = 0;
    $i = 0;
    for ($y = 0; $y < $h; $y++) {
        $up = ($y > 0 ? $y - 1 : 0) * $w;
        $mid = $y * $w;
        $down = ($y < $h - 1 ? $y + 1 : $h - 1) * $w;
        for ($x = 0; $x < $w; $x++, $i++) {
            $v = intdiv($hsum[$up + $x] + $hsum[$mid + $x] + $hsum[$down + $x], 9);
            $out[] = $v;
            $sum += $v;
            $weighted += $v * ($i % 251 + 1);
        }
    }

    write_pgm($dst, $w, $h, pack('C*', ...$out));

    echo "width=$w\n";
    echo "height=$h\n";
    echo "sum=$sum\n";
    echo "weighted=$weighted\n";
}

main($argv[1], $argv[2]);
