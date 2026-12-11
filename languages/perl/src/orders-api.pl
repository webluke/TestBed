#!/usr/bin/perl
# Task: orders-api - JSON REST service for orders with a status workflow and an append-only
# journal that is replayed on start-up.
#
# Core Perl has no HTTP server (HTTP::Daemon, Plack, Mojolicious are CPAN), so HTTP/1.1 is
# written by hand on IO::Socket::INET: one connection at a time (the driver sends one request
# per connection with "Connection: close"). Serving requests one after another makes ids dense
# and the journal order equal to the order of the changes without any locking.
#
# JSON: a small \G-regex recursive-descent parser. Core JSON::PP would turn 2.0 into the number
# 2 and so accept it as an integer; this parser keeps the text of every number (a 'Num' object)
# and true/false as 'Bool' objects, so "integer" can be checked exactly as the spec words it: a
# JSON number without fraction or exponent. Responses and journal lines are built as strings in
# the spec's field order (every string written is a validated SKU or a known status, so nothing
# needs escaping). Each journal line goes out with syswrite, which hands it to the OS at once.
use strict;
use warnings;
use IO::Socket::INET;

die "usage: orders-api.pl port customers.json journal.jsonl\n" unless @ARGV == 3;
my ($port, $customers_path, $journal_path) = @ARGV;

my %TRANSITION = map { $_ => 1 } ('new paid', 'paid shipped', 'new cancelled');
my %STATUS = map { $_ => 1 } qw(new paid shipped cancelled);

# ---- JSON. Strings -> Perl strings, objects -> hash refs, arrays -> array refs, null -> undef,
#      numbers -> bless(\"<text>", 'Num'), true/false -> bless(\1 / \0, 'Bool').
my %UNESCAPE = ('"' => '"', '\\' => '\\', '/' => '/', b => "\b", f => "\f", n => "\n", r => "\r", t => "\t");

sub parse_json {
    my ($text) = @_;
    utf8::decode($text) or die "not UTF-8\n";
    pos($text) = 0;
    my $value = parse_value(\$text);
    $text =~ /\G[ \t\r\n]*\z/gc or die "unexpected data after JSON value\n";
    return $value;
}

sub parse_value {
    my ($t) = @_;                            # reference to the text; pos($$t) is the cursor
    $$t =~ /\G[ \t\r\n]*/gc;
    return parse_string($t) if $$t =~ /\G"/gc;
    if ($$t =~ /\G\{[ \t\r\n]*/gc) {
        my %object;
        return \%object if $$t =~ /\G\}/gc;
        while (1) {
            $$t =~ /\G[ \t\r\n]*"/gc or die "expected object key\n";
            my $key = parse_string($t);
            $$t =~ /\G[ \t\r\n]*:/gc or die "expected ':'\n";
            $object{$key} = parse_value($t);         # a repeated key: the last value wins
            $$t =~ /\G[ \t\r\n]*/gc;
            next if $$t =~ /\G,/gc;
            return \%object if $$t =~ /\G\}/gc;
            die "expected ',' or '}'\n";
        }
    }
    if ($$t =~ /\G\[[ \t\r\n]*/gc) {
        my @array;
        return \@array if $$t =~ /\G\]/gc;
        while (1) {
            push @array, parse_value($t);
            $$t =~ /\G[ \t\r\n]*/gc;
            next if $$t =~ /\G,/gc;
            return \@array if $$t =~ /\G\]/gc;
            die "expected ',' or ']'\n";
        }
    }
    return bless \(my $n = $1), 'Num' if $$t =~ /\G(-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)/gc;
    return bless \(my $true = 1), 'Bool' if $$t =~ /\Gtrue/gc;
    return bless \(my $false = 0), 'Bool' if $$t =~ /\Gfalse/gc;
    return undef if $$t =~ /\Gnull/gc;
    die "unexpected character\n";
}

sub parse_string {                           # called after the opening quote
    my ($t) = @_;
    my $s = '';
    while (1) {
        $$t =~ /\G([^"\\\x00-\x1f]*)/gc;
        $s .= $1;
        return $s if $$t =~ /\G"/gc;
        if ($$t =~ /\G\\u([0-9a-fA-F]{4})/gc) {
            my $cp = hex $1;
            if ($cp >= 0xD800 && $cp <= 0xDBFF && $$t =~ /\G\\u([dD][c-fC-F][0-9a-fA-F]{2})/gc) {
                $cp = 0x10000 + (($cp - 0xD800) << 10) + (hex($1) - 0xDC00);    # surrogate pair
            }
            $s .= chr $cp;
        } elsif ($$t =~ /\G\\(["\\\/bfnrt])/gc) {
            $s .= $UNESCAPE{$1};
        } else {
            die "invalid string\n";
        }
    }
}

# A JSON integer: a number without fraction or exponent. Returns its text, or undef.
sub int_text {
    my ($v) = @_;
    return ref($v) eq 'Num' && $$v =~ /\A-?[0-9]+\z/ ? $$v : undef;
}
sub is_string { defined $_[0] && !ref $_[0] }

# ---- State: id -> {id, customer_id, status, lines => [[sku, qty], ...], total_qty}.
my %customer_ids;
my %orders;
my %by_customer;                             # customer id -> [order ids, ascending]
my $next_id = 1;

sub order_json {
    my ($o) = @_;
    return qq({"id":$o->{id},"customer_id":$o->{customer_id},"status":"$o->{status}","lines":[)
        . join(',', map { qq({"sku":"$_->[0]","qty":$_->[1]}) } @{ $o->{lines} })
        . qq(],"total_qty":$o->{total_qty}});
}

sub apply_create {
    my ($o) = @_;
    $orders{ $o->{id} } = $o;
    push @{ $by_customer{ $o->{customer_id} } }, $o->{id};
    $next_id = $o->{id} + 1 if $o->{id} + 1 > $next_id;
}

{
    open(my $in, '<:raw', $customers_path) or die "cannot open $customers_path: $!\n";
    my $text = do { local $/; <$in> };
    close($in);
    $customer_ids{ int_text($_->{id}) } = 1 for @{ parse_json($text)->{customers} };
}

# Replay the journal; a last line without "\n" is ignored.
if (open(my $in, '<:raw', $journal_path)) {
    my $data = do { local $/; <$in> };
    close($in);
    my @lines = split /\n/, $data, -1;
    pop @lines;                              # the text after the last "\n" (normally empty)
    for my $line (@lines) {
        my $entry = parse_json($line);
        if ($entry->{op} eq 'create') {
            my $o = $entry->{order};
            my @lines = map { [$_->{sku}, int_text($_->{qty})] } @{ $o->{lines} };
            apply_create({ id => 0 + int_text($o->{id}), customer_id => int_text($o->{customer_id}),
                status => $o->{status}, lines => \@lines, total_qty => int_text($o->{total_qty}) });
        } else {
            $orders{ int_text($entry->{id}) }{status} = $entry->{status};
        }
    }
}
open(my $journal, '>>:raw', $journal_path) or die "cannot open $journal_path: $!\n";

sub write_journal {
    my ($line) = @_;
    my $data = "$line\n";
    my $done = 0;
    while ($done < length $data) {           # syswrite goes straight to the OS (no Perl buffer)
        my $n = syswrite($journal, $data, length($data) - $done, $done);
        die "journal write failed: $!\n" unless defined $n;
        $done += $n;
    }
}

# Returns (status, error code) or the validated request {customer_id, lines}.
sub check_order {
    my ($body) = @_;
    my $req = eval { parse_json($body) };
    return (400, 'bad_request') unless ref $req eq 'HASH';
    my $cid = int_text($req->{customer_id});
    my $lines = $req->{lines};
    return (400, 'bad_request') unless defined $cid && ref $lines eq 'ARRAY';
    for my $l (@$lines) {
        return (400, 'bad_request')
            unless ref $l eq 'HASH' && is_string($l->{sku}) && defined int_text($l->{qty});
    }
    return (422, 'unknown_customer') unless $cid =~ /\A[1-9][0-9]*\z/ && $customer_ids{$cid};
    return (422, 'invalid_lines') unless @$lines >= 1 && @$lines <= 50;
    for my $l (@$lines) {
        return (422, 'invalid_sku') unless $l->{sku} =~ /\A[A-Z]{3}-[0-9]{4}\z/;
        return (422, 'invalid_qty') unless int_text($l->{qty}) =~ /\A[1-9][0-9]{0,2}\z/;
    }
    return { customer_id => $cid, lines => [map { [$_->{sku}, 0 + int_text($_->{qty})] } @$lines] };
}

# ---- HTTP.
my %REASON = (200 => 'OK', 201 => 'Created', 400 => 'Bad Request', 404 => 'Not Found',
    409 => 'Conflict', 422 => 'Unprocessable Entity');

sub respond {
    my ($conn, $status, $type, $body, $location) = @_;
    my $head = "HTTP/1.1 $status $REASON{$status}\r\nContent-Type: $type\r\n";
    $head .= "Location: $location\r\n" if defined $location;
    $head .= 'Content-Length: ' . length($body) . "\r\nConnection: close\r\n\r\n";
    print {$conn} $head, $body;
    return 1;                                # handle() returns this: keep serving
}

sub json_reply { respond($_[0], $_[1], 'application/json', $_[2], $_[3]) }
sub error_reply { json_reply($_[0], $_[1], qq({"error":"$_[2]"})) }

sub query_value {                            # the last value of a query key (decoded), or undef
    my ($query, $key) = @_;
    my $value;
    for my $pair (split /&/, $query) {
        my ($k, $v) = split /=/, $pair, 2;
        for ($k, $v) {
            $_ //= '';
            tr/+/ /;
            s/%([0-9A-Fa-f]{2})/chr hex $1/ge;
        }
        $value = $v if $k eq $key;
    }
    return $value;
}

sub path_id {                               # copy first: callers pass $1, which a match resets
    my ($text) = @_;
    return $text =~ /\A[0-9]+\z/ ? 0 + $text : undef;
}

# Serves one connection; returns false after /shutdown.
sub handle {
    my ($conn) = @_;
    my $request = <$conn>;
    return 1 unless defined $request;        # connected and closed (readiness probe)
    my $length = 0;
    while (defined(my $line = <$conn>)) {
        last if $line =~ /\A\r?\n\z/;
        $length = $1 if $line =~ /\AContent-Length:[ \t]*([0-9]+)/i;
    }
    my $body = '';
    read($conn, $body, $length) if $length > 0;
    my ($method, $target) = split ' ', $request;
    my ($path, $query) = split /\?/, $target // '', 2;
    $query //= '';

    if ($method eq 'GET') {
        if ($path eq '/shutdown') {
            respond($conn, 200, 'text/plain', 'bye');
            return 0;                        # stop serving
        }
        if ($path =~ m{\A/orders/([^/]*)\z}) {
            my $id = path_id($1);
            my $o = defined $id ? $orders{$id} : undef;
            return $o ? json_reply($conn, 200, order_json($o)) : error_reply($conn, 404, 'not_found');
        }
        if ($path =~ m{\A/customers/([^/]*)/orders\z}) {
            my $cid = path_id($1);
            return error_reply($conn, 404, 'not_found') unless defined $cid && $customer_ids{$cid};
            my $limit = query_value($query, 'limit') // '10';
            return error_reply($conn, 400, 'bad_request') unless $limit =~ /\A[0-9]+\z/ && $limit >= 1 && $limit <= 100;
            my @ids = reverse @{ $by_customer{$cid} || [] };
            splice(@ids, $limit) if @ids > $limit;
            return json_reply($conn, 200, qq({"customer_id":$cid,"orders":[) . join(',', map { order_json($orders{$_}) } @ids) . ']}');
        }
    } elsif ($method eq 'POST' && $path eq '/orders') {
        my @r = check_order($body);
        return error_reply($conn, @r) if @r == 2;
        my $req = $r[0];
        my $total = 0;
        $total += $_->[1] for @{ $req->{lines} };
        my $o = { id => $next_id, customer_id => $req->{customer_id}, status => 'new',
            lines => $req->{lines}, total_qty => $total };
        apply_create($o);
        my $text = order_json($o);
        write_journal(qq({"op":"create","order":$text}));
        return json_reply($conn, 201, $text, "/orders/$o->{id}");
    } elsif ($method eq 'PATCH' && $path =~ m{\A/orders/([^/]*)\z}) {
        my $id = path_id($1);
        my $o = defined $id ? $orders{$id} : undef;
        return error_reply($conn, 404, 'not_found') unless $o;
        my $req = eval { parse_json($body) };
        my $status = ref $req eq 'HASH' ? $req->{status} : undef;
        return error_reply($conn, 400, 'bad_request') unless is_string($status) && $STATUS{$status};
        return error_reply($conn, 409, 'invalid_transition') unless $TRANSITION{"$o->{status} $status"};
        $o->{status} = $status;
        write_journal(qq({"op":"status","id":$id,"status":"$status"}));
        return json_reply($conn, 200, order_json($o));
    }
    return error_reply($conn, 404, 'not_found');
}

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
    $running = eval { handle($conn) } // do { warn "request failed: $@"; 1 };
    close($conn);
}
close($server);
close($journal);
