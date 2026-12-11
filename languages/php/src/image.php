<?php
// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Approach: the whole file is read into a string; the header is parsed by hand and the pixels
// are unpacked into flat int arrays indexed y*w+x. The blur is separable: a horizontal 3-tap
// sum per row, then a vertical 3-tap sum of those, then intdiv by 9. That gives exactly the same
// result as summing the 9 neighbours directly. pack('C*', ...) writes the output bytes.
declare(strict_types=1);

/** @return array{int, int, string} width, height and the raw RGB bytes */
function read_ppm(string $path): array
{
    $data = file_get_contents($path);
    if ($data === false) {
        throw new RuntimeException("cannot read $path");
    }
    // Header: "P6" <ws> width <ws> height <ws> maxval <single ws> pixels
    $ws = " \t\r\n";
    $fields = [];
    $pos = 0;
    while (count($fields) < 4) {
        $pos += strspn($data, $ws, $pos);
        $len = strcspn($data, $ws, $pos);
        $fields[] = substr($data, $pos, $len);
        $pos += $len;
    }
    $pos++;                                   // the single whitespace byte after maxval
    if ($fields[0] !== 'P6') {
        throw new RuntimeException('not a binary PPM');
    }
    $w = (int) $fields[1];
    $h = (int) $fields[2];
    return [$w, $h, substr($data, $pos, $w * $h * 3)];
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

    file_put_contents($dst, "P5\n$w $h\n255\n" . pack('C*', ...$out));

    echo "width=$w\n";
    echo "height=$h\n";
    echo "sum=$sum\n";
    echo "weighted=$weighted\n";
}

main($argv[1], $argv[2]);
