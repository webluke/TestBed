<?php
// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up, written with the Laravel framework.
// Third-party variant: Laravel 13.46.0 (laravel/framework, Composer, MIT; 75 packages with its
// dependencies), served by PHP's built-in web server as `php artisan serve` does.
//
// This file is the application's route file (see http.php for how bench:serve and
// bootstrap/app.php run it). PHP's built-in server runs every request in a fresh PHP request, so
// the orders cannot live in a variable: they live in Laravel's cache (the file store): one entry
// per order, one list of order ids per customer, the set of customer ids and the next id.
// boot_state() runs before the server starts: it loads the customer ids, replays the journal into
// arrays and writes them to the (emptied) cache. Routes are closures with {id} constrained to
// digits; a request no route takes (another path or method, a trailing "/", HEAD) is answered by
// not_found(), which bootstrap/app.php calls for those. Request bodies are read raw
// ($request->getContent()) and decoded with json_decode() into stdClass objects, as in the
// standard-library source, so "integer" means a JSON number without fraction or exponent.
// Responses and journal lines are PHP arrays encoded with JSON_UNESCAPED_SLASHES |
// JSON_UNESCAPED_UNICODE, with an explicit Content-Length (the built-in server does not add one).
// Each change appends its journal line (fopen 'ab', fwrite, fflush: the data reaches the OS, no
// fsync, then fclose) before the cache is updated and the response is sent.
//
// PHP notes: one server process answers one request at a time, so taking the next id, applying
// a change and appending the journal line never interleave: ids are dense and the journal order
// is the order of the changes. The limit query value is PHP's decoding ($request->query()); a
// repeated key keeps its last value.
declare(strict_types=1);

use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Route;

const SKU = '/\A[A-Z]{3}-[0-9]{4}\z/';
const STATUSES = ['new' => true, 'paid' => true, 'shipped' => true, 'cancelled' => true];
const TRANSITIONS = ['new>paid' => true, 'paid>shipped' => true, 'new>cancelled' => true];
const JSON_FLAGS = JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE;

/** Start-up (run by bench:serve before the server starts): customer ids and the replayed journal into the cache. */
function boot_state(array $args): void
{
    $customers = [];
    foreach (json_decode(file_get_contents($args[1]), true, 512, JSON_THROW_ON_ERROR)['customers'] as $c) {
        $customers[$c['id']] = true;
    }
    $orders = [];
    $byCustomer = [];
    $nextId = 1;
    if (is_file($args[2])) {
        $lines = explode("\n", file_get_contents($args[2]));
        array_pop($lines);                      // a last line without "\n" is ignored
        foreach ($lines as $line) {
            $entry = json_decode($line, true);
            if ($entry['op'] === 'create') {
                $order = $entry['order'];
                $orders[$order['id']] = $order;
                $byCustomer[$order['customer_id']][] = $order['id'];
                $nextId = max($nextId, $order['id'] + 1);
            } else {
                $orders[$entry['id']]['status'] = $entry['status'];
            }
        }
    }
    $entries = ['customers' => $customers, 'next_id' => $nextId];
    foreach ($orders as $id => $order) {
        $entries["order.$id"] = $order;
    }
    foreach ($byCustomer as $cid => $ids) {
        $entries["orders.of.$cid"] = $ids;
    }
    Cache::flush();
    Cache::putMany($entries);                   // no expiry
}

function journal(array $entry): void
{
    $f = fopen(json_decode(getenv('BENCH_ARGS'), true)[2], 'ab');
    fwrite($f, json_encode($entry, JSON_FLAGS) . "\n");
    fflush($f);
    fclose($f);
}

function json_reply(int $status, string $json, array $headers = []): Response
{
    return response($json, $status, $headers + ['Content-Type' => 'application/json', 'Content-Length' => (string) strlen($json)]);
}

function error(int $status, string $code): Response
{
    return json_reply($status, json_encode(['error' => $code]));
}

function not_found(): Response
{
    return error(404, 'not_found');
}

Route::post('/orders', function (Request $request): Response {
    $req = json_decode($request->getContent());
    if (!$req instanceof stdClass || !is_int($req->customer_id ?? null) || !is_array($req->lines ?? null)) {
        return error(400, 'bad_request');
    }
    foreach ($req->lines as $line) {
        if (!$line instanceof stdClass || !is_string($line->sku ?? null) || !is_int($line->qty ?? null)) {
            return error(400, 'bad_request');
        }
    }
    if (!isset(Cache::get('customers')[$req->customer_id])) {
        return error(422, 'unknown_customer');
    }
    $n = count($req->lines);
    if ($n < 1 || $n > 50) {
        return error(422, 'invalid_lines');
    }
    $lines = [];
    $total = 0;
    foreach ($req->lines as $line) {
        if (!preg_match(SKU, $line->sku)) {
            return error(422, 'invalid_sku');
        }
        if ($line->qty < 1 || $line->qty > 999) {
            return error(422, 'invalid_qty');
        }
        $lines[] = ['sku' => $line->sku, 'qty' => $line->qty];
        $total += $line->qty;
    }
    $id = Cache::get('next_id');
    $order = ['id' => $id, 'customer_id' => $req->customer_id, 'status' => 'new', 'lines' => $lines, 'total_qty' => $total];
    journal(['op' => 'create', 'order' => $order]);
    $mine = Cache::get("orders.of.{$req->customer_id}", []);
    $mine[] = $id;
    Cache::putMany(["order.$id" => $order, "orders.of.{$req->customer_id}" => $mine, 'next_id' => $id + 1]);
    return json_reply(201, json_encode($order, JSON_FLAGS), ['Location' => "/orders/$id"]);
});

Route::get('/orders/{id}', function (string $id): Response {
    $order = Cache::get('order.' . (int) $id);
    return $order === null ? not_found() : json_reply(200, json_encode($order, JSON_FLAGS));
})->where('id', '[0-9]{1,18}');

Route::patch('/orders/{id}', function (Request $request, string $id): Response {
    $id = (int) $id;
    $order = Cache::get("order.$id");
    if ($order === null) {
        return not_found();
    }
    $req = json_decode($request->getContent());
    $status = $req instanceof stdClass ? ($req->status ?? null) : null;
    if (!is_string($status) || !isset(STATUSES[$status])) {
        return error(400, 'bad_request');
    }
    if (!isset(TRANSITIONS[$order['status'] . '>' . $status])) {
        return error(409, 'invalid_transition');
    }
    $order['status'] = $status;
    journal(['op' => 'status', 'id' => $id, 'status' => $status]);
    Cache::forever("order.$id", $order);
    return json_reply(200, json_encode($order, JSON_FLAGS));
})->where('id', '[0-9]{1,18}');

Route::get('/customers/{id}/orders', function (Request $request, string $id): Response {
    $cid = (int) $id;
    if (!isset(Cache::get('customers')[$cid])) {
        return not_found();
    }
    $limit = $request->query('limit', '10');
    if (!is_string($limit) || !preg_match('/\A[0-9]{1,3}\z/', $limit) || (int) $limit < 1 || (int) $limit > 100) {
        return error(400, 'bad_request');
    }
    $ids = array_reverse(array_slice(Cache::get("orders.of.$cid", []), -(int) $limit));
    $list = array_values(Cache::many(array_map(fn (int $o): string => "order.$o", $ids)));
    return json_reply(200, json_encode(['customer_id' => $cid, 'orders' => $list], JSON_FLAGS));
})->where('id', '[0-9]{1,18}');

Route::get('/shutdown', function (): Response {
    app()->terminating(fn () => touch(getenv('BENCH_SHUTDOWN')));
    return response('bye', 200, ['Content-Type' => 'text/plain', 'Content-Length' => '3']);
});
