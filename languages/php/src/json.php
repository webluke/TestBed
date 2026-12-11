<?php
// Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
//
// Uses ext/json (always compiled in since PHP 8.0): json_decode() into associative arrays and
// json_encode() for the output. PHP strings are UTF-8 byte strings, so the decoder turns \uXXXX
// escapes and surrogate pairs into UTF-8 bytes; the code-point count of a note is the number of
// bytes that are not UTF-8 continuation bytes (10xxxxxx), counted with preg_match_all() so no
// mbstring extension is needed (it is not enabled by default on Windows). strcmp() is a byte
// comparison, which for UTF-8 is code-point order.
declare(strict_types=1);

function main(string $src, string $dst): void
{
    $doc = json_decode(file_get_contents($src), true, 512, JSON_THROW_ON_ERROR);
    $records = $doc['records'];

    $active = 0;
    $scoreSum = 0.0;
    $noteCp = 0;
    $tags = [];
    $cities = [];
    $picked = [];
    foreach ($records as $r) {
        if ($r['active']) {
            $active++;
        }
        $scoreSum += $r['score'];
        foreach ($r['tags'] as $t) {
            $tags[$t] = true;
        }
        if ($r['notes'] !== null) {
            $noteCp += preg_match_all('/[^\x80-\xBF]/', $r['notes']);
        }
        $city = $r['address']['city'];
        $cities[$city] = ($cities[$city] ?? 0) + 1;
        if ($r['active'] && $r['score'] >= 90) {
            $picked[] = ['id' => $r['id'], 'name' => $r['name'], 'city' => $city, 'score' => $r['score']];
        }
    }

    $top = [];
    foreach ($cities as $name => $count) {
        $top[] = [(string) $name, $count];    // numeric-looking keys become ints; cast back
    }
    usort($top, fn($a, $b) => $b[1] <=> $a[1] ?: strcmp($a[0], $b[0]));
    usort($picked, fn($a, $b) => $b['score'] <=> $a['score'] ?: $a['id'] <=> $b['id']);
    file_put_contents($dst, json_encode($picked, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));

    echo 'records=', count($records), "\n";
    echo "active=$active\n";
    printf("score_sum=%.2f\n", $scoreSum);
    echo 'unique_tags=', count($tags), "\n";
    echo "note_codepoints=$noteCp\n";
    foreach (array_slice($top, 0, 5) as [$name, $count]) {
        echo "city=$name $count\n";
    }
}

main($argv[1], $argv[2]);
