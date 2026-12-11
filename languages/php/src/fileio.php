<?php
// Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
//
// The CRC is computed in PHP (not hash('crc32b') or crc32()) so this measures the language's
// byte loop, as the spec requires. unpack('C*') turns each chunk into an array of byte values,
// which is faster to iterate than calling ord() on every string offset. PHP ints are 64-bit,
// so the unsigned 32-bit CRC fits without masking and >> is a logical shift for it.
declare(strict_types=1);

const CHUNK = 65536;

/** @return int[] the 256-entry CRC-32 (IEEE, reflected 0xEDB88320) lookup table */
function make_table(): array
{
    $table = [];
    for ($n = 0; $n < 256; $n++) {
        $c = $n;
        for ($k = 0; $k < 8; $k++) {
            $c = ($c & 1) ? (0xEDB88320 ^ ($c >> 1)) : ($c >> 1);
        }
        $table[] = $c;
    }
    return $table;
}

function main(string $src, string $dst): void
{
    $table = make_table();
    $in = fopen($src, 'rb');
    $out = fopen($dst, 'wb');
    if ($in === false || $out === false) {
        fwrite(STDERR, "cannot open files\n");
        exit(1);
    }
    $crc = 0xFFFFFFFF;
    $total = 0;
    while (!feof($in)) {
        $chunk = fread($in, CHUNK);
        if ($chunk === false || $chunk === '') {
            break;
        }
        foreach (unpack('C*', $chunk) as $b) {
            $crc = $table[($crc ^ $b) & 0xFF] ^ ($crc >> 8);
        }
        fwrite($out, $chunk);
        $total += strlen($chunk);
    }
    fclose($in);
    fclose($out);
    $crc ^= 0xFFFFFFFF;
    echo "bytes=$total\n";
    printf("crc32=%08x\n", $crc);
}

main($argv[1], $argv[2]);
