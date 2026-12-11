<?php
// Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
//
// SPL's FilesystemIterator lists one folder (SKIP_DOTS drops . and ..); an explicit stack does
// the recursion so each folder's entry count is known (RecursiveDirectoryIterator would hide
// empty folders). isDir()/getSize() use the stat data PHP caches per entry. On Windows PHP 7.1+
// uses the wide (UTF-16) file APIs and hands names over as UTF-8, so non-ASCII names work on
// every OS. A name is non-ASCII if it has any byte >= 0x80; strtolower() is ASCII-only (PHP 8.2+).
declare(strict_types=1);

function extension(string $name): string
{
    $dot = strrpos($name, '.');
    if ($dot === false || $dot === 0 || $dot === strlen($name) - 1) {
        return '(none)';
    }
    return strtolower(substr($name, $dot + 1));
}

function main(string $root): void
{
    $dirs = $files = $total = $empty = $nonAscii = $maxDepth = 0;
    $largest = ['', -1];
    $byExt = [];         // extension -> [file count, total bytes]
    $stack = [[$root, '', 0]];
    while ($stack) {
        [$path, $rel, $depth] = array_pop($stack);
        $entries = 0;
        $d = $depth + 1;
        foreach (new FilesystemIterator($path, FilesystemIterator::SKIP_DOTS) as $entry) {
            $entries++;
            $name = $entry->getFilename();
            $childRel = $rel === '' ? $name : "$rel/$name";
            $maxDepth = max($maxDepth, $d);
            if (preg_match('/[\x80-\xFF]/', $name)) {
                $nonAscii++;
            }
            if ($entry->isDir() && !$entry->isLink()) {
                $dirs++;
                $stack[] = [$entry->getPathname(), $childRel, $d];
            } else {
                $files++;
                $size = $entry->getSize();
                $total += $size;
                $ext = extension($name);
                $agg = $byExt[$ext] ?? [0, 0];
                $byExt[$ext] = [$agg[0] + 1, $agg[1] + $size];
                if ($size > $largest[1]) {
                    $largest = [$childRel, $size];
                }
            }
        }
        if ($entries === 0 && $rel !== '') {
            $empty++;
        }
    }

    echo "dirs=$dirs\nfiles=$files\nbytes=$total\nempty_dirs=$empty\n";
    echo "non_ascii=$nonAscii\nmax_depth=$maxDepth\nlargest=$largest[0] $largest[1]\n";
    $exts = [];
    foreach ($byExt as $ext => [$n, $b]) {
        $exts[] = [(string) $ext, $n, $b];
    }
    usort($exts, fn($a, $b) => $b[2] <=> $a[2] ?: strcmp($a[0], $b[0]));
    foreach (array_slice($exts, 0, 10) as [$ext, $n, $b]) {
        echo "ext=$ext $n $b\n";
    }
}

main($argv[1]);
