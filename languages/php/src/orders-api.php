<?php
// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up.
//
// HTTP: PHP has no embeddable HTTP server API, and `php -S` runs a fresh copy of the script per
// request, so the orders kept in memory would not survive between requests. As in the http task
// this is a small HTTP/1.1 server on core streams (stream_socket_server / stream_socket_accept),
// one connection at a time: request line, headers, Content-Length body, one response with
// Content-Length and "Connection: close". Serving one request at a time also makes every change
// atomic: taking the next id, applying the change and appending the journal line can never
// interleave, so ids are dense and the journal order is the order of the changes.
//
// JSON: ext/json. json_decode() without the assoc flag gives stdClass objects, which keeps JSON
// objects and arrays apart; it returns an int only for numbers written without a fraction or
// exponent (2.0 and 2e0 become floats), which is exactly the contract's "integer". Responses and
// journal lines are built from PHP arrays, whose key order is the insertion order, encoded with
// JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE. Each journal line is written with fwrite() and
// fflush() (the data reaches the OS; no fsync) before the response is sent.
declare(strict_types=1);

const SKU = '/\A[A-Z]{3}-[0-9]{4}\z/';
const STATUSES = ['new' => true, 'paid' => true, 'shipped' => true, 'cancelled' => true];
const TRANSITIONS = ['new>paid' => true, 'paid>shipped' => true, 'new>cancelled' => true];
const REASONS = [200 => 'OK', 201 => 'Created', 400 => 'Bad Request', 404 => 'Not Found', 409 => 'Conflict',
    422 => 'Unprocessable Content'];
const JSON_FLAGS = JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE;

final class Orders
{
    /** @var array<int, true> */
    private array $customerIds = [];
    /** @var array<int, array> id => order (keys in contract field order) */
    private array $orders = [];
    /** @var array<int, list<int>> customer id => order ids, ascending */
    private array $byCustomer = [];
    private int $nextId = 1;
    /** @var resource */
    private $journal;

    public function __construct(string $customersPath, string $journalPath)
    {
        foreach (json_decode(file_get_contents($customersPath), true)['customers'] as $c) {
            $this->customerIds[$c['id']] = true;
        }
        if (is_file($journalPath)) {
            $lines = explode("\n", file_get_contents($journalPath));
            array_pop($lines);                  // a last line without "\n" is ignored
            foreach ($lines as $line) {
                $entry = json_decode($line, true);
                if ($entry['op'] === 'create') {
                    $this->applyCreate($entry['order']);
                } else {
                    $this->orders[$entry['id']]['status'] = $entry['status'];
                }
            }
        }
        $this->journal = fopen($journalPath, 'ab');
    }

    private function applyCreate(array $order): void
    {
        $this->orders[$order['id']] = $order;
        $this->byCustomer[$order['customer_id']][] = $order['id'];
        $this->nextId = max($this->nextId, $order['id'] + 1);
    }

    private function writeJournal(array $entry): void
    {
        fwrite($this->journal, json_encode($entry, JSON_FLAGS) . "\n");
        fflush($this->journal);
    }

    /** @return array{int, string, ?string} status, JSON body, Location */
    private static function error(int $status, string $code): array
    {
        return [$status, json_encode(['error' => $code]), null];
    }

    private function create(string $body): array
    {
        $req = json_decode($body);
        if (!$req instanceof stdClass || !is_int($req->customer_id ?? null) || !is_array($req->lines ?? null)) {
            return self::error(400, 'bad_request');
        }
        foreach ($req->lines as $line) {
            if (!$line instanceof stdClass || !is_string($line->sku ?? null) || !is_int($line->qty ?? null)) {
                return self::error(400, 'bad_request');
            }
        }
        if (!isset($this->customerIds[$req->customer_id])) {
            return self::error(422, 'unknown_customer');
        }
        $n = count($req->lines);
        if ($n < 1 || $n > 50) {
            return self::error(422, 'invalid_lines');
        }
        $lines = [];
        $total = 0;
        foreach ($req->lines as $line) {
            if (!preg_match(SKU, $line->sku)) {
                return self::error(422, 'invalid_sku');
            }
            if ($line->qty < 1 || $line->qty > 999) {
                return self::error(422, 'invalid_qty');
            }
            $lines[] = ['sku' => $line->sku, 'qty' => $line->qty];
            $total += $line->qty;
        }
        $order = ['id' => $this->nextId, 'customer_id' => $req->customer_id, 'status' => 'new', 'lines' => $lines, 'total_qty' => $total];
        $this->applyCreate($order);
        $this->writeJournal(['op' => 'create', 'order' => $order]);
        return [201, json_encode($order, JSON_FLAGS), "/orders/{$order['id']}"];
    }

    private function patch(int $id, string $body): array
    {
        if (!isset($this->orders[$id])) {
            return self::error(404, 'not_found');
        }
        $req = json_decode($body);
        $status = $req instanceof stdClass ? ($req->status ?? null) : null;
        if (!is_string($status) || !isset(STATUSES[$status])) {
            return self::error(400, 'bad_request');
        }
        if (!isset(TRANSITIONS[$this->orders[$id]['status'] . '>' . $status])) {
            return self::error(409, 'invalid_transition');
        }
        $this->orders[$id]['status'] = $status;
        $this->writeJournal(['op' => 'status', 'id' => $id, 'status' => $status]);
        return [200, json_encode($this->orders[$id], JSON_FLAGS), null];
    }

    private function customerOrders(int $cid, string $query): array
    {
        if (!isset($this->customerIds[$cid])) {
            return self::error(404, 'not_found');
        }
        $limit = '10';
        foreach (explode('&', $query) as $pair) {   // a repeated key keeps its last value
            $kv = explode('=', $pair, 2);
            if (urldecode($kv[0]) === 'limit') {
                $limit = urldecode($kv[1] ?? '');
            }
        }
        if (!preg_match('/\A[0-9]{1,3}\z/', $limit) || (int) $limit < 1 || (int) $limit > 100) {
            return self::error(400, 'bad_request');
        }
        $ids = array_reverse(array_slice($this->byCustomer[$cid] ?? [], -(int) $limit));
        $list = array_map(fn (int $id): array => $this->orders[$id], $ids);
        return [200, json_encode(['customer_id' => $cid, 'orders' => $list], JSON_FLAGS), null];
    }

    /** @return array{int, string, ?string} status, JSON body, Location */
    public function handle(string $method, string $target, string $body): array
    {
        $q = strpos($target, '?');
        $path = $q === false ? $target : substr($target, 0, $q);
        $query = $q === false ? '' : substr($target, $q + 1);
        $segs = explode('/', $path);
        $id = count($segs) >= 3 && preg_match('/\A[0-9]{1,18}\z/', $segs[2]) ? (int) $segs[2] : null;
        if ($method === 'POST' && $path === '/orders') {
            return $this->create($body);
        }
        if ($id !== null && count($segs) === 3 && $segs[1] === 'orders') {
            if ($method === 'GET') {
                return isset($this->orders[$id]) ? [200, json_encode($this->orders[$id], JSON_FLAGS), null] : self::error(404, 'not_found');
            }
            if ($method === 'PATCH') {
                return $this->patch($id, $body);
            }
        }
        if ($method === 'GET' && count($segs) === 4 && $segs[1] === 'customers' && $segs[3] === 'orders') {
            return $id === null ? self::error(404, 'not_found') : $this->customerOrders($id, $query);
        }
        return self::error(404, 'not_found'); // anything else, including other methods (body already read)
    }
}

/** Writes all of $data (fwrite() on a socket may write only part of it). */
function write_all($conn, string $data): void
{
    while ($data !== '') {
        $n = fwrite($conn, $data);
        if ($n === false || $n === 0) {
            return; // the client has gone away
        }
        $data = substr($data, $n);
    }
}

function main(int $port, string $customersPath, string $journalPath): void
{
    $app = new Orders($customersPath, $journalPath);
    $ctx = stream_context_create(['socket' => ['backlog' => 128]]);
    $server = stream_socket_server("tcp://127.0.0.1:$port", $errno, $errstr, STREAM_SERVER_BIND | STREAM_SERVER_LISTEN, $ctx);
    if ($server === false) {
        fwrite(STDERR, "listen failed: $errstr ($errno)\n");
        exit(1);
    }
    while (true) {
        $conn = @stream_socket_accept($server, -1);
        if ($conn === false) {
            continue;
        }
        stream_set_timeout($conn, 10);
        // Request line ("POST /orders HTTP/1.1"), headers up to the empty line, then the body.
        $parts = explode(' ', trim((string) fgets($conn)));
        $length = 0;
        while (($line = fgets($conn)) !== false && ($line = rtrim($line, "\r\n")) !== '') {
            [$name, $value] = array_pad(explode(':', $line, 2), 2, '');
            if (strcasecmp(trim($name), 'Content-Length') === 0) {
                $length = (int) trim($value);
            }
        }
        $body = $length > 0 ? (string) stream_get_contents($conn, $length) : '';
        $method = $parts[0];
        $target = $parts[1] ?? '/';
        if ($method === 'GET' && explode('?', $target, 2)[0] === '/shutdown') {
            write_all($conn, "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 3\r\nConnection: close\r\n\r\nbye");
            fclose($conn);
            break;
        }
        [$status, $text, $location] = $app->handle($method, $target, $body);
        $head = "HTTP/1.1 $status " . REASONS[$status] . "\r\nContent-Type: application/json\r\n";
        if ($location !== null) {
            $head .= "Location: $location\r\n";
        }
        $head .= 'Content-Length: ' . strlen($text) . "\r\nConnection: close\r\n\r\n";
        write_all($conn, $head . $text);
        fclose($conn);
    }
    fclose($server);
}

main((int) $argv[1], $argv[2], $argv[3]);
