<?php
// Task: http - minimal HTTP server, written with the Laravel framework.
// Third-party variant: Laravel 13.46.0 (laravel/framework, Composer, MIT; 75 packages with its
// dependencies), served by PHP's built-in web server as `php artisan serve` does.
//
// This file is the application's route file: bootstrap/app.php loads it (without the "web"
// middleware group) in every request, and the bench:serve command (routes/console.php) starts
// php -S with Laravel's server.php router. Each request runs Laravel's HTTP kernel in a fresh PHP
// request (OPcache keeps the compiled framework code between requests). Routes are closures;
// /json builds the array and encodes it with json_encode, which writes no spaces, so the body is
// the exact byte sequence of the spec. Responses set Content-Length themselves: PHP's built-in
// server would otherwise end them by closing the connection, without the header the contract
// asks for. GET /shutdown answers "bye" and, from a terminating callback (after the response has
// been sent), creates the file that tells bench:serve to stop the server and exit with 0.
//
// PHP notes: there is no state, so nothing is stored between requests (see biz-web and
// orders-api for that). A request no route takes (another path or method) is answered by
// not_found(), which bootstrap/app.php calls for Laravel's 404 and 405.
declare(strict_types=1);

use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Route;

/** A response with an explicit Content-Length (the built-in server does not add one). */
function reply(string $body, int $status, string $type): Response
{
    return response($body, $status, ['Content-Type' => $type, 'Content-Length' => (string) strlen($body)]);
}

Route::get('/', fn (): Response => reply('Hello, World!', 200, 'text/plain'));

Route::get('/json', function (Request $request): Response {
    $n = (int) $request->query('n', '0');
    $items = [];
    $sum = 0;
    for ($i = 0; $i < $n; $i++) {
        $items[] = ['id' => $i, 'sq' => $i * $i];
        $sum += $i * $i;
    }
    return reply(json_encode(['n' => $n, 'sum' => $sum, 'items' => $items], JSON_THROW_ON_ERROR), 200, 'application/json');
});

Route::get('/shutdown', function (): Response {
    app()->terminating(fn () => touch(getenv('BENCH_SHUTDOWN')));
    return reply('bye', 200, 'text/plain');
});

function not_found(): Response
{
    return reply('Not Found', 404, 'text/plain');
}
