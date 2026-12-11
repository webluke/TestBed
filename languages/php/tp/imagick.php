<?php
// Build step of the Windows Imagick variant (not a task source; it is not measured as code).
//
//   php imagick.php <root> <srcdir> <out> <file>...
//
// Windows has no system ImageMagick: the PECL build of Imagick 3.8.1 for PHP 8.4 TS (VS17, x64)
// ships php_imagick.dll with the ImageMagick DLLs it needs. This step downloads that zip once
// into <root>/build/deps/dl, checks its SHA-256, unpacks it into <root>/build/deps/php/windows/
// imagick, and copies the task source and the zip's DLLs into {out}. The run command loads
// {out}/php_imagick.dll by absolute path; Windows finds the ImageMagick DLLs it depends on in the
// current directory, which the harness sets to {out}. So the artifact counts the library.

declare(strict_types=1);

const ZIP = 'php_imagick-3.8.1-8.4-ts-vs17-x64.zip';
const URL = 'https://downloads.php.net/~windows/pecl/releases/imagick/3.8.1/' . ZIP;
const SHA256 = 'eec88e274fe51f98a030a10d65982f1d0cae66607de53a255e5aca41313eadbb';

[$root, $srcdir, $out] = array_map(fn(string $p): string => rtrim(str_replace('\\', '/', $p), '/'), array_slice($argv, 1, 3));

$zip = "$root/build/deps/dl/" . ZIP;
$dir = "$root/build/deps/php/windows/imagick";
if (!is_file("$dir/php_imagick.dll")) {
    if (!is_file($zip) || hash_file('sha256', $zip) !== SHA256) {
        if (!is_dir(dirname($zip))) mkdir(dirname($zip), 0777, true);
        $data = file_get_contents(URL);
        if ($data === false || hash('sha256', $data) !== SHA256) {
            fwrite(STDERR, ZIP . " download failed or its SHA-256 does not match\n");
            exit(1);
        }
        file_put_contents($zip, $data);
    }
    $z = new ZipArchive();
    if ($z->open($zip) !== true || !$z->extractTo($dir)) {
        fwrite(STDERR, "cannot unpack $zip\n");
        exit(1);
    }
    $z->close();
}

foreach (array_slice($argv, 4) as $file) {
    if (!copy("$srcdir/$file", "$out/$file")) exit(1);
}
foreach (glob("$dir/*.dll") as $dll) {
    if (!copy($dll, "$out/" . basename($dll))) exit(1);
}
