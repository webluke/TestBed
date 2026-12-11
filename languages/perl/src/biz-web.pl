#!/usr/bin/perl
# Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
# urlencoded posts, 303 after a save, 422 with errors).
#
# Core Perl has no HTTP server (HTTP::Daemon, Plack and Mojolicious are CPAN), so HTTP/1.1 is
# written by hand on IO::Socket::INET, as in the http task: one connection at a time (the
# driver sends one request per connection with "Connection: close"), so the in-memory state
# needs no locking. Each request: request line, headers up to the blank line, Content-Length
# bytes of body (read and dropped for unsupported methods), one response with Content-Length.
#
# JSON: the customers file is read with a small \G-regex recursive-descent parser (core
# JSON::PP 4.18 is quadratic on non-ASCII text, see json.pl). Text is decoded from UTF-8 into
# Perl character strings (so length() counts code points for the name rule) and encoded back
# to UTF-8 bytes for each response. Form bodies are decoded as browsers encode them: split on
# '&', then on the first '=', '+' -> space, %XX -> byte, then UTF-8 (core Encode). Templates are
# plain string building with an HTML escaper for & < > " '.
use strict;
use warnings;
use Encode ();
use IO::Socket::INET;

die "usage: biz-web.pl port customers.json\n" unless @ARGV == 2;
my ($port, $path) = @ARGV;
use constant PAGE_SIZE => 50;

# ---- JSON (only what the customers file needs; true/false become 1/0).
my %UNESCAPE = ('"' => '"', '\\' => '\\', '/' => '/', b => "\b", f => "\f", n => "\n", r => "\r", t => "\t");

sub parse_value {
    my ($t) = @_;                            # reference to the text; pos($$t) is the cursor
    $$t =~ /\G[ \t\r\n]*/gc;
    return parse_string($t) if $$t =~ /\G"/gc;
    if ($$t =~ /\G\{[ \t\r\n]*/gc) {
        my %object;
        return \%object if $$t =~ /\G\}/gc;
        while (1) {
            $$t =~ /\G[ \t\r\n]*"/gc or die "expected object key at offset " . pos($$t) . "\n";
            my $key = parse_string($t);
            $$t =~ /\G[ \t\r\n]*:/gc or die "expected ':' at offset " . pos($$t) . "\n";
            $object{$key} = parse_value($t);
            $$t =~ /\G[ \t\r\n]*/gc;
            next if $$t =~ /\G,/gc;
            return \%object if $$t =~ /\G\}/gc;
            die "expected ',' or '}' at offset " . pos($$t) . "\n";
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
            die "expected ',' or ']' at offset " . pos($$t) . "\n";
        }
    }
    return 0 + $1 if $$t =~ /\G(-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)/gc;
    return 1 if $$t =~ /\Gtrue/gc;
    return 0 if $$t =~ /\Gfalse/gc;
    return undef if $$t =~ /\Gnull/gc;
    die "unexpected character at offset " . pos($$t) . "\n";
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
            die "invalid string at offset " . pos($$t) . "\n";
        }
    }
}

my %customers;                               # id -> {id, name, email, phone, credit_limit, active, notes}
{
    open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
    my $text = do { local $/; <$in> };
    close($in);
    utf8::decode($text) or die "$path is not valid UTF-8\n";
    pos($text) = 0;
    $customers{ $_->{id} } = $_ for @{ parse_value(\$text)->{customers} };
}
my @ids = sort { $a <=> $b } keys %customers;
my $pages = int((@ids + PAGE_SIZE - 1) / PAGE_SIZE);

# ---- Pages.
my %MESSAGES = (
    name         => 'Name must be 1 to 100 characters.',
    email        => 'Email must look like name@example.com.',
    credit_limit => 'Credit limit must be a whole number from 0 to 1000000.',
);

sub esc {
    my ($s) = @_;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    $s =~ s/'/&#39;/g;
    return $s;
}

# The shared rules of biz-desktop and biz-web; returns the failing fields in order.
sub validate {
    my ($name, $email, $credit) = @_;
    my @errors;
    push @errors, 'name' unless length($name) >= 1 && length($name) <= 100;     # code points
    my $at = index($email, '@');
    my $domain = $at < 0 ? '' : substr($email, $at + 1);
    push @errors, 'email'
        unless ($email =~ tr/@//) == 1 && $at >= 1 && length($domain) >= 3 && index(substr($domain, 1, -1), '.') >= 0;
    push @errors, 'credit_limit' unless $credit =~ /\A[0-9]{1,7}\z/ && $credit <= 1_000_000;
    return @errors;
}

sub list_page {
    my ($page) = @_;
    my @rows;
    my $last = $page * PAGE_SIZE < @ids ? $page * PAGE_SIZE : scalar @ids;
    for my $id (@ids[($page - 1) * PAGE_SIZE .. $last - 1]) {
        my $c = $customers{$id};
        push @rows, qq(<tr data-id="$id"><td data-field="name">) . esc($c->{name}) . '</td>'
            . '<td data-field="email">' . esc($c->{email}) . '</td>'
            . qq(<td data-field="credit_limit">$c->{credit_limit}</td>)
            . '<td data-field="active">' . ($c->{active} ? 'yes' : 'no') . '</td>'
            . qq(<td><a href="/customers/$id/edit">Edit</a></td></tr>);
    }
    my @nav;
    push @nav, '<a href="/?page=' . ($page - 1) . '">Previous</a>' if $page > 1;
    push @nav, '<a href="/?page=' . ($page + 1) . '">Next</a>' if $page < $pages;
    return qq(<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Customers</title></head><body>\n)
        . qq(<h1>Customers</h1>\n)
        . qq(<table data-page="$page" data-pages="$pages" data-total=") . scalar(@ids) . qq(">\n)
        . qq(<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n)
        . join("\n", @rows) . "\n</table>\n<p>" . join(' ', @nav) . "</p>\n</body></html>\n";
}

# $v holds the six form values: text, and a flag for active.
sub edit_page {
    my ($id, $v, $saved, @errors) = @_;
    my $html = qq(<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Edit customer $id</title></head><body>\n)
        . qq(<h1>Customer $id</h1>\n);
    $html .= qq(<p data-saved="1">Saved</p>\n) if $saved;
    if (@errors) {
        $html .= '<ul data-errors="' . scalar(@errors) . qq(">\n)
            . join("\n", map { qq(<li data-error="$_">$MESSAGES{$_}</li>) } @errors) . "\n</ul>\n";
    }
    my $checked = $v->{active} ? ' checked' : '';
    $html .= qq(<form method="post" action="/customers/$id">\n)
        . '<label>Name <input type="text" name="name" value="' . esc($v->{name}) . qq("></label><br>\n)
        . '<label>Email <input type="text" name="email" value="' . esc($v->{email}) . qq("></label><br>\n)
        . '<label>Phone <input type="text" name="phone" value="' . esc($v->{phone}) . qq("></label><br>\n)
        . '<label>Credit limit <input type="text" name="credit_limit" value="' . esc($v->{credit_limit}) . qq("></label><br>\n)
        . qq(<label><input type="checkbox" name="active" value="1"$checked> Active</label><br>\n)
        . '<label>Notes <textarea name="notes">' . esc($v->{notes}) . qq(</textarea></label><br>\n)
        . qq(<button type="submit">Save</button>\n</form>\n)
        . qq(<p><a href="/">Back to the list</a></p>\n</body></html>\n);
    return $html;
}

# ---- HTTP.
# application/x-www-form-urlencoded (also used for query strings) -> {key => last value}.
sub parse_form {
    my ($bytes) = @_;
    my %form;
    for my $pair (split /&/, $bytes) {
        my ($k, $v) = split /=/, $pair, 2;
        for ($k, $v) {
            $_ //= '';
            tr/+/ /;
            s/%([0-9A-Fa-f]{2})/chr hex $1/ge;
            $_ = Encode::decode('UTF-8', $_);
        }
        $form{$k} = $v;
    }
    return \%form;
}

my %REASON = (200 => 'OK', 303 => 'See Other', 404 => 'Not Found', 422 => 'Unprocessable Entity');

sub respond {
    my ($conn, $status, $type, $body, $location) = @_;
    my $head = "HTTP/1.1 $status $REASON{$status}\r\n";
    $head .= "Content-Type: $type\r\n" if defined $type;
    $head .= "Location: $location\r\n" if defined $location;
    $head .= 'Content-Length: ' . length($body) . "\r\nConnection: close\r\n\r\n";
    print {$conn} $head, $body;
}

sub html { respond($_[0], $_[1], 'text/html; charset=utf-8', Encode::encode('UTF-8', $_[2])) }
sub not_found { respond($_[0], 404, 'text/plain', 'Not Found') }

sub customer_id {                            # a decimal id in the path, if that customer exists
    my ($text) = @_;
    return undef unless $text =~ /\A[0-9]+\z/;
    my $id = 0 + $text;
    return exists $customers{$id} ? $id : undef;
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
    my ($p, $query) = split /\?/, $target // '', 2;
    $query //= '';

    if ($method eq 'GET') {
        if ($p eq '/') {
            my $page = parse_form($query)->{page} // '1';
            if ($page =~ /\A[0-9]+\z/ && $page >= 1 && $page <= $pages) {
                html($conn, 200, list_page(0 + $page));
                return 1;
            }
        } elsif ($p =~ m{\A/customers/([^/]*)/edit\z}) {
            my $id = customer_id($1);
            if (defined $id) {
                my $c = $customers{$id};
                my $saved = (parse_form($query)->{saved} // '') eq '1';
                html($conn, 200, edit_page($id, $c, $saved));
                return 1;
            }
        } elsif ($p eq '/shutdown') {
            respond($conn, 200, 'text/plain', 'bye');
            return 0;
        }
    } elsif ($method eq 'POST' && $p =~ m{\A/customers/([^/]*)\z}) {
        my $id = customer_id($1);
        if (defined $id) {
            my $form = parse_form($body);
            my %v = map { $_ => $form->{$_} // '' } qw(name email phone credit_limit notes);
            $v{active} = exists $form->{active} ? 1 : 0;
            my @errors = validate(@v{qw(name email credit_limit)});
            if (@errors) {
                html($conn, 422, edit_page($id, \%v, 0, @errors));
                return 1;
            }
            $customers{$id} = { %v, id => $id, credit_limit => 0 + $v{credit_limit} };
            respond($conn, 303, undef, '', "/customers/$id/edit?saved=1");
            return 1;
        }
    }
    not_found($conn);
    return 1;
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
