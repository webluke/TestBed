<?php
// Laravel's HTTP entry point, as in the laravel/laravel application skeleton. PHP's built-in web
// server runs it once per request, through Laravel's server.php router (see routes/console.php).

use Illuminate\Http\Request;

define('LARAVEL_START', microtime(true));

require __DIR__ . '/../vendor/autoload.php';

/** @var Illuminate\Foundation\Application $app */
$app = require_once __DIR__ . '/../bootstrap/app.php';

$app->handleRequest(Request::capture());
