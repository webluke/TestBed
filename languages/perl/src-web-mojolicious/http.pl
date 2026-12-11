#!/usr/bin/perl
# Task: http - minimal HTTP server.
#
# Third-party variant "web-mojolicious": Mojolicious 9.55 (CPAN). Mojolicious::Lite routes on a
# Mojo::Server::Daemon listening on 127.0.0.1 (one process, Mojo's non-blocking event loop). The
# framework honours the harness's "Connection: close" and adds its own Date/Server headers.
# /shutdown stops the event loop from the transaction's "finish" event, i.e. after the response
# has been written, then the program exits with 0.
use strict;
use warnings;
use Mojolicious::Lite;
use Mojo::Server::Daemon;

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

sub reply {
    my ($c, $status, $type, $body) = @_;
    $c->res->headers->content_type($type);
    $c->render(data => $body, status => $status);
}

app->mode('production');
app->log->level('fatal');
# Mojo's router collapses empty segments and ignores a trailing '/', but the spec matches paths
# exactly: such paths are answered here, before routing.
hook before_routes => sub {
    my $c = shift;
    my $raw = $c->req->url->path->to_string;
    reply($c, 404, 'text/plain', 'Not Found') unless $raw eq '/' || $raw =~ m{\A(?:/[^/]+)+\z};
};

get '/' => sub { reply(shift, 200, 'text/plain', 'Hello, World!') };
get '/json' => sub {
    my $c = shift;
    my ($n) = ($c->req->url->query->to_string) =~ /(?:^|&)n=(\d+)/;
    reply($c, 200, 'application/json', json_body($n // 0));
};
get '/shutdown' => sub {
    my $c = shift;
    $c->on(finish => sub { Mojo::IOLoop->stop });
    reply($c, 200, 'text/plain', 'bye');
};
any '/*rest' => { rest => '' } => sub { reply(shift, 404, 'text/plain', 'Not Found') };

my $daemon = Mojo::Server::Daemon->new(app => app, listen => ["http://127.0.0.1:$port"], silent => 1);
$daemon->start;
Mojo::IOLoop->start;
exit 0;
