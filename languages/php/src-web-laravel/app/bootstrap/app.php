<?php
// The application, configured as in the laravel/laravel skeleton (Laravel 11+ style), with three
// changes for the benchmark:
//   - the routes are the task's source file, {out}/<task>.php, named by BENCH_TASK (set by the
//     bench:serve launcher for the web server it starts), registered without the "web" middleware
//     group: the tasks have no sessions, cookies or CSRF tokens (the drivers post plain forms);
//   - TrimStrings and ConvertEmptyStringsToNull are removed from the global middleware, because
//     biz-web must store form values unchanged (no trimming, "" stays "");
//   - there is no config/ folder: Laravel's built-in defaults apply, with .env choosing the file
//     cache store (the state the tasks keep between requests, see the task sources);
//   - the contracts' 404s: a request that no route takes is answered by the route file's
//     not_found() (text/plain "Not Found" or orders-api's JSON error). Laravel's router alone
//     would answer 405 for a known path with another method, ignore a trailing "/", and answer
//     HEAD with the GET route; ExactPaths turns those into 404 as the contracts ask.

use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;
use Illuminate\Foundation\Http\Middleware\ConvertEmptyStringsToNull;
use Illuminate\Foundation\Http\Middleware\TrimStrings;
use Illuminate\Http\Request;
use Symfony\Component\HttpKernel\Exception\MethodNotAllowedHttpException;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;

/** Exact paths only: no trailing "/" (Laravel's router trims it) and no HEAD (GET routes take it). */
final class ExactPaths
{
    public function handle(Request $request, Closure $next): mixed
    {
        $path = $request->getPathInfo();
        if ($request->getMethod() === 'HEAD' || ($path !== '/' && str_ends_with($path, '/'))) {
            throw new NotFoundHttpException();
        }
        return $next($request);
    }
}

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        using: function (): void {
            $task = getenv('BENCH_TASK');
            if ($task !== false) {
                require base_path("$task.php");
            }
        },
        commands: __DIR__ . '/../routes/console.php',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        $middleware->remove([TrimStrings::class, ConvertEmptyStringsToNull::class]);
        $middleware->prepend(ExactPaths::class);
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        $exceptions->render(fn (NotFoundHttpException $e) => not_found());
        $exceptions->render(fn (MethodNotAllowedHttpException $e) => not_found());
    })
    ->create();
