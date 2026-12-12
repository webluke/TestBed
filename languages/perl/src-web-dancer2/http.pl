#!/usr/bin/perl
# Task: http - minimal HTTP server.
#
# Third-party variant "web-dancer2": Dancer2 2.3.0 (CPAN). Dancer2 routes compiled to a PSGI app
# and served by Plack's HTTP::Server::PSGI on 127.0.0.1: one process that accepts one connection
# at a time and closes it after the response (the harness opens a connection per request).
# Dancer2 writes Content-Length and its own Server header. Two Dancer2 hooks give the spec's
# plain-text 404: "before" for HEAD and for paths with an empty segment or a trailing '/' that
# a route would otherwise match, and "after_error" for everything no route matches.
# /shutdown sets PSGI's psgix.harakiri.commit, so the server leaves its accept loop after this
# response has been written, then the program exits with 0.
use Dancer2;
use HTTP::Server::PSGI;
use Plack::Middleware::Head;

my $port = int($ARGV[0] // die "usage: http.pl port\n");

sub json_body {
    my ($n) = @_;
    my $sum = 0;
    my @items;
    for my $i (0 .. $n - 1) {
        my $sq = $i * $i;
        $sum += $sq;
        push @items, qq({"id":$i,"sq":$sq});
    }
    return qq({"n":$n,"sum":$sum,"items":[) . join(',', @items) . ']}';
}

# Sets the status and type; the route returns the body.
sub reply {
    my ($code, $type, $body) = @_;
    status $code;
    response->content_type($type);
    return $body;
}

set logger => 'Null';
set no_default_middleware => 1;      # no redirect-body rewriting; HEAD is wrapped below
set charset => 'UTF-8';

# Exact paths: no empty segment, no trailing '/'. The raw path comes from REQUEST_URI.
sub exact_path {
    my ($raw) = split /\?/, request->env->{REQUEST_URI} // '', 2;
    return request->method ne 'HEAD' && ($raw eq '/' || $raw =~ m{\A(?:/[^/]+)+\z});
}
hook before => sub { halt(reply(404, 'text/plain', 'Not Found')) unless exact_path() };
hook after_error => sub {
    my ($res) = @_;
    return unless $res->status == 404;
    $res->content_type('text/plain');
    $res->content('Not Found');
};

get '/' => sub { reply(200, 'text/plain', 'Hello, World!') };
get '/json' => sub {
    my ($n) = (request->env->{QUERY_STRING} // '') =~ /(?:^|&)n=(\d+)/;
    reply(200, 'application/json', json_body($n // 0));
};
get '/shutdown' => sub {
    request->env->{'psgix.harakiri.commit'} = 1;
    reply(200, 'text/plain', 'bye');
};

HTTP::Server::PSGI->new(host => '127.0.0.1', port => $port)->run(Plack::Middleware::Head->wrap(to_app));
exit 0;
