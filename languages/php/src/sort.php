<?php
// Task: sort - generate N LCG integers into a PHP array, sort them with sort(), print statistics.
//
// sort() is the standard library sort (zend_sort: a hybrid insertion sort + quicksort). The
// array is a "packed" PHP array, i.e. a contiguous vector of zvals, PHP's growable list.
declare(strict_types=1);

const MOD = 2147483647;

function main(int $n): void
{
    $state = 12345;
    $values = [];
    for ($i = 0; $i < $n; $i++) {
        $state = ($state * 48271) % MOD;
        $values[] = $state;
    }
    sort($values, SORT_NUMERIC);

    $checksum = 0;     // stays below 2^53, far inside PHP's 64-bit int range
    foreach ($values as $i => $v) {
        $checksum += ($v % 1000) * ($i % 1000);
    }
    echo "min={$values[0]}\n";
    echo "max={$values[$n - 1]}\n";
    echo "median={$values[intdiv($n, 2)]}\n";
    echo "checksum=$checksum\n";
}

main((int) $argv[1]);
