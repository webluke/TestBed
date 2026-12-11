<?php
// Task: log-analyzer - web access log analysis (combined log format + response time).
//
// The log is streamed line by line with fgets(). Every line (without its "\n") is matched with
// preg_match() (PCRE2, the regex engine bundled with PHP) against the spec's expression. PCRE's
// "$" also matches before a final "\n", so the pattern is anchored with \A ... \z instead: the
// whole string must match. Lines that don't match, or whose month name is unknown, are
// malformed. Per-URL response times are kept in int arrays for the exact nearest-rank p95.
//
// PHP notes: PHP turns numeric-string array keys into ints ("123" -> 123), so URLs are looked up
// in arrays but sorted by explicit strcmp() (byte order), never by the key type. sort() of the
// response times uses SORT_NUMERIC on ints.
declare(strict_types=1);

const LINE = '~\A(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] '
    . '"([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)\z~';
const MONTHS = ['Jan' => '01', 'Feb' => '02', 'Mar' => '03', 'Apr' => '04', 'May' => '05', 'Jun' => '06',
    'Jul' => '07', 'Aug' => '08', 'Sep' => '09', 'Oct' => '10', 'Nov' => '11', 'Dec' => '12'];
const MIN_P95_REQUESTS = 20;

/** count/total as a percentage with two decimals, rounded half-up in integer arithmetic. */
function pct(int $count, int $total): string
{
    $h = $total === 0 ? 0 : intdiv($count * 20000 + $total, 2 * $total);
    return intdiv($h, 100) . '.' . str_pad((string) ($h % 100), 2, '0', STR_PAD_LEFT);
}

function main(string $path): void
{
    $lines = $malformed = $bytes = 0;
    $ips = [];          // ip => true
    $statusClass = [0, 0, 0, 0, 0, 0];
    $hours = [];        // "YYYY-MM-DDTHH" => requests
    $times = [];        // url => list of response times
    $in = fopen($path, 'rb');
    while (($line = fgets($in)) !== false) {
        $lines++;
        if (!preg_match(LINE, rtrim($line, "\n"), $m) || !isset(MONTHS[$m[4]])) {
            $malformed++;
            continue;
        }
        // $m: 1 ip, 2 user, 3 dd, 4 mon, 5 yyyy, 6 hh, 7 mi, 8 ss, 9 zone, 10 method, 11 target,
        //     12 protocol, 13 status, 14 bytes, 15 referer, 16 user agent, 17 response time
        $ips[$m[1]] = true;
        $statusClass[(int) $m[13][0]]++;
        if ($m[14] !== '-') {
            $bytes += (int) $m[14];
        }
        $key = $m[5] . '-' . MONTHS[$m[4]] . '-' . $m[3] . 'T' . $m[6];
        $hours[$key] = ($hours[$key] ?? 0) + 1;
        $q = strpos($m[11], '?');
        $url = $q === false ? $m[11] : substr($m[11], 0, $q);
        $times[$url][] = (int) $m[17];
    }
    fclose($in);

    $requests = $lines - $malformed;
    $out = ["lines=$lines", "requests=$requests", "malformed=$malformed", 'unique_ips=' . count($ips), "bytes=$bytes"];
    for ($c = 1; $c <= 5; $c++) {
        $out[] = "status {$c}xx {$statusClass[$c]} " . pct($statusClass[$c], $requests);
    }
    ksort($hours, SORT_STRING);
    foreach ($hours as $key => $n) {
        $out[] = "hour $key $n";
    }

    $byCount = [];      // [count, url]
    $p95 = [];          // [p95, count, url]
    foreach ($times as $url => $ts) {
        $url = (string) $url;
        $n = count($ts);
        $byCount[] = [$n, $url];
        if ($n >= MIN_P95_REQUESTS) {
            sort($ts, SORT_NUMERIC);
            $p95[] = [$ts[intdiv(95 * $n + 99, 100) - 1], $n, $url]; // nearest rank: ceil(0.95 n)
        }
    }
    usort($byCount, fn (array $a, array $b): int => $b[0] <=> $a[0] ?: strcmp($a[1], $b[1]));
    foreach (array_slice($byCount, 0, 10) as $i => [$n, $url]) {
        $out[] = 'top_count ' . ($i + 1) . " $n $url";
    }
    usort($p95, fn (array $a, array $b): int => $b[0] <=> $a[0] ?: strcmp($a[2], $b[2]));
    foreach (array_slice($p95, 0, 10) as $i => [$p, $n, $url]) {
        $out[] = 'top_p95 ' . ($i + 1) . " $p $n $url";
    }
    echo implode("\n", $out), "\n";
}

main($argv[1]);
