<?php
// Task: http - minimal HTTP server, written with the Symfony framework.
// Third-party variant: Symfony 7.4.26 (symfony/framework-bundle, Composer, MIT; 25 packages with
// its dependencies), served by PHP's built-in web server with Symfony's front controller.
//
// This file holds the task's controller: a Routes class with attribute routes (#[Route]), which
// the kernel (kernel.php) registers as an autowired service and imports as its routes. serve.php
// boots the kernel once and starts php -S with public/index.php as the router script, so each
// request runs Symfony's HttpKernel in a fresh PHP request (OPcache keeps the compiled framework
// code, and var/cache/prod the compiled container and routes, between requests). /json builds the
// array and encodes it with json_encode, which writes no spaces, so the body is the exact byte
// sequence of the spec. Responses set Content-Length themselves: PHP's built-in server would
// otherwise end them by closing the connection, without the header the contract asks for.
// GET /shutdown answers "bye" and, from a kernel.terminate listener (after the response has been
// sent), creates the file that tells serve.php to stop the server and exit with 0.
//
// PHP notes: there is no state, so boot_state() stores nothing (see biz-web and orders-api). A
// request no route takes (another path or method) is answered by not_found(), which the kernel's
// exception listener calls for Symfony's 404 and 405.
declare(strict_types=1);

use Psr\Cache\CacheItemPoolInterface;
use Symfony\Component\EventDispatcher\EventDispatcherInterface;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpKernel\Attribute\AsController;
use Symfony\Component\HttpKernel\KernelEvents;
use Symfony\Component\Routing\Attribute\Route;

/** A response with an explicit Content-Length (the built-in server does not add one). */
function reply(string $body, int $status, string $type): Response
{
    return new Response($body, $status, ['Content-Type' => $type, 'Content-Length' => (string) strlen($body)]);
}

function not_found(): Response
{
    return reply('Not Found', 404, 'text/plain');
}

function boot_state(array $args, CacheItemPoolInterface $cache): void
{
}

#[AsController]
final class Routes
{
    #[Route('/', methods: ['GET'])]
    public function hello(): Response
    {
        return reply('Hello, World!', 200, 'text/plain');
    }

    #[Route('/json', methods: ['GET'])]
    public function json(Request $request): Response
    {
        $n = (int) ($request->query->all()['n'] ?? '0');
        $items = [];
        $sum = 0;
        for ($i = 0; $i < $n; $i++) {
            $items[] = ['id' => $i, 'sq' => $i * $i];
            $sum += $i * $i;
        }
        return reply(json_encode(['n' => $n, 'sum' => $sum, 'items' => $items], JSON_THROW_ON_ERROR), 200, 'application/json');
    }

    #[Route('/shutdown', methods: ['GET'])]
    public function shutdown(EventDispatcherInterface $events): Response
    {
        $events->addListener(KernelEvents::TERMINATE, fn () => touch(getenv('BENCH_SHUTDOWN')));
        return reply('bye', 200, 'text/plain');
    }
}
