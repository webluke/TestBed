<?php
// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
// Third-party variant: league/csv 9.31.1 (Composer, MIT, no dependencies) instead of calling
// fgetcsv() directly.
//
// league/csv's Reader opens the file as a stream (Reader::from), takes the first record as the
// header (setHeaderOffset(0)) and yields every following record as an array keyed by the column
// names (getRecords(), a generator: the file is streamed). Underneath it reads with PHP's CSV
// parser, which handles quoted fields, doubled quotes and line breaks inside quotes; the
// non-standard backslash escape is switched off (setEscape('')) for strict RFC 4180 behaviour.
// Strings are bytes, so ksort(SORT_STRING) and strcmp() give byte order. Money is kept in
// integer cents (PHP ints are 64-bit) and never converted to float.
declare(strict_types=1);

require __DIR__ . '/vendor/autoload.php';

use League\Csv\Reader;

function cents(string $price): int
{
    [$whole, $frac] = explode('.', $price);
    return (int) $whole * 100 + (int) $frac;
}

function money(int $c): string
{
    return sprintf('%d.%02d', intdiv($c, 100), $c % 100);
}

function main(string $path): void
{
    $reader = Reader::from($path);
    $reader->setEscape('');
    $reader->setHeaderOffset(0);

    $rows = 0;
    $multiline = 0;
    $byCat = [];         // category -> [rows, quantity, revenue]
    $byCustomer = [];    // customer -> revenue
    foreach ($reader->getRecords() as $rec) {
        $rows++;
        if (strpbrk($rec['comment'], "\r\n") !== false) {
            $multiline++;
        }
        $qty = (int) $rec['quantity'];
        $revenue = $qty * cents($rec['unit_price']);
        $cat = $rec['category'];
        $agg = $byCat[$cat] ?? [0, 0, 0];
        $byCat[$cat] = [$agg[0] + 1, $agg[1] + $qty, $agg[2] + $revenue];
        $byCustomer[$rec['customer']] = ($byCustomer[$rec['customer']] ?? 0) + $revenue;
    }

    echo "rows=$rows\n";
    echo "multiline=$multiline\n";
    ksort($byCat, SORT_STRING);
    foreach ($byCat as $cat => [$n, $q, $r]) {
        echo "$cat|$n|$q|", money($r), "\n";
    }
    $best = null;
    foreach ($byCustomer as $name => $rev) {
        $name = (string) $name;
        if ($best === null || $rev > $best[1] || ($rev === $best[1] && strcmp($name, $best[0]) < 0)) {
            $best = [$name, $rev];
        }
    }
    echo "top_customer=$best[0]|", money($best[1]), "\n";
}

main($argv[1]);
