<?php
// Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
//
// SPL's FilesystemIterator lists one folder at a time (SKIP_DOTS), with an explicit stack for
// the recursion; every regular file is hashed with hash_file('sha256') (ext/hash, always
// compiled in). Paths are joined with "/" on every OS. The union of paths is sorted by strcmp()
// (byte order), each path gets a COPY, DELETE or SAME line, and COPY files are copied with
// copy() into the output folder after mkdir(..., recursive: true) of their parent folder.
//
// PHP notes: PHP 7.1+ uses the wide-character file APIs on Windows and hands names over as
// UTF-8, so non-ASCII names are read and written back unchanged on every OS. Array keys that
// look like integers ("2024") become ints, so paths are cast back to strings before sorting.
declare(strict_types=1);

/** @return array<string, string> relative path ("/"-separated) => SHA-256 hex */
function scan(string $root): array
{
    $out = [];
    $stack = [''];
    while ($stack) {
        $rel = array_pop($stack);
        foreach (new FilesystemIterator($rel === '' ? $root : "$root/$rel", FilesystemIterator::SKIP_DOTS) as $entry) {
            $path = $rel === '' ? $entry->getFilename() : $rel . '/' . $entry->getFilename();
            if ($entry->isDir()) {
                $stack[] = $path;
            } elseif ($entry->isFile()) {
                $out[$path] = hash_file('sha256', $entry->getPathname());
            }
        }
    }
    return $out;
}

function main(string $srcRoot, string $dstRoot, string $outRoot): void
{
    $src = scan($srcRoot);
    $dst = scan($dstRoot);
    $paths = array_map('strval', array_keys($src + $dst));
    sort($paths, SORT_STRING);

    $copy = $delete = $same = $copiedBytes = 0;
    $plan = [];
    $madeDirs = [];
    foreach ($paths as $rel) {
        $s = $src[$rel] ?? null;
        $d = $dst[$rel] ?? null;
        if ($s === null) {
            $plan[] = "DELETE\t$rel\t$d";
            $delete++;
        } elseif ($s === $d) {
            $plan[] = "SAME\t$rel\t$s";
            $same++;
        } else {
            $plan[] = "COPY\t$rel\t$s";
            $copy++;
            $target = "$outRoot/$rel";
            $dir = dirname($target);
            if (!isset($madeDirs[$dir])) {
                if (!is_dir($dir)) {
                    mkdir($dir, 0777, true);
                }
                $madeDirs[$dir] = true;
            }
            copy("$srcRoot/$rel", $target);
            $copiedBytes += filesize($target);
        }
    }
    if (!is_dir($outRoot)) {
        mkdir($outRoot, 0777, true); // exists even if nothing was copied
    }
    echo 'src_files=', count($src), "\n", 'dst_files=', count($dst), "\n",
        "copy=$copy\ndelete=$delete\nsame=$same\ncopied_bytes=$copiedBytes\n",
        implode("\n", $plan), "\n";
}

main($argv[1], $argv[2], $argv[3]);
