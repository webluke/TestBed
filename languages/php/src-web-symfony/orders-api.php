<?php
// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up, written with the Symfony framework.
// Third-party variant: Symfony 7.4.26 (symfony/framework-bundle, Composer, MIT; 25 packages with
// its dependencies), served by PHP's built-in web server with Symfony's front controller.
//
// This file holds the task's controller, a Routes class with attribute routes (see http.php for
// how serve.php, kernel.php and public/index.php run it). PHP's built-in server runs every request
// in a fresh PHP request, so the orders cannot live in a variable: they live in cache.app,
// Symfony's filesystem cache pool (one item per order, one list of order ids per customer, the
// set of customer ids and the next id), which Routes gets in its constructor (autowired).
// boot_state() runs before the server starts: it loads the customer ids, replays the journal into
// arrays and writes them to the (cleared) pool. Routes take an {id} constrained to digits; a
// request no route takes (another path or method, a trailing "/", HEAD) is answered by
// not_found(), which the kernel's listeners call for those. Request bodies are read raw
// ($request->getContent()) and decoded with json_decode() into stdClass objects, as in the
// standard-library source, so "integer" means a JSON number without fraction or exponent.
// Responses and journal lines are PHP arrays encoded with JSON_UNESCAPED_SLASHES |
// JSON_UNESCAPED_UNICODE, with an explicit Content-Length (the built-in server does not add one).
// Each change appends its journal line (fopen 'ab', fwrite, fflush: the data reaches the OS, no
// fsync, then fclose) before the pool is updated and the response is sent.
//
// PHP notes: one server process answers one request at a time, so taking the next id, applying
// a change and appending the journal line never interleave: ids are dense and the journal order
// is the order of the changes. The limit query value is PHP's decoding ($request->query, read
// with all() because InputBag::get() throws on an array value); a repeated key keeps its last
// value.
declare(strict_types=1);

use Psr\Cache\CacheItemPoolInterface;
use Symfony\Component\EventDispatcher\EventDispatcherInterface;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpKernel\Attribute\AsController;
use Symfony\Component\HttpKernel\KernelEvents;
use Symfony\Component\Routing\Attribute\Route;

const SKU = '/\A[A-Z]{3}-[0-9]{4}\z/';
const STATUSES = ['new' => true, 'paid' => true, 'shipped' => true, 'cancelled' => true];
const TRANSITIONS = ['new>paid' => true, 'paid>shipped' => true, 'new>cancelled' => true];
const JSON_FLAGS = JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE;

/** Start-up (run by serve.php before the server starts): customer ids and the replayed journal into the cache. */
function boot_state(array $args, CacheItemPoolInterface $cache): void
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
    $cache->clear();
    put($cache, $entries);
}

/** Several cache items written in one commit, with no expiry. */
function put(CacheItemPoolInterface $cache, array $entries): void
{
    foreach ($entries as $key => $value) {
        $cache->saveDeferred($cache->getItem($key)->set($value));
    }
    $cache->commit();
}

function get(CacheItemPoolInterface $cache, string $key, mixed $default = null): mixed
{
    $item = $cache->getItem($key);
    return $item->isHit() ? $item->get() : $default;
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
    return new Response($json, $status, $headers + ['Content-Type' => 'application/json', 'Content-Length' => (string) strlen($json)]);
}

function error(int $status, string $code): Response
{
    return json_reply($status, json_encode(['error' => $code]));
}

function not_found(): Response
{
    return error(404, 'not_found');
}

#[AsController]
final class Routes
{
    public function __construct(private CacheItemPoolInterface $cache)
    {
    }

    #[Route('/orders', methods: ['POST'])]
    public function create(Request $request): Response
    {
        $req = json_decode($request->getContent());
        if (!$req instanceof stdClass || !is_int($req->customer_id ?? null) || !is_array($req->lines ?? null)) {
            return error(400, 'bad_request');
        }
        foreach ($req->lines as $line) {
            if (!$line instanceof stdClass || !is_string($line->sku ?? null) || !is_int($line->qty ?? null)) {
                return error(400, 'bad_request');
            }
        }
        if (!isset(get($this->cache, 'customers')[$req->customer_id])) {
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
        $id = get($this->cache, 'next_id');
        $order = ['id' => $id, 'customer_id' => $req->customer_id, 'status' => 'new', 'lines' => $lines, 'total_qty' => $total];
        journal(['op' => 'create', 'order' => $order]);
        $mine = get($this->cache, "orders.of.{$req->customer_id}", []);
        $mine[] = $id;
        put($this->cache, ["order.$id" => $order, "orders.of.{$req->customer_id}" => $mine, 'next_id' => $id + 1]);
        return json_reply(201, json_encode($order, JSON_FLAGS), ['Location' => "/orders/$id"]);
    }

    #[Route('/orders/{id}', requirements: ['id' => '[0-9]{1,18}'], methods: ['GET'])]
    public function show(string $id): Response
    {
        $order = get($this->cache, 'order.' . (int) $id);
        return $order === null ? not_found() : json_reply(200, json_encode($order, JSON_FLAGS));
    }

    #[Route('/orders/{id}', requirements: ['id' => '[0-9]{1,18}'], methods: ['PATCH'])]
    public function status(Request $request, string $id): Response
    {
        $id = (int) $id;
        $order = get($this->cache, "order.$id");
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
        put($this->cache, ["order.$id" => $order]);
        return json_reply(200, json_encode($order, JSON_FLAGS));
    }

    #[Route('/customers/{id}/orders', requirements: ['id' => '[0-9]{1,18}'], methods: ['GET'])]
    public function ofCustomer(Request $request, string $id): Response
    {
        $cid = (int) $id;
        if (!isset(get($this->cache, 'customers')[$cid])) {
            return not_found();
        }
        $limit = $request->query->all()['limit'] ?? '10';
        if (!is_string($limit) || !preg_match('/\A[0-9]{1,3}\z/', $limit) || (int) $limit < 1 || (int) $limit > 100) {
            return error(400, 'bad_request');
        }
        $ids = array_reverse(array_slice(get($this->cache, "orders.of.$cid", []), -(int) $limit));
        $list = [];
        foreach ($this->cache->getItems(array_map(fn (int $o): string => "order.$o", $ids)) as $item) {
            $list[] = $item->get();
        }
        return json_reply(200, json_encode(['customer_id' => $cid, 'orders' => $list], JSON_FLAGS));
    }

    #[Route('/shutdown', methods: ['GET'])]
    public function shutdown(EventDispatcherInterface $events): Response
    {
        $events->addListener(KernelEvents::TERMINATE, fn () => touch(getenv('BENCH_SHUTDOWN')));
        return new Response('bye', 200, ['Content-Type' => 'text/plain', 'Content-Length' => '3']);
    }
}
