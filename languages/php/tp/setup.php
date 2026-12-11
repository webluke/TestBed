<?php
// Build step of the third-party variants (not a task source; it is not measured as code).
//
//   php setup.php <root> <srcdir> <out> <file or folder/*>...
//
// Copies the task's source file (and, for an argument "folder/*", that folder's contents, such as
// an application skeleton), composer.json and composer.lock from the variant's source folder
// into {out}, then runs `composer install` there. Every package comes from the lock file at its
// pinned version, so the install is reproducible, and it lands in {out}/vendor: the artifact the
// harness measures is the program plus its dependencies, as it would be deployed.
//
// Composer itself is composer.phar 2.11.4 in <root>/build/composer, downloaded once and checked
// against its published SHA-256. It runs inside this PHP process (the phar's bin/composer is
// required), so it has the same extensions as the build command line (on Windows: openssl and zip,
// loaded with -d extension=... because no php.ini is used). Its download cache and home folder
// are under <root>/build too, so nothing is installed outside the project.

declare(strict_types=1);

const COMPOSER_VERSION = '2.11.4';
const COMPOSER_SHA256 = '564e8ef1c09f08d3e3244b652e61379ee5153a8ea014debce0490ac9f81ec8de';

[$root, $srcdir, $out] = array_map(fn(string $p): string => rtrim(str_replace('\\', '/', $p), '/'), array_slice($argv, 1, 3));
$items = array_slice($argv, 4);

function copyTree(string $from, string $to): void
{
    if (!is_dir($to)) mkdir($to, 0777, true);
    foreach (new FilesystemIterator($from, FilesystemIterator::SKIP_DOTS) as $entry) {
        $target = $to . '/' . $entry->getFilename();
        $entry->isDir() ? copyTree($entry->getPathname(), $target) : copy($entry->getPathname(), $target);
    }
}

foreach ([...$items, 'composer.json', 'composer.lock'] as $item) {
    if (str_ends_with($item, '/*')) copyTree("$srcdir/" . substr($item, 0, -2), $out);
    elseif (!copy("$srcdir/$item", "$out/$item")) exit(1);
}

$phar = "$root/build/composer/composer.phar";
if (!is_file($phar) || hash_file('sha256', $phar) !== COMPOSER_SHA256) {
    if (!is_dir(dirname($phar))) mkdir(dirname($phar), 0777, true);
    $data = file_get_contents('https://getcomposer.org/download/' . COMPOSER_VERSION . '/composer.phar');
    if ($data === false || hash('sha256', $data) !== COMPOSER_SHA256) {
        fwrite(STDERR, "composer.phar download failed or its SHA-256 does not match\n");
        exit(1);
    }
    file_put_contents($phar, $data);
}

putenv("COMPOSER_HOME=$root/build/composer/home");
putenv("COMPOSER_CACHE_DIR=$root/build/composer/cache");
putenv('COMPOSER_NO_INTERACTION=1');
putenv('COMPOSER_DISABLE_XDEBUG_WARN=1');
$argv = $_SERVER['argv'] = ['composer', 'install', '--working-dir=' . $out, '--no-dev', '--no-progress',
    '--prefer-dist', '--classmap-authoritative', '--no-interaction', '--quiet'];
$_SERVER['argc'] = $argc = count($argv);
require "phar://$phar/bin/composer";
