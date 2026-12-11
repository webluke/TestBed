<?php
// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
//
// Approach: arrays of arrays (packed PHP arrays of floats). B is transposed first so the inner
// loop walks two rows sequentially (i-j-k order on A and B^T). The LCG product stays below
// 2^47, so plain 64-bit int arithmetic is exact.
declare(strict_types=1);

const MOD = 2147483647;

/** Fills an n x n matrix in row-major order from the shared LCG state. */
function fill(int $n, int &$state): array
{
    $m = [];
    for ($i = 0; $i < $n; $i++) {
        $row = [];
        for ($j = 0; $j < $n; $j++) {
            $state = ($state * 48271) % MOD;
            $row[] = $state / 2147483647.0;
        }
        $m[] = $row;
    }
    return $m;
}

function main(int $n): void
{
    $state = 42;
    $a = fill($n, $state);
    $b = fill($n, $state);

    // bt[j] is column j of B
    $bt = [];
    for ($j = 0; $j < $n; $j++) {
        $bt[] = array_column($b, $j);
    }

    $trace = 0.0;
    $total = 0.0;
    for ($i = 0; $i < $n; $i++) {
        $arow = $a[$i];
        for ($j = 0; $j < $n; $j++) {
            $bcol = $bt[$j];
            $s = 0.0;
            for ($k = 0; $k < $n; $k++) {
                $s += $arow[$k] * $bcol[$k];
            }
            if ($i === $j) {
                $trace += $s;
            }
            $total += $s;
        }
    }
    // %F is the locale-independent float conversion
    printf("trace=%.6F\n", $trace);
    printf("sum=%.6F\n", $total);
}

main((int) $argv[1]);
