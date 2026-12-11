#!/usr/bin/perl
# Task: biz-desktop - customer records desktop client: load records over HTTP, show them in a
# list, edit one in a form, validate, save it back (A with an HTTP client, B over a raw socket).
#
# Third-party variant "gui-prima": Prima 1.78 (CPAN) for the window: Prima::ListBox for the list,
# Prima::Label for the id, Prima::InputLine fields, a Prima::CheckBox, a multi-line Prima::Edit for
# the notes and a Prima::Button. Every value is read back from the widgets with ->text/->checked.
# "Painted" = the main window's onPaint has run once ($::application->yield until then).
#
# HTTP: customer A and the list load use HTTP::Tiny, the HTTP client in core Perl (this variant
# adds only the GUI toolkit; the net-lwp variant swaps in LWP::UserAgent). Customer B is a
# hand-written HTTP/1.1 exchange over IO::Socket::INET. JSON: the standard-library rows'
# \G-regex parser (core JSON::PP is quadratic on non-ASCII text, see json.pl); the PUT body is
# built in the spec's field order with a small escaper.
use strict;
use warnings;
use Encode ();
use HTTP::Tiny;
use IO::Socket::INET;
use Prima qw(Application Lists Label InputLine Buttons Edit);

die "usage: biz-desktop.pl port edits.json\n" unless @ARGV == 2;
my ($port, $edits_path) = @ARGV;
my $base = "http://127.0.0.1:$port";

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

sub parse_json_bytes {
    my ($bytes) = @_;
    my $text = $bytes;
    utf8::decode($text) or die "response is not UTF-8\n";
    pos($text) = 0;
    return parse_value(\$text);
}

# JSON string: escape " \ and control characters, everything else as is (encoded to UTF-8 later).
my %ESCAPE = ('"' => '\\"', '\\' => '\\\\', "\n" => '\\n', "\r" => '\\r', "\t" => '\\t', "\b" => '\\b', "\f" => '\\f');
sub json_string {
    my ($s) = @_;
    $s =~ s{(["\\\x00-\x1f])}{$ESCAPE{$1} // sprintf('\\u%04x', ord $1)}ge;
    return qq("$s");
}

sub record_json {                            # the PUT body, fields in the spec's order, UTF-8 bytes
    my ($id, $v) = @_;
    return Encode::encode('UTF-8', qq({"id":$id,"name":) . json_string($v->{name})
        . ',"email":' . json_string($v->{email}) . ',"phone":' . json_string($v->{phone})
        . ',"credit_limit":' . (0 + $v->{credit_limit}) . ',"active":' . ($v->{active} ? 'true' : 'false')
        . ',"notes":' . json_string($v->{notes}) . '}');
}

# The rules shared with biz-web; returns the failing fields in order.
sub validate {
    my ($v) = @_;
    my ($name, $email, $credit) = @$v{qw(name email credit_limit)};
    my @errors;
    push @errors, 'name' unless length($name) >= 1 && length($name) <= 100;     # code points
    my $at = index($email, '@');
    my $domain = $at < 0 ? '' : substr($email, $at + 1);
    push @errors, 'email'
        unless ($email =~ tr/@//) == 1 && $at >= 1 && length($domain) >= 3 && index(substr($domain, 1, -1), '.') >= 0;
    push @errors, 'credit_limit' unless $credit =~ /\A[0-9]{1,7}\z/ && $credit <= 1_000_000;
    return @errors;
}

# ---- HTTP client API (customer A and the list).
my $http = HTTP::Tiny->new;
sub api_get {
    my ($path) = @_;
    my $r = $http->get("$base$path");
    die "GET $path: $r->{status} $r->{reason}\n" unless $r->{success};
    return parse_json_bytes($r->{content});
}
sub api_put {
    my ($path, $body) = @_;
    my $r = $http->request('PUT', "$base$path", { headers => { 'Content-Type' => 'application/json' }, content => $body });
    return $r->{status};
}

# ---- Raw socket (customer B): one request per connection, returns (status, body bytes).
sub raw_request {
    my ($method, $path, $body) = @_;
    my $sock = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $port, Proto => 'tcp')
        or die "connect failed: $@\n";
    binmode($sock);
    my $req = "$method $path HTTP/1.1\r\nHost: 127.0.0.1:$port\r\n";
    $req .= "Content-Type: application/json\r\nContent-Length: " . length($body) . "\r\n" if defined $body;
    $req .= "Connection: close\r\n\r\n";
    $req .= $body if defined $body;
    print {$sock} $req;
    my $status_line = <$sock> // die "no response\n";
    my ($status) = $status_line =~ m{\AHTTP/\d\.\d (\d{3})} or die "bad status line\n";
    my $length;
    while (defined(my $line = <$sock>)) {
        last if $line =~ /\A\r?\n\z/;
        $length = $1 if $line =~ /\AContent-Length:[ \t]*([0-9]+)/i;
    }
    my $resp = '';
    if (defined $length) {
        while (length($resp) < $length) {
            my $n = read($sock, $resp, $length - length($resp), length($resp));
            last unless $n;
        }
    } else {
        local $/;
        $resp = <$sock> // '';
    }
    close($sock);
    return ($status, $resp);
}

# ---- Load, build the window.
my $edits = do {
    open(my $in, '<:raw', $edits_path) or die "cannot open $edits_path: $!\n";
    local $/;
    parse_json_bytes(scalar <$in>);
};
my @customers = @{ api_get('/customers')->{customers} };

my $painted = 0;
my $win = Prima::MainWindow->new(
    text    => 'Customers',
    size    => [800, 600],
    onPaint => sub { my ($self, $canvas) = @_; $canvas->clear; $painted = 1 },
);
my $list = $win->insert(ListBox => origin => [10, 10], size => [330, 580],
    items => [map { "$_->{id} $_->{name}" } @customers]);
my ($x, $y) = (360, 550);
my $id_label = $win->insert(Label => origin => [$x, $y], text => '', autoWidth => 1);
my %field;
for my $name (qw(name email phone credit_limit)) {
    $y -= 40;
    $win->insert(Label => origin => [$x, $y], text => $name, autoWidth => 1);
    $field{$name} = $win->insert(InputLine => origin => [$x + 100, $y], size => [320, 24], text => '');
}
$y -= 40;
my $active_box = $win->insert(CheckBox => origin => [$x + 100, $y], size => [200, 24], text => 'Active');
$y -= 200;
$win->insert(Label => origin => [$x, $y + 170], text => 'notes', autoWidth => 1);
my $notes = $win->insert(Edit => origin => [$x + 100, $y], size => [320, 190], text => '', wordWrap => 0);
$win->insert(Button => origin => [$x + 100, $y - 50], text => 'Save');
$win->show;
$::application->yield(1) until $painted;

sub fill_form {
    my ($c) = @_;
    $id_label->text($c->{id});
    $field{$_}->text($c->{$_}) for qw(name email phone);
    $field{credit_limit}->text("$c->{credit_limit}");
    $active_box->checked($c->{active} ? 1 : 0);
    $notes->text($c->{notes});
}
sub set_values {                             # what a user types; only the keys present
    my ($v) = @_;
    for my $k (qw(name email phone credit_limit)) {
        $field{$k}->text($v->{$k}) if exists $v->{$k};
    }
    $active_box->checked($v->{active} ? 1 : 0) if exists $v->{active};
    $notes->text($v->{notes}) if exists $v->{notes};
}
sub read_values {
    my %v = map { $_ => $field{$_}->text } qw(name email phone credit_limit);
    $v{active} = $active_box->checked ? 1 : 0;
    $v{notes} = $notes->text;
    return \%v;
}

# ---- Customer A (HTTP client API).
my $a_id = $edits->{a}{id};
$list->focusedItem($a_id - 1);
fill_form($customers[$a_id - 1]);
set_values($edits->{a}{invalid});
my @a_errors = validate(read_values());
set_values($edits->{a}{valid});
my $va = read_values();
die "A: valid edit failed validation\n" if validate($va);
my $a_status = api_put("/customers/$a_id", record_json($a_id, $va));
$list->replace_items($a_id - 1, "$a_id $va->{name}");

# ---- Customer B (raw socket).
my $b_id = $edits->{b}{id};
$list->focusedItem($b_id - 1);
my ($get_status, $get_body) = raw_request('GET', "/customers/$b_id");
die "GET /customers/$b_id: $get_status\n" unless $get_status == 200;
fill_form(parse_json_bytes($get_body));
set_values($edits->{b}{valid});
my $vb = read_values();
die "B: valid edit failed validation\n" if validate($vb);
my ($b_status) = raw_request('PUT', "/customers/$b_id", record_json($b_id, $vb));
$list->replace_items($b_id - 1, "$b_id $vb->{name}");

# ---- Read back from the widgets.
sub out { my ($s) = @_; $s =~ s/\\/\\\\/g; $s =~ s/\n/\\n/g; $s =~ s/\t/\\t/g; return $s }
my $form = read_values();
binmode(STDOUT, ':encoding(UTF-8)');
print 'window=', out($win->text), "\n";
print 'customers=', $list->count, "\n";
print "a.id=$a_id\n";
print 'a.errors=', join(',', @a_errors), "\n";
print "a.status=$a_status\n";
print "b.id=$b_id\n";
print "b.status=$b_status\n";
print 'list.a=', out($list->get_item_text($a_id - 1)), "\n";
print 'list.b=', out($list->get_item_text($b_id - 1)), "\n";
print 'form.id=', out($id_label->text), "\n";
print "form.$_=", out($form->{$_}), "\n" for qw(name email phone credit_limit);
print 'form.active=', ($form->{active} ? 'true' : 'false'), "\n";
print 'form.notes=', out($form->{notes}), "\n";
STDOUT->flush;

# Screenshot hold (bench shots only): keep the event loop running for BENCH_HOLD_MS.
if (($ENV{BENCH_HOLD_MS} // '') =~ /\A\d+\z/) {
    Prima::Timer->new(timeout => $ENV{BENCH_HOLD_MS}, onTick => sub { $::application->close })->start;
    Prima->run;
}
$win->destroy;
exit 0;
