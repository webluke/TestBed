<?php
// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// urlencoded posts, 303 after a save, 422 with errors).
//
// HTTP: PHP's built-in web server (`php -S`) runs a fresh copy of the script for every request,
// so the edits the app keeps in memory would be lost between requests (it would need a file or
// a database); and PHP has no embeddable HTTP server API. So, as in the http task, this is a
// small HTTP/1.1 server on core streams: stream_socket_server() / stream_socket_accept(),
// one connection at a time (the spec allows that): read the request line, the headers and a
// Content-Length body, answer with Content-Length and "Connection: close", close.
//
// The app: customers from json_decode() of the file, kept in an array by id; templates are
// heredoc strings with htmlspecialchars(ENT_QUOTES) for every value. Query strings and form
// bodies are decoded by hand as browsers encode them (pairs on "&", key/value on the first "=",
// urldecode() turns "+" into a space and %XX into a byte); a repeated key keeps its last value.
// parse_str() is not used because it rewrites keys ("a.b" -> "a_b", "a[]" -> arrays).
//
// PHP notes: strings are UTF-8 bytes; a name's length in code points is the number of bytes
// that are not UTF-8 continuation bytes (mbstring is not loaded by default on Windows).
declare(strict_types=1);

const PAGE_SIZE = 50;
const MESSAGES = [
    'name' => 'Name must be 1 to 100 characters.',
    'email' => 'Email must look like name@example.com.',
    'credit_limit' => 'Credit limit must be a whole number from 0 to 1000000.',
];
const REASONS = [200 => 'OK', 303 => 'See Other', 404 => 'Not Found', 422 => 'Unprocessable Content'];

function h(string $s): string
{
    return htmlspecialchars($s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

/** @return array<string, string> a query string or form body; a repeated key keeps its last value */
function decode_pairs(string $text): array
{
    $out = [];
    foreach (explode('&', $text) as $pair) {
        if ($pair === '') {
            continue;
        }
        $kv = explode('=', $pair, 2);
        $out[urldecode($kv[0])] = urldecode($kv[1] ?? '');
    }
    return $out;
}

/** @return list<string> the failing fields in order (the shared biz-desktop / biz-web rules) */
function validate(array $v): array
{
    $errors = [];
    $len = preg_match_all('/[^\x80-\xBF]/', $v['name']);   // code points
    if ($len < 1 || $len > 100) {
        $errors[] = 'name';
    }
    $email = $v['email'];
    $at = strpos($email, '@');
    $domain = $at === false ? '' : substr($email, $at + 1);
    if (substr_count($email, '@') !== 1 || $at < 1 || strlen($domain) < 3 || !str_contains(substr($domain, 1, -1), '.')) {
        $errors[] = 'email';
    }
    if (!preg_match('/\A[0-9]{1,7}\z/', $v['credit_limit']) || (int) $v['credit_limit'] > 1000000) {
        $errors[] = 'credit_limit';
    }
    return $errors;
}

final class App
{
    /** @var array<int, array> id => record */
    private array $customers = [];
    private int $pages;

    public function __construct(string $path)
    {
        foreach (json_decode(file_get_contents($path), true)['customers'] as $c) {
            $this->customers[$c['id']] = $c;
        }
        ksort($this->customers);
        $this->pages = intdiv(count($this->customers) + PAGE_SIZE - 1, PAGE_SIZE);
    }

    private function listPage(int $page): string
    {
        $rows = [];
        foreach (array_slice($this->customers, ($page - 1) * PAGE_SIZE, PAGE_SIZE) as $c) {
            $rows[] = "<tr data-id=\"{$c['id']}\"><td data-field=\"name\">" . h($c['name']) . '</td>'
                . '<td data-field="email">' . h($c['email']) . '</td>'
                . "<td data-field=\"credit_limit\">{$c['credit_limit']}</td>"
                . '<td data-field="active">' . ($c['active'] ? 'yes' : 'no') . '</td>'
                . "<td><a href=\"/customers/{$c['id']}/edit\">Edit</a></td></tr>";
        }
        $nav = [];
        if ($page > 1) {
            $nav[] = '<a href="/?page=' . ($page - 1) . '">Previous</a>';
        }
        if ($page < $this->pages) {
            $nav[] = '<a href="/?page=' . ($page + 1) . '">Next</a>';
        }
        $total = count($this->customers);
        $body = implode("\n", $rows);
        $navText = implode(' ', $nav);
        return <<<HTML
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><title>Customers</title></head><body>
            <h1>Customers</h1>
            <table data-page="$page" data-pages="{$this->pages}" data-total="$total">
            <tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
            $body
            </table>
            <p>$navText</p>
            </body></html>

            HTML;
    }

    /** $v holds the six form values: credit_limit as text, active as a bool. */
    private function editPage(int $id, array $v, bool $saved = false, array $errors = []): string
    {
        $notice = $saved ? "<p data-saved=\"1\">Saved</p>\n" : '';
        if ($errors) {
            $items = implode("\n", array_map(fn (string $f): string => "<li data-error=\"$f\">" . MESSAGES[$f] . '</li>', $errors));
            $notice .= '<ul data-errors="' . count($errors) . "\">\n$items\n</ul>\n";
        }
        [$name, $email, $phone, $limit, $notes] = array_map('h', [$v['name'], $v['email'], $v['phone'], $v['credit_limit'], $v['notes']]);
        $checked = $v['active'] ? ' checked' : '';
        return <<<HTML
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><title>Edit customer $id</title></head><body>
            <h1>Customer $id</h1>
            $notice<form method="post" action="/customers/$id">
            <label>Name <input type="text" name="name" value="$name"></label><br>
            <label>Email <input type="text" name="email" value="$email"></label><br>
            <label>Phone <input type="text" name="phone" value="$phone"></label><br>
            <label>Credit limit <input type="text" name="credit_limit" value="$limit"></label><br>
            <label><input type="checkbox" name="active" value="1"$checked> Active</label><br>
            <label>Notes <textarea name="notes">$notes</textarea></label><br>
            <button type="submit">Save</button>
            </form>
            <p><a href="/">Back to the list</a></p>
            </body></html>

            HTML;
    }

    private function customerId(string $text): ?int
    {
        if (!preg_match('/\A[0-9]{1,18}\z/', $text)) {
            return null;
        }
        $id = (int) $text;
        return isset($this->customers[$id]) ? $id : null;
    }

    /**
     * Answers one request.
     * @return array{int, string, string, array<string, string>} status, content type, body, extra headers
     */
    public function handle(string $method, string $target, string $body): array
    {
        $q = strpos($target, '?');
        $path = $q === false ? $target : substr($target, 0, $q);
        $query = $q === false ? '' : substr($target, $q + 1);
        $notFound = [404, 'text/plain', 'Not Found', []];
        $segs = explode('/', $path);
        if ($method === 'GET') {
            if ($path === '/') {
                $p = decode_pairs($query)['page'] ?? '1';
                if (preg_match('/\A[0-9]{1,18}\z/', $p) && (int) $p >= 1 && (int) $p <= $this->pages) {
                    return [200, 'text/html; charset=utf-8', $this->listPage((int) $p), []];
                }
                return $notFound;
            }
            if (count($segs) === 4 && $segs[1] === 'customers' && $segs[3] === 'edit') {
                $id = $this->customerId($segs[2]);
                if ($id !== null) {
                    $c = $this->customers[$id];
                    $v = ['name' => $c['name'], 'email' => $c['email'], 'phone' => $c['phone'],
                        'credit_limit' => (string) $c['credit_limit'], 'active' => $c['active'], 'notes' => $c['notes']];
                    $saved = (decode_pairs($query)['saved'] ?? null) === '1';
                    return [200, 'text/html; charset=utf-8', $this->editPage($id, $v, $saved), []];
                }
            }
        } elseif ($method === 'POST' && count($segs) === 3 && $segs[1] === 'customers') {
            $id = $this->customerId($segs[2]);
            if ($id !== null) {
                $form = decode_pairs($body);
                $v = [];
                foreach (['name', 'email', 'phone', 'credit_limit', 'notes'] as $k) {
                    $v[$k] = $form[$k] ?? '';
                }
                $v['active'] = isset($form['active']);
                $errors = validate($v);
                if ($errors) {
                    return [422, 'text/html; charset=utf-8', $this->editPage($id, $v, false, $errors), []];
                }
                $this->customers[$id] = ['id' => $id, 'name' => $v['name'], 'email' => $v['email'], 'phone' => $v['phone'],
                    'credit_limit' => (int) $v['credit_limit'], 'active' => $v['active'], 'notes' => $v['notes']];
                return [303, '', '', ['Location' => "/customers/$id/edit?saved=1"]];
            }
        }
        return $notFound; // anything else, including other methods (their body was read)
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

function main(int $port, string $customersPath): void
{
    $app = new App($customersPath);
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
        // Request line ("GET /?page=2 HTTP/1.1"), headers up to the empty line, then the body.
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
        [$status, $type, $text, $extra] = $app->handle($method, $target, $body);
        $head = "HTTP/1.1 $status " . REASONS[$status] . "\r\n";
        if ($type !== '') {
            $head .= "Content-Type: $type\r\n";
        }
        foreach ($extra as $k => $v) {
            $head .= "$k: $v\r\n";
        }
        $head .= 'Content-Length: ' . strlen($text) . "\r\nConnection: close\r\n\r\n";
        write_all($conn, $head . $text);
        fclose($conn);
    }
    fclose($server);
}

main((int) $argv[1], $argv[2]);
