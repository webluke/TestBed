<?php
// The application kernel of the benchmark's Symfony variant: Symfony's MicroKernelTrait, as in
// Symfony's "single-file application" setup, with the configuration in code instead of config/:
//   - FrameworkBundle only (no Twig, no sessions, no Monolog): pages are built as in the
//     standard-library source;
//   - the routes are the attribute routes (#[Route]) of the task's Routes class, defined in the
//     task's source file, {out}/<task>.php, which public/index.php and serve.php load first;
//     Routes is an autowired controller service, so it gets cache.app (the filesystem cache pool,
//     where the tasks keep their state between requests) in its constructor;
//   - the contracts' 404s: ExactPaths answers a path with a trailing "/" (Symfony's router would
//     redirect it) and HEAD (Symfony routes it to the GET route) with 404, and NotFoundAnswer
//     turns Symfony's 404 and 405 into the task file's not_found() response.
// The environment is "prod" without debug: the container and the routes are compiled once, by
// serve.php before the server starts, into var/cache/prod and loaded from there by every request.
declare(strict_types=1);

use Symfony\Bundle\FrameworkBundle\FrameworkBundle;
use Symfony\Bundle\FrameworkBundle\Kernel\MicroKernelTrait;
use Symfony\Component\DependencyInjection\Loader\Configurator\ContainerConfigurator;
use Symfony\Component\EventDispatcher\Attribute\AsEventListener;
use Symfony\Component\HttpKernel\Event\ExceptionEvent;
use Symfony\Component\HttpKernel\Event\RequestEvent;
use Symfony\Component\HttpKernel\Exception\MethodNotAllowedHttpException;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;
use Symfony\Component\HttpKernel\Kernel as BaseKernel;
use Symfony\Component\Routing\Loader\Configurator\RoutingConfigurator;

final class Kernel extends BaseKernel
{
    use MicroKernelTrait;

    public function registerBundles(): iterable
    {
        yield new FrameworkBundle();
    }

    protected function configureContainer(ContainerConfigurator $container): void
    {
        $container->extension('framework', [
            'secret' => 'benchmark',
            'http_method_override' => false,
            'handle_all_throwables' => true,
            'php_errors' => ['log' => true],
            'router' => ['utf8' => true],
        ]);
        $services = $container->services()->defaults()->autowire()->autoconfigure();
        // The classes are in the global namespace, so each definition names its class.
        $services->set(Routes::class, Routes::class)->public();
        $services->set(ExactPaths::class, ExactPaths::class);
        $services->set(NotFoundAnswer::class, NotFoundAnswer::class);
    }

    protected function configureRoutes(RoutingConfigurator $routes): void
    {
        $routes->import(Routes::class, 'attribute');
    }
}

/** Exact paths only: no trailing "/" (the router would redirect) and no HEAD (GET routes take it). */
#[AsEventListener(priority: 64)]                 // before the router (32)
final class ExactPaths
{
    public function __invoke(RequestEvent $event): void
    {
        $request = $event->getRequest();
        $path = $request->getPathInfo();
        if ($request->getMethod() === 'HEAD' || ($path !== '/' && str_ends_with($path, '/'))) {
            throw new NotFoundHttpException();
        }
    }
}

/** Symfony's 404 (no route) and 405 (another method) become the contract's 404 response. */
#[AsEventListener]
final class NotFoundAnswer
{
    public function __invoke(ExceptionEvent $event): void
    {
        $e = $event->getThrowable();
        if ($e instanceof NotFoundHttpException || $e instanceof MethodNotAllowedHttpException) {
            $event->allowCustomResponseCode();
            $event->setResponse(not_found());
        }
    }
}
