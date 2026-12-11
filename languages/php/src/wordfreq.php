<?php
// Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
//
// Approach: read the file line by line (a newline always separates words, so no word spans two
// lines), lower-case each line with strtolower() (ASCII-only since PHP 8.2) and extract words
// with preg_match_all('/[a-z]+/'). Counts live in a PHP array used as a hash map. Streaming by
// line keeps memory small: matching the whole 32 MB file at once would build a ~5M-element array.
// array_multisort() then sorts by count descending and word ascending (SORT_STRING = byte-wise).
// Words contain only letters, so PHP never converts the keys to integers.
declare(strict_types=1);

function main(string $path): void
{
    $fh = fopen($path, 'rb');
    if ($fh === false) {
        fwrite(STDERR, "cannot open $path\n");
        exit(1);
    }
    $counts = [];
    $total = 0;
    while (($line = fgets($fh)) !== false) {
        $total += preg_match_all('/[a-z]+/', strtolower($line), $m);
        foreach ($m[0] as $w) {
            $counts[$w] = ($counts[$w] ?? 0) + 1;
        }
    }
    fclose($fh);

    $words = array_keys($counts);
    $freq = array_values($counts);
    array_multisort($freq, SORT_DESC, SORT_NUMERIC, $words, SORT_ASC, SORT_STRING);

    $out = "total=$total\nunique=" . count($words) . "\n";
    for ($i = 0, $top = min(10, count($words)); $i < $top; $i++) {
        $out .= "{$words[$i]} {$freq[$i]}\n";
    }
    echo $out;
}

main($argv[1]);
