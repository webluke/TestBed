<?php
// Task: http - minimal HTTP/1.1 server on core PHP streams.
//
// PHP's standard library has no embeddable HTTP server API (the built-in `php -S` server is a
// development tool that runs a script per request, not a library), so this uses raw TCP via
// stream_socket_server() / stream_socket_accept(), which are part of core streams and need no
// extension (ext/sockets is not required). One thread serves connections sequentially: read
// the request line, skip the headers, write one response with Content-Length, close.
declare(strict_types=1);

function json_body(int $n): string
{
    $items = [];
    $sum = 0;
    for ($i = 0; $i < $n; $i++) {
        $sq = $i * $i;
        $items[] = "{\"id\":$i,\"sq\":$sq}";
        $sum += $sq;
    }
    return "{\"n\":$n,\"sum\":$sum,\"items\":[" . implode(',', $items) . ']}';
}

/** @return array{int, string, string, bool} status, content type, body, shutdown? */
function route(string $target): array
{
    $path = parse_url($target, PHP_URL_PATH) ?? '';
    switch ($path) {
        case '/':
            return [200, 'text/plain', 'Hello, World!', false];
        case '/json':
            parse_str((string) parse_url($target, PHP_URL_QUERY), $query);
            $n = isset($query['n']) && is_string($query['n']) ? (int) $query['n'] : 0;
            return [200, 'application/json', json_body($n), false];
        case '/shutdown':
            return [200, 'text/plain', 'bye', true];
        default:
            return [404, 'text/plain', 'Not Found', false];
    }
}

function main(int $port): void
{
    $ctx = stream_context_create(['socket' => ['backlog' => 128]]);
    $server = stream_socket_server("tcp://127.0.0.1:$port", $errno, $errstr,
        STREAM_SERVER_BIND | STREAM_SERVER_LISTEN, $ctx);
    if ($server === false) {
        fwrite(STDERR, "listen failed: $errstr ($errno)\n");
        exit(1);
    }
    $reasons = [200 => 'OK', 404 => 'Not Found'];

    $running = true;
    while ($running) {
        $conn = @stream_socket_accept($server, -1);
        if ($conn === false) {
            continue;
        }
        // Request line, e.g. "GET /json?n=10 HTTP/1.1"; then headers up to the blank line.
        $requestLine = fgets($conn);
        while (($line = fgets($conn)) !== false && rtrim($line, "\r\n") !== '') {
        }
        $parts = explode(' ', trim((string) $requestLine));
        [$status, $type, $body, $stop] = route($parts[1] ?? '/');

        fwrite($conn, "HTTP/1.1 $status {$reasons[$status]}\r\n"
            . "Content-Type: $type\r\n"
            . 'Content-Length: ' . strlen($body) . "\r\n"
            . "Connection: close\r\n\r\n"
            . $body);
        fclose($conn);
        $running = !$stop;
    }
    fclose($server);
}

main((int) $argv[1]);
