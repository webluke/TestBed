#!/usr/bin/perl
# Task: http - minimal HTTP/1.1 server on core Perl sockets.
#
# Perl's core library has no HTTP server (HTTP::Daemon belongs to the CPAN libwww-perl
# distribution, not to core), so this uses IO::Socket::INET, the highest-level core socket
# API. One process serves connections sequentially: read the request line, skip the headers,
# write one response with Content-Length, close the connection.
use strict;
use warnings;
use IO::Socket::INET;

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

my %reason = (200 => 'OK', 404 => 'Not Found');

my $server = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1',
    LocalPort => $port,
    Proto     => 'tcp',
    Listen    => 128,
    ReuseAddr => 1,
) or die "listen failed: $@\n";

my $running = 1;
while ($running) {
    my $conn = $server->accept() or next;
    binmode($conn);

    # Request line, e.g. "GET /json?n=10 HTTP/1.1"; then headers up to the blank line.
    my $request = <$conn> // '';
    while (defined(my $line = <$conn>)) {
        last if $line =~ /^\r?\n\z/;
    }
    my (undef, $target) = split ' ', $request;
    my ($path, $query) = split /\?/, $target // '/', 2;

    my ($status, $type, $body) = (404, 'text/plain', 'Not Found');
    if ($path eq '/') {
        ($status, $body) = (200, 'Hello, World!');
    } elsif ($path eq '/json') {
        my ($n) = ($query // '') =~ /(?:^|&)n=(\d+)/;
        ($status, $type, $body) = (200, 'application/json', json_body($n // 0));
    } elsif ($path eq '/shutdown') {
        ($status, $body) = (200, 'bye');
        $running = 0;
    }

    print {$conn} "HTTP/1.1 $status $reason{$status}\r\n",
        "Content-Type: $type\r\n",
        'Content-Length: ', length($body), "\r\n",
        "Connection: close\r\n\r\n",
        $body;
    close($conn);
}
close($server);
