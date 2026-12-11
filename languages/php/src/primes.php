<?php
// Task: primes - Sieve of Eratosthenes up to N.
//
// Approach: the N+1 flags are one binary string ("\1" = prime, "\0" = composite), so the sieve
// costs one byte per number. A PHP array of ints would cost ~16 bytes per element (one zval
// each), i.e. ~320 MB for the default N. String offsets are written in place ($s[$j] = "\0").
// The final walk uses strpos() to jump from one "\1" byte to the next; that still visits every
// flag, it just does the scanning in C instead of one PHP opcode loop per number.
declare(strict_types=1);

function main(int $n): void
{
    $sieve = str_repeat("\1", $n + 1);
    $sieve[0] = "\0";
    if ($n >= 1) {
        $sieve[1] = "\0";
    }
    for ($i = 2; $i * $i <= $n; $i++) {
        if ($sieve[$i] === "\1") {
            for ($j = $i * $i; $j <= $n; $j += $i) {
                $sieve[$j] = "\0";
            }
        }
    }

    $count = 0;
    $sum = 0;          // PHP ints are 64-bit on every supported platform
    $last = 0;
    $p = strpos($sieve, "\1");
    while ($p !== false) {
        $count++;
        $sum += $p;
        $last = $p;
        $p = strpos($sieve, "\1", $p + 1);
    }
    echo "count=$count\n";
    echo "sum=$sum\n";
    echo "last=$last\n";
}

main((int) $argv[1]);
