<?php
// Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
//
// The file is read with fread() in 64 KiB chunks into a small rolling string buffer: whenever
// less than one whole packet (13 bytes) of look-ahead is left, the unread tail is kept and the
// next chunk appended (bounded memory). The decoder follows the spec's scan rule exactly: a 0xA5
// byte starts a candidate packet that is either valid (taken whole) or rejected (truncated, bad
// header or bad CRC: skip one byte). strpos() jumps over runs without a sync byte. The
// CRC-16/CCITT-FALSE is hand-written and table-driven; payload fields are assembled from ord()
// bytes (little-endian) and sign-extended by hand.
//
// PHP notes: ints are 64-bit, so the sums and the rounded means are exact. Strings are byte
// arrays, so $buf[$i] is one byte; ord() and table lookups are the cheapest per-byte operations
// the Zend VM has (unpack() per field would cost a function call and an array each time).
declare(strict_types=1);

const CHUNK = 65536;
const SYNC = "\xA5";
const PAYLOAD_LEN = [1 => 2, 2 => 6, 3 => 8, 4 => 2];
const MAX_PACKET = 3 + 8 + 2;

/** @return list<int> the 256-entry CRC-16/CCITT table */
function crc_table(): array
{
    $table = [];
    for ($n = 0; $n < 256; $n++) {
        $c = $n << 8;
        for ($k = 0; $k < 8; $k++) {
            $c = ($c & 0x8000) ? (($c << 1) ^ 0x1021) : ($c << 1);
        }
        $table[] = $c & 0xFFFF;
    }
    return $table;
}

/** A field's [min, max, sum] after adding $v. */
function add(array &$s, int $v): void
{
    if ($v < $s[0]) {
        $s[0] = $v;
    }
    if ($v > $s[1]) {
        $s[1] = $v;
    }
    $s[2] += $v;
}

/** sum / count rounded half away from zero. */
function mean(array $s, int $count): int
{
    $q = intdiv(2 * abs($s[2]) + $count, 2 * $count);
    return $s[2] < 0 ? -$q : $q;
}

/** An integer in units of 10^-decimals as a decimal string: -5, 2 -> "-0.05". */
function fixed(int $v, int $decimals): string
{
    $s = str_pad((string) abs($v), $decimals + 1, '0', STR_PAD_LEFT);
    return ($v < 0 ? '-' : '') . substr($s, 0, -$decimals) . '.' . substr($s, -$decimals);
}

function main(string $path): void
{
    $table = crc_table();
    $empty = [PHP_INT_MAX, PHP_INT_MIN, 0];
    $counts = [1 => 0, 2 => 0, 3 => 0, 4 => 0];
    $temp = $battery = $ax = $ay = $az = $lat = $lon = $empty;
    $total = $badHeader = $badCrc = $truncated = $gaps = $skipped = 0;
    $inGap = false;

    $f = fopen($path, 'rb');
    $buf = '';
    $len = 0;
    $pos = 0;
    $eof = false;
    while (true) {
        // Keep at least one whole packet of look-ahead unless the file has ended.
        if (!$eof && $len - $pos < MAX_PACKET) {
            $chunk = fread($f, CHUNK);
            if ($chunk !== false && $chunk !== '') {
                $total += strlen($chunk);
                $buf = substr($buf, $pos) . $chunk;
                $len = strlen($buf);
                $pos = 0;
                continue;
            }
            $eof = true;
        }
        if ($pos >= $len) {
            break;
        }
        if ($buf[$pos] !== SYNC) {
            $next = strpos($buf, SYNC, $pos);
            if ($next === false) {
                $next = $len;
            }
            if (!$inGap) {
                $gaps++;
                $inGap = true;
            }
            $skipped += $next - $pos;
            $pos = $next;
            continue;
        }
        // Candidate packet at $pos.
        $avail = $len - $pos;
        $ok = false;
        if ($avail < 3) {
            $truncated++;
        } else {
            $type = ord($buf[$pos + 1]);
            $plen = ord($buf[$pos + 2]);
            if ((PAYLOAD_LEN[$type] ?? -1) !== $plen) {
                $badHeader++;
            } elseif ($avail < 5 + $plen) {
                $truncated++;
            } else {
                $crc = 0xFFFF;
                for ($i = $pos + 1, $end = $pos + 3 + $plen; $i < $end; $i++) {
                    $crc = (($crc << 8) & 0xFFFF) ^ $table[($crc >> 8) ^ ord($buf[$i])];
                }
                if ($crc !== ((ord($buf[$end]) << 8) | ord($buf[$end + 1]))) {
                    $badCrc++;
                } else {
                    $ok = true;
                }
            }
        }
        if (!$ok) {
            if (!$inGap) {
                $gaps++;
                $inGap = true;
            }
            $skipped++;
            $pos++;
            continue;
        }
        $p = $pos + 3;
        $counts[$type]++;
        switch ($type) {
            case 1:
                $v = ord($buf[$p]) | (ord($buf[$p + 1]) << 8);
                add($temp, $v >= 0x8000 ? $v - 0x10000 : $v);
                break;
            case 2:
                $v = ord($buf[$p]) | (ord($buf[$p + 1]) << 8);
                add($ax, $v >= 0x8000 ? $v - 0x10000 : $v);
                $v = ord($buf[$p + 2]) | (ord($buf[$p + 3]) << 8);
                add($ay, $v >= 0x8000 ? $v - 0x10000 : $v);
                $v = ord($buf[$p + 4]) | (ord($buf[$p + 5]) << 8);
                add($az, $v >= 0x8000 ? $v - 0x10000 : $v);
                break;
            case 3:
                $v = ord($buf[$p]) | (ord($buf[$p + 1]) << 8) | (ord($buf[$p + 2]) << 16) | (ord($buf[$p + 3]) << 24);
                add($lat, $v >= 0x80000000 ? $v - 0x100000000 : $v);
                $v = ord($buf[$p + 4]) | (ord($buf[$p + 5]) << 8) | (ord($buf[$p + 6]) << 16) | (ord($buf[$p + 7]) << 24);
                add($lon, $v >= 0x80000000 ? $v - 0x100000000 : $v);
                break;
            default:
                add($battery, ord($buf[$p]) | (ord($buf[$p + 1]) << 8));
        }
        $pos += 5 + $plen;
        $inGap = false;
    }
    fclose($f);

    $triple = fn (array $s, int $n, callable $conv): string => $conv($s[0]) . '/' . $conv($s[1]) . '/' . $conv(mean($s, $n));
    $int = fn (int $v): string => (string) $v;
    $deg = fn (int $v): string => fixed($v, 7);
    $out = ["bytes=$total", 'packets=' . array_sum($counts)];
    $n = $counts[1];
    $out[] = "temperature count=$n" . ($n ? ' min=' . fixed($temp[0], 2) . ' max=' . fixed($temp[1], 2) . ' mean=' . fixed(mean($temp, $n), 2) : '');
    $n = $counts[2];
    $out[] = "accel count=$n" . ($n ? ' x=' . $triple($ax, $n, $int) . ' y=' . $triple($ay, $n, $int) . ' z=' . $triple($az, $n, $int) : '');
    $n = $counts[3];
    $out[] = "gps count=$n" . ($n ? ' lat=' . $triple($lat, $n, $deg) . ' lon=' . $triple($lon, $n, $deg) : '');
    $n = $counts[4];
    $out[] = "battery count=$n" . ($n ? " min={$battery[0]} max={$battery[1]} mean=" . mean($battery, $n) : '');
    array_push($out, "bad_header=$badHeader", "bad_crc=$badCrc", "truncated=$truncated", "gaps=$gaps", "skipped_bytes=$skipped");
    echo implode("\n", $out), "\n";
}

main($argv[1]);
