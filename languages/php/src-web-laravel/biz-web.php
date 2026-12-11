<?php
// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// urlencoded posts, 303 after a save, 422 with errors), written with the Laravel framework.
// Third-party variant: Laravel 13.46.0 (laravel/framework, Composer, MIT; 75 packages with its
// dependencies), served by PHP's built-in web server as `php artisan serve` does.
//
// This file is the application's route file (see http.php for how bench:serve and
// bootstrap/app.php run it). PHP's built-in server runs every request in a fresh PHP request, so
// the customers cannot live in a variable: they live in Laravel's cache (the file store, one entry
// per customer plus the sorted id list), written once by boot_state() before the server starts
// and updated by a valid save. Routes are closures with an {id} parameter constrained to digits.
// A request no route takes (another path or method, a trailing "/", HEAD) is answered by
// not_found(), which bootstrap/app.php calls for those. The query string and the form body are
// PHP's own decoding ($request->query(), $request->post()): pairs on "&", key/value on the first
// "=", "+" as a space, %XX bytes; a repeated key keeps its last value (PHP also rewrites keys
// such as "a.b" or "a[]", which this form never uses). TrimStrings and ConvertEmptyStringsToNull
// are off (bootstrap/app.php), so values are stored unchanged. Pages are heredoc templates with
// Laravel's e() helper (htmlspecialchars, quotes included), as in the standard-library source.
// Responses carry an explicit Content-Length (the built-in server does not add one); the 303 has
// an empty body (Laravel's redirect() would add an HTML one).
//
// PHP notes: one server process answers one request at a time, so a save can't race another
// request. Names are counted in code points (UTF-8 lead bytes).
declare(strict_types=1);

use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Route;

const PAGE_SIZE = 50;
const MESSAGES = [
    'name' => 'Name must be 1 to 100 characters.',
    'email' => 'Email must look like name@example.com.',
    'credit_limit' => 'Credit limit must be a whole number from 0 to 1000000.',
];

/** Start-up (run by bench:serve before the server starts): the customers file into the cache. */
function boot_state(array $args): void
{
    $entries = [];
    $ids = [];
    foreach (json_decode(file_get_contents($args[1]), true, 512, JSON_THROW_ON_ERROR)['customers'] as $c) {
        $entries["customer.{$c['id']}"] = $c;
        $ids[] = $c['id'];
    }
    sort($ids);
    Cache::flush();
    Cache::putMany($entries + ['customers.ids' => $ids]);   // no expiry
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

function list_page(int $page, int $pages, array $ids): string
{
    $keys = array_map(fn (int $id): string => "customer.$id", array_slice($ids, ($page - 1) * PAGE_SIZE, PAGE_SIZE));
    $rows = [];
    foreach (Cache::many($keys) as $c) {
        $rows[] = "<tr data-id=\"{$c['id']}\"><td data-field=\"name\">" . e($c['name']) . '</td>'
            . '<td data-field="email">' . e($c['email']) . '</td>'
            . "<td data-field=\"credit_limit\">{$c['credit_limit']}</td>"
            . '<td data-field="active">' . ($c['active'] ? 'yes' : 'no') . '</td>'
            . "<td><a href=\"/customers/{$c['id']}/edit\">Edit</a></td></tr>";
    }
    $nav = [];
    if ($page > 1) {
        $nav[] = '<a href="/?page=' . ($page - 1) . '">Previous</a>';
    }
    if ($page < $pages) {
        $nav[] = '<a href="/?page=' . ($page + 1) . '">Next</a>';
    }
    $total = count($ids);
    $body = implode("\n", $rows);
    $navText = implode(' ', $nav);
    return <<<HTML
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>Customers</title></head><body>
        <h1>Customers</h1>
        <table data-page="$page" data-pages="$pages" data-total="$total">
        <tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
        $body
        </table>
        <p>$navText</p>
        </body></html>

        HTML;
}

/** $v holds the six form values: credit_limit as text, active as a bool. */
function edit_page(int $id, array $v, bool $saved = false, array $errors = []): string
{
    $notice = $saved ? "<p data-saved=\"1\">Saved</p>\n" : '';
    if ($errors) {
        $items = implode("\n", array_map(fn (string $f): string => "<li data-error=\"$f\">" . MESSAGES[$f] . '</li>', $errors));
        $notice .= '<ul data-errors="' . count($errors) . "\">\n$items\n</ul>\n";
    }
    [$name, $email, $phone, $limit, $notes] = array_map('e', [$v['name'], $v['email'], $v['phone'], $v['credit_limit'], $v['notes']]);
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

/** A response with an explicit Content-Length (the built-in server does not add one). */
function reply(string $body, int $status, ?string $type, array $headers = []): Response
{
    $headers['Content-Length'] = (string) strlen($body);
    if ($type !== null) {
        $headers['Content-Type'] = $type;
    }
    return response($body, $status, $headers);
}

function html(string $body, int $status = 200): Response
{
    return reply($body, $status, 'text/html; charset=utf-8');
}

function not_found(): Response
{
    return reply('Not Found', 404, 'text/plain');
}

Route::get('/', function (Request $request): Response {
    $page = $request->query('page', '1');
    $ids = Cache::get('customers.ids');
    $pages = intdiv(count($ids) + PAGE_SIZE - 1, PAGE_SIZE);
    if (!is_string($page) || !preg_match('/\A[0-9]{1,18}\z/', $page) || (int) $page < 1 || (int) $page > $pages) {
        return not_found();
    }
    return html(list_page((int) $page, $pages, $ids));
});

Route::get('/customers/{id}/edit', function (Request $request, string $id): Response {
    $id = (int) $id;                                        // leading zeros are allowed
    $c = Cache::get("customer.$id");
    if ($c === null) {
        return not_found();
    }
    $v = ['name' => $c['name'], 'email' => $c['email'], 'phone' => $c['phone'],
        'credit_limit' => (string) $c['credit_limit'], 'active' => $c['active'], 'notes' => $c['notes']];
    return html(edit_page($id, $v, $request->query('saved') === '1'));
})->where('id', '[0-9]{1,18}');

Route::post('/customers/{id}', function (Request $request, string $id): Response {
    $id = (int) $id;
    if (!Cache::has("customer.$id")) {
        return not_found();
    }
    $text = fn (string $key): string => is_string($v = $request->post($key)) ? $v : '';
    $v = ['name' => $text('name'), 'email' => $text('email'), 'phone' => $text('phone'),
        'credit_limit' => $text('credit_limit'), 'active' => $request->request->has('active'), 'notes' => $text('notes')];
    $errors = validate($v);
    if ($errors) {
        return html(edit_page($id, $v, false, $errors), 422);
    }
    Cache::forever("customer.$id", ['id' => $id, 'name' => $v['name'], 'email' => $v['email'], 'phone' => $v['phone'],
        'credit_limit' => (int) $v['credit_limit'], 'active' => $v['active'], 'notes' => $v['notes']]);
    return reply('', 303, null, ['Location' => "/customers/$id/edit?saved=1"]);
})->where('id', '[0-9]{1,18}');

Route::get('/shutdown', function (): Response {
    app()->terminating(fn () => touch(getenv('BENCH_SHUTDOWN')));
    return reply('bye', 200, 'text/plain');
});

