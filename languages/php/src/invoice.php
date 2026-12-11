<?php
// Task: invoice - a month-end invoice run with exact integer money.
//
// The four small files (customers, products, tax rates, discount tiers) go into arrays keyed by
// id; the orders file is streamed with fgets(). Every accepted line is priced in
// ten-thousandths, its discount rounded half-up to 1/10000 (intdiv on non-negative ints) and its
// amount rounded half-up to cents, then appended to its customer's list. Invoices are written in
// ascending customer id order; each invoice is built as one string and written with one fwrite().
//
// PHP notes: ints are 64-bit, so all money is exact without bcmath. The files are not quoted, so
// explode(',') is a correct parser (fgetcsv would also work but does more). Prices are split at
// the dot and parsed as two integers, never through a float. Customer ids like "C000001" are not
// numeric strings, so they stay string keys and ksort(SORT_STRING) is byte order.
declare(strict_types=1);

/** @return list<list<string>> the fields of every data row (the header line is skipped) */
function read_rows(string $path): array
{
    $lines = file($path, FILE_IGNORE_NEW_LINES);
    array_shift($lines);
    return array_map(fn (string $l): array => explode(',', $l), $lines);
}

/** "1907.4015" -> 19074015 (ten-thousandths), without floating point. */
function price4(string $text): int
{
    [$whole, $frac] = explode('.', $text);
    return (int) $whole * 10000 + (int) $frac;
}

function cents(int $c): string
{
    return intdiv($c, 100) . '.' . str_pad((string) ($c % 100), 2, '0', STR_PAD_LEFT);
}

function main(array $args): void
{
    [$customersPath, $productsPath, $ordersPath, $taxPath, $discountsPath, $outPath] = $args;

    $customers = [];  // id => [name, region]
    foreach (read_rows($customersPath) as [$id, $name, $region]) {
        $customers[$id] = [$name, $region];
    }
    $products = [];   // sku => [price4, class]
    foreach (read_rows($productsPath) as [$sku, , $price, $class]) {
        $products[$sku] = [price4($price), $class];
    }
    $rates = [];      // "DE|S" => basis points
    foreach (read_rows($taxPath) as [$region, $class, $bp]) {
        $rates["$region|$class"] = (int) $bp;
    }
    $tiers = [];      // min_qty => bp, largest threshold first
    foreach (read_rows($discountsPath) as [$q, $bp]) {
        $tiers[(int) $q] = (int) $bp;
    }
    krsort($tiers);

    $byCustomer = []; // customer id => list of [order id, sku, qty, price4, bp, amount, class]
    $rejected = 0;
    $in = fopen($ordersPath, 'rb');
    fgets($in); // header
    while (($line = fgets($in)) !== false) {
        [$orderId, , $cid, $sku, $qtyText] = explode(',', rtrim($line, "\n"));
        $qty = (int) $qtyText;
        if (!isset($customers[$cid]) || !isset($products[$sku]) || $qty < 1 || $qty > 999) {
            $rejected++;
            continue;
        }
        [$p4, $class] = $products[$sku];
        $bp = 0;
        foreach ($tiers as $minQty => $tierBp) {
            if ($qty >= $minQty) {
                $bp = $tierBp;
                break;
            }
        }
        $gross4 = $qty * $p4;
        $discount4 = intdiv($gross4 * $bp + 5000, 10000);   // half-up to ten-thousandths
        $amount = intdiv($gross4 - $discount4 + 50, 100);   // half-up to cents
        $byCustomer[$cid][] = [$orderId, $sku, $qty, $p4, $bp, $amount, $class];
    }
    fclose($in);
    ksort($byCustomer, SORT_STRING);

    $out = fopen($outPath, 'wb');
    $nInvoices = $nLines = $gSub = $gTax = 0;
    $largestId = '';
    $largestTotal = -1;
    foreach ($byCustomer as $cid => $lines) {
        [$name, $region] = $customers[$cid];
        $nInvoices++;
        $text = "INVOICE|$nInvoices|$cid|$name|$region\n";
        $taxable = ['S' => 0, 'R' => 0];
        foreach ($lines as [$orderId, $sku, $qty, $p4, $bp, $amount, $class]) {
            $price = intdiv($p4, 10000) . '.' . str_pad((string) ($p4 % 10000), 4, '0', STR_PAD_LEFT);
            $text .= "LINE|$orderId|$sku|$qty|$price|$bp|" . cents($amount) . "\n";
            $taxable[$class] += $amount;
        }
        $nLines += count($lines);
        $subtotal = $taxable['S'] + $taxable['R'];
        $text .= 'SUBTOTAL|' . cents($subtotal) . "\n";
        $tax = 0;
        foreach (['S', 'R'] as $class) {
            $rate = $rates["$region|$class"];
            $t = intdiv($taxable[$class] * $rate + 5000, 10000); // half-up to cents, per class
            $tax += $t;
            $text .= "TAX|$class|$rate|" . cents($taxable[$class]) . '|' . cents($t) . "\n";
        }
        $total = $subtotal + $tax;
        $text .= 'TOTAL|' . cents($total) . "\nEND\n";
        fwrite($out, $text);
        $gSub += $subtotal;
        $gTax += $tax;
        if ($total > $largestTotal) { // ascending ids: the first (lowest) id wins ties
            $largestId = $cid;
            $largestTotal = $total;
        }
    }
    fwrite($out, "GRAND|$nInvoices|$nLines|" . cents($gSub) . '|' . cents($gTax) . '|' . cents($gSub + $gTax) . "\n");
    fclose($out);

    echo 'customers=', count($customers), "\n",
        "invoices=$nInvoices\n",
        "lines=$nLines\n",
        "rejected=$rejected\n",
        'subtotal=', cents($gSub), "\n",
        'tax=', cents($gTax), "\n",
        'total=', cents($gSub + $gTax), "\n",
        "largest=$largestId|", cents($largestTotal), "\n";
}

main(array_slice($argv, 1, 6));
