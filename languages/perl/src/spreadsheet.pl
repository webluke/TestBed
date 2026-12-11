#!/usr/bin/perl
# Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
#
# Formulas are tokenised with one \G regex and parsed by recursive descent into array-ref
# nodes; refs and ranges are resolved to cell indexes while parsing (a range becomes the list of
# its defined cells in row-major order). Cells are evaluated in dependency order with Kahn's
# algorithm (an explicit queue, no recursion over cells), so the 10,000-long chain in the input
# cannot overflow anything; cells left when the queue runs dry are on, or downstream of, a cycle
# and become #CYCLE. Values are Perl numbers (doubles); errors are references to their name, so
# `ref $v` tells them apart cheaply. pow is Perl's ** (C pow); floor is POSIX::floor.
use strict;
use warnings;
use POSIX ();

my $path = shift @ARGV;
die "usage: spreadsheet.pl sheet.txt\n" unless defined $path;

my ($DIV0, $NUM, $CYCLE) = (\'#DIV/0', \'#NUM', \'#CYCLE');

sub col_index {
    my $n = 0;
    $n = $n * 26 + ord($_) - 64 for split //, $_[0];
    return $n;
}

sub col_name {
    my ($n) = @_;
    my $s = '';
    while ($n > 0) {
        my $r = ($n - 1) % 26;
        $s = chr(65 + $r) . $s;
        $n = ($n - 1 - $r) / 26;
    }
    return $s;
}

# Read the cells.
my (@refs, @cols, @rows, @raw, %index);
open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
while (my $line = <$in>) {
    chomp $line;
    my ($ref, $content) = split /=/, $line, 2;
    $ref =~ /\A([A-Z]+)([0-9]+)\z/ or die "bad cell ref: $ref\n";
    my ($c, $r) = (col_index($1), $2 + 0);
    $index{"$c,$r"} = scalar @refs;
    push @refs, $ref;
    push @cols, $c;
    push @rows, $r;
    push @raw, $content;
}
close($in);
my $n = @refs;

# ---- Parser. Node shapes: [n => value] [ref => index or -1] [neg => x] [op, a, b]
#      [fn => name, [args]] and, as a function argument only, [range => [indexes]].
my (@tok, $ti);                     # tokens: [kind, value...]; kind n | ref | fn | op

sub tokenize {
    my ($text) = @_;
    @tok = ();
    $ti = 0;
    pos($text) = 0;
    while ($text =~ /\G */gc && pos($text) < length $text) {
        if ($text =~ /\G([0-9]+(?:\.[0-9]+)?)/gc) {
            push @tok, ['n', $1 + 0];
        } elsif ($text =~ /\G([A-Z]+)([0-9]+)/gc) {
            push @tok, ['ref', col_index($1), $2 + 0];
        } elsif ($text =~ /\G([A-Z]+)(?= *\()/gc) {
            push @tok, ['fn', $1];
        } elsif ($text =~ /\G(<>|<=|>=|[-+*\/^(),:<>=])/gc) {
            push @tok, ['op', $1];
        } else {
            die "bad formula: $text\n";
        }
    }
}

sub take_op {
    my $t = $tok[$ti];
    return undef unless $t && $t->[0] eq 'op';
    for my $op (@_) {
        if ($t->[1] eq $op) {
            $ti++;
            return $op;
        }
    }
    return undef;
}

sub expect_op { take_op($_[0]) // die "expected '$_[0]'\n" }

sub cell_at { $index{"$_[0],$_[1]"} // -1 }

sub parse_compare {
    my $a = parse_additive();
    my $op = take_op('<', '>', '<=', '>=', '=', '<>');
    return $op ? [$op, $a, parse_additive()] : $a;
}

sub parse_additive {
    my $a = parse_term();
    while (my $op = take_op('+', '-')) {
        $a = [$op, $a, parse_term()];
    }
    return $a;
}

sub parse_term {
    my $a = parse_unary();
    while (my $op = take_op('*', '/')) {
        $a = [$op, $a, parse_unary()];
    }
    return $a;
}

sub parse_unary {
    return ['neg', parse_unary()] if take_op('-');
    my $base = parse_primary();
    return take_op('^') ? ['^', $base, parse_unary()] : $base;    # right-associative
}

sub parse_primary {
    my $t = $tok[$ti++] // die "unexpected end of formula\n";
    my $kind = $t->[0];
    return $t if $kind eq 'n';
    return ['ref', cell_at($t->[1], $t->[2])] if $kind eq 'ref';
    if ($kind eq 'fn') {
        expect_op('(');
        my @args = (parse_argument());
        push @args, parse_argument() while take_op(',');
        expect_op(')');
        return ['fn', $t->[1], \@args];
    }
    if ($t->[1] eq '(') {
        my $node = parse_compare();
        expect_op(')');
        return $node;
    }
    die "unexpected token $t->[1]\n";
}

sub parse_argument {
    my ($t, $colon, $end) = @tok[$ti .. $ti + 2];
    if ($t && $t->[0] eq 'ref' && $colon && $colon->[0] eq 'op' && $colon->[1] eq ':' && $end && $end->[0] eq 'ref') {
        $ti += 3;
        my ($c1, $c2) = sort { $a <=> $b } $t->[1], $end->[1];
        my ($r1, $r2) = sort { $a <=> $b } $t->[2], $end->[2];
        my @cells;
        for my $r ($r1 .. $r2) {                  # row-major: top to bottom, left to right
            for my $c ($c1 .. $c2) {
                my $j = $index{"$c,$r"};
                push @cells, $j if defined $j;
            }
        }
        return ['range', \@cells];
    }
    return parse_compare();
}

# Collects the defined cells a node mentions (any IF branch included) into %$into.
sub collect {
    my ($node, $into) = @_;
    my $kind = $node->[0];
    if ($kind eq 'ref') {
        $into->{ $node->[1] } = 1 if $node->[1] >= 0;
    } elsif ($kind eq 'range') {
        $into->{$_} = 1 for @{ $node->[1] };
    } elsif ($kind eq 'fn') {
        collect($_, $into) for @{ $node->[2] };
    } elsif ($kind eq 'neg') {
        collect($node->[1], $into);
    } elsif ($kind ne 'n') {
        collect($node->[1], $into);
        collect($node->[2], $into);
    }
}

my @values = (undef) x $n;
my @ast    = (undef) x $n;
my @deps;
my $formulas = 0;
for my $i (0 .. $n - 1) {
    if (substr($raw[$i], 0, 1) eq '=') {
        $formulas++;
        tokenize(substr($raw[$i], 1));
        my $node = parse_compare();
        die "trailing tokens in $refs[$i]\n" if $ti != @tok;
        $ast[$i] = $node;
        my %d;
        collect($node, \%d);
        $deps[$i] = [keys %d];
    } else {
        $values[$i] = $raw[$i] + 0;
    }
}

# ---- Evaluation.
sub finite { $_[0] - $_[0] == 0 }               # false for Inf and NaN

my %CMP = (
    '<'  => sub { $_[0] <  $_[1] }, '>'  => sub { $_[0] >  $_[1] },
    '<=' => sub { $_[0] <= $_[1] }, '>=' => sub { $_[0] >= $_[1] },
    '='  => sub { $_[0] == $_[1] }, '<>' => sub { $_[0] != $_[1] },
);

sub ev {
    my ($node) = @_;
    my $kind = $node->[0];
    return $node->[1] if $kind eq 'n';
    if ($kind eq 'ref') {
        return $node->[1] < 0 ? 0 : $values[ $node->[1] ];
    }
    if ($kind eq 'neg') {
        my $x = ev($node->[1]);
        return ref $x ? $x : -$x;
    }
    return call($node->[1], $node->[2]) if $kind eq 'fn';
    my $a = ev($node->[1]);
    return $a if ref $a;
    my $b = ev($node->[2]);
    return $b if ref $b;
    my $r;
    if    ($kind eq '+') { $r = $a + $b }
    elsif ($kind eq '-') { $r = $a - $b }
    elsif ($kind eq '*') { $r = $a * $b }
    elsif ($kind eq '/') {
        return $DIV0 if $b == 0;
        $r = $a / $b;
    }
    elsif ($kind eq '^') { $r = $a ** $b }
    else { return $CMP{$kind}->($a, $b) ? 1 : 0 }
    return finite($r) ? $r : $NUM;
}

# Numbers from SUM/AVG/MIN/MAX arguments, or the first error.
sub arg_values {
    my ($args) = @_;
    my @out;
    for my $a (@$args) {
        if ($a->[0] eq 'range') {
            for my $j (@{ $a->[1] }) {
                my $v = $values[$j];
                return $v if ref $v;
                push @out, $v;
            }
        } else {
            my $v = ev($a);
            return $v if ref $v;
            push @out, $v;
        }
    }
    return \@out;
}

sub call {
    my ($name, $args) = @_;
    if ($name eq 'IF') {
        my $c = ev($args->[0]);
        return $c if ref $c;
        return ev($c != 0 ? $args->[1] : $args->[2]);
    }
    if ($name eq 'ABS') {
        my $x = ev($args->[0]);
        return ref $x ? $x : abs $x;
    }
    if ($name eq 'ROUND') {
        my $x = ev($args->[0]);
        return $x if ref $x;
        my $d = ev($args->[1]);
        return $d if ref $d;
        my $k = int $d;                          # truncates toward zero
        return $NUM if abs($k) > 15;
        my $m = 10 ** abs($k);                    # exact: 10^15 < 2^53
        my $t = $k >= 0 ? abs($x) * $m + 0.5 : abs($x) / $m + 0.5;
        return $NUM unless finite($t);
        my $r = $k >= 0 ? POSIX::floor($t) / $m : POSIX::floor($t) * $m;
        return $x < 0 ? -$r : $r;
    }
    my $vs = arg_values($args);
    return $vs if ref $vs eq 'SCALAR';
    if ($name eq 'SUM' || $name eq 'AVG') {
        my $s = 0;
        $s += $_ for @$vs;
        if ($name eq 'AVG') {
            return $DIV0 unless @$vs;
            $s /= @$vs;
        }
        return finite($s) ? $s : $NUM;
    }
    return 0 unless @$vs;
    my $best = $vs->[0];
    if ($name eq 'MIN') {
        for (@$vs) { $best = $_ if $_ < $best }
    } else {
        for (@$vs) { $best = $_ if $_ > $best }
    }
    return $best;
}

# Kahn's algorithm over the formula cells.
my @waiting = (0) x $n;
my @users;
for my $i (0 .. $n - 1) {
    next unless $ast[$i];
    for my $j (@{ $deps[$i] }) {
        next unless $ast[$j];                    # constants are ready from the start
        $waiting[$i]++;
        push @{ $users[$j] }, $i;
    }
}
my @ready = grep { $ast[$_] && !$waiting[$_] } 0 .. $n - 1;
while (@ready) {
    my $i = shift @ready;
    $values[$i] = ev($ast[$i]);
    for my $u (@{ $users[$i] || [] }) {
        push @ready, $u unless --$waiting[$u];
    }
}
my $cycles = 0;
for my $i (0 .. $n - 1) {
    next if defined $values[$i];
    $values[$i] = $CYCLE;
    $cycles++;
}

sub fmt {
    my ($v) = @_;
    return $$v if ref $v;
    return '0' if $v == 0;                       # also for -0
    return sprintf('%.10g', $v);
}

my $errors = grep { ref } @values;
my @out = ("cells=$n", "formulas=$formulas", "errors=$errors", "cycles=$cycles");
for (my $i = 0; $i < $n; $i += 97) {
    push @out, "cell $refs[$i] " . fmt($values[$i]);
}
my %by_col;
push @{ $by_col{ $cols[$_] } }, $_ for 0 .. $n - 1;
for my $c (sort { $a <=> $b } keys %by_col) {
    my ($s, $errs) = (0, 0);
    for my $i (sort { $rows[$a] <=> $rows[$b] } @{ $by_col{$c} }) {
        if (ref $values[$i]) { $errs++ } else { $s += $values[$i] }
    }
    push @out, 'col ' . col_name($c) . ' ' . fmt($s) . " $errs";
}
binmode(STDOUT);
print join("\n", @out), "\n";
