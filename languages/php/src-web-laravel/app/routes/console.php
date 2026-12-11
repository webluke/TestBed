<?php
// bench:serve, the launcher of the benchmark's Laravel variant.
//
//   php artisan bench:serve <task> <task args...> [--ini=<php setting>...]
//
// It does what `php artisan serve` does: start PHP's built-in web server (php -S) on the port with
// Laravel's server.php router and public/ as the document root, so every request runs
// public/index.php in a fresh PHP request, and keep running while the server runs. Three
// differences, all needed by the harness:
//   1. Before the server starts it runs the task's start-up step, boot_state($args), defined in the
//      task's source file (load the customers file, replay the orders journal) and stored in
//      Laravel's cache, which is where the tasks keep their state between requests.
//   2. The server gets the PHP settings passed with --ini (on Windows the extensions that php.ini
//      would load, and OPcache) and the BENCH_* variables (task, arguments, shutdown file).
//      `artisan serve` would pass the parent's environment through only partly and no settings.
//   3. A task's GET /shutdown creates the shutdown file after its response has been sent; the
//      launcher then stops the server and exits with status 0. php -S itself has no way to stop.
// The server's request log goes to storage/logs/server.log. No PHP_CLI_SERVER_WORKERS: one server
// process answers one request at a time, as `artisan serve` does by default (and always on
// Windows), which also keeps every state change atomic.

use Illuminate\Support\Facades\Artisan;

Artisan::command('bench:serve {task} {args*} {--ini=*}', function (string $task, array $args): int {
    $shutdown = storage_path('framework/bench-shutdown');
    @unlink($shutdown);

    require base_path("$task.php");           // routes (unused in this process) and boot_state()
    if (function_exists('boot_state')) {
        boot_state($args);
    }

    $command = [PHP_BINARY];
    foreach ($this->option('ini') as $setting) {
        array_push($command, '-d', $setting);
    }
    array_push($command, '-S', '127.0.0.1:' . $args[0],
        base_path('vendor/laravel/framework/src/Illuminate/Foundation/resources/server.php'));
    $env = getenv() + ['BENCH_TASK' => $task, 'BENCH_ARGS' => json_encode($args), 'BENCH_SHUTDOWN' => $shutdown];
    $log = storage_path('logs/server.log');
    $null = PHP_OS_FAMILY === 'Windows' ? 'NUL' : '/dev/null';
    $server = proc_open($command, [0 => ['file', $null, 'r'], 1 => ['file', $log, 'a'], 2 => ['file', $log, 'a']],
        $pipes, public_path(), $env);
    if ($server === false) {
        return 1;
    }
    while (proc_get_status($server)['running']) {
        if (is_file($shutdown)) {
            usleep(50_000);                     // let the server finish the request in progress
            proc_terminate($server);
            proc_close($server);
            return 0;
        }
        usleep(10_000);
    }
    fwrite(STDERR, "the web server stopped by itself; see $log\n");
    return 1;
});
