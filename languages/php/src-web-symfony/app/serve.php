<?php
// The launcher of the benchmark's Symfony variant:
//
//   php serve.php <task> <task args...> [--ini=<php setting>...]
//
// It serves the app the plain-PHP way, without the Symfony CLI's `symfony server:start`:
// `php -S 127.0.0.1:<port> public/index.php`, PHP's built-in web server with the front controller
// as its router script, so every request runs public/index.php in a fresh PHP request. Before
// the server starts it boots the kernel once, which compiles the container and the routes into
// var/cache/prod, and runs the task's start-up step, boot_state($args, $cache), defined in the
// task's source file, which writes the task's state into cache.app. The server gets the PHP
// settings passed with --ini (on Windows the extensions php.ini would load, and OPcache) and the
// BENCH_* variables (task, arguments, shutdown file). A task's GET /shutdown creates the shutdown
// file after its response has been sent (kernel.terminate); the launcher then stops the server
// and exits with status 0. One server process answers one request at a time
// (no PHP_CLI_SERVER_WORKERS, which Windows does not have), which keeps every change atomic.
declare(strict_types=1);

require __DIR__ . '/vendor/autoload.php';
require __DIR__ . '/kernel.php';

$ini = [];
$positional = [];
foreach (array_slice($argv, 1) as $arg) {
    str_starts_with($arg, '--ini=') ? $ini[] = substr($arg, 6) : $positional[] = $arg;
}
$task = array_shift($positional);
$args = $positional;
$shutdown = __DIR__ . '/var/bench-shutdown';
@mkdir(__DIR__ . '/var/log', 0777, true);
@unlink($shutdown);

require __DIR__ . "/$task.php";
$kernel = new Kernel('prod', false);
$kernel->boot();
boot_state($args, $kernel->getContainer()->get('cache.app'));
$kernel->shutdown();

$command = [PHP_BINARY];
foreach ($ini as $setting) {
    array_push($command, '-d', $setting);
}
array_push($command, '-S', '127.0.0.1:' . $args[0], __DIR__ . '/public/index.php');
$env = getenv() + ['BENCH_TASK' => $task, 'BENCH_ARGS' => json_encode($args), 'BENCH_SHUTDOWN' => $shutdown];
$log = __DIR__ . '/var/log/server.log';
$null = PHP_OS_FAMILY === 'Windows' ? 'NUL' : '/dev/null';
$server = proc_open($command, [0 => ['file', $null, 'r'], 1 => ['file', $log, 'a'], 2 => ['file', $log, 'a']],
    $pipes, __DIR__ . '/public', $env);
if ($server === false) {
    exit(1);
}
while (proc_get_status($server)['running']) {
    if (is_file($shutdown)) {
        usleep(50_000);                         // let the server finish the request in progress
        proc_terminate($server);
        proc_close($server);
        exit(0);
    }
    usleep(10_000);
}
fwrite(STDERR, "the web server stopped by itself; see $log\n");
exit(1);
