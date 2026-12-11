<?php
// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
//
// fgetcsv() is PHP's built-in CSV reader: it handles quoted fields, doubled quotes and line
// breaks inside quotes, reading further lines as needed. Its default escape character "\" is a
// PHP extension to the format, so it is switched off (escape: "") for strict RFC 4180 behaviour.
// Strings are bytes, so ksort(SORT_STRING) and strcmp() give byte order. Money is kept in
// integer cents (PHP ints are 64-bit) and never converted to float.
declare(strict_types=1);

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
    $in = fopen($path, 'rb');
    if ($in === false) {
        fwrite(STDERR, "cannot open $path\n");
        exit(1);
    }
    $col = array_flip(fgetcsv($in, null, ',', '"', ''));
    [$ci, $qi, $pi, $ui, $mi] = [$col['category'], $col['quantity'], $col['unit_price'], $col['customer'], $col['comment']];

    $rows = 0;
    $multiline = 0;
    $byCat = [];         // category -> [rows, quantity, revenue]
    $byCustomer = [];    // customer -> revenue
    while (($rec = fgetcsv($in, null, ',', '"', '')) !== false) {
        $rows++;
        if (strpbrk($rec[$mi], "\r\n") !== false) {
            $multiline++;
        }
        $qty = (int) $rec[$qi];
        $revenue = $qty * cents($rec[$pi]);
        $cat = $rec[$ci];
        $agg = $byCat[$cat] ?? [0, 0, 0];
        $byCat[$cat] = [$agg[0] + 1, $agg[1] + $qty, $agg[2] + $revenue];
        $byCustomer[$rec[$ui]] = ($byCustomer[$rec[$ui]] ?? 0) + $revenue;
    }
    fclose($in);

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
