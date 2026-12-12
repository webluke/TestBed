<?php
// The front controller, as in Symfony's skeleton before symfony/runtime: PHP's built-in web server
// runs it for every request (it is the router script of php -S, see serve.php).

use Symfony\Component\HttpFoundation\Request;

require dirname(__DIR__) . '/vendor/autoload.php';
require dirname(__DIR__) . '/kernel.php';
require dirname(__DIR__) . '/' . getenv('BENCH_TASK') . '.php';

$kernel = new Kernel('prod', false);
$request = Request::createFromGlobals();
$response = $kernel->handle($request);
$response->send();
$kernel->terminate($request, $response);
