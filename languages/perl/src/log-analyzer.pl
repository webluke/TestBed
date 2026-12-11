#!/usr/bin/perl
# Task: log-analyzer - web access log analysis (combined log format + response time).
#
# Streams the log line by line and matches every line with Perl's own regex engine against the
# spec's expression, anchored with \A ... \z (so a stray "\n" can't satisfy $) and with /a so
# \d and \S stay ASCII. Lines that don't match, or whose month is not a real month name, are
# malformed. Per-URL response times are kept in arrays (needed for the exact nearest-rank p95);
# everything else is counters in hashes. Sorting uses cmp, which is byte order without
# `use locale`. Integer percentages use `use integer` division.
use strict;
use warnings;

my $path = shift @ARGV;
die "usage: log-analyzer.pl access.log\n" unless defined $path;

my $LINE = qr{\A(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)\z}a;
my %MONTH;
@MONTH{qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)} = map { sprintf '%02d', $_ } 1 .. 12;
use constant MIN_P95_REQUESTS => 20;

my ($lines, $malformed, $bytes) = (0, 0, 0);
my (%ips, %hours, %times);
my @status = (0) x 6;

open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
while (my $line = <$in>) {
    $lines++;
    chomp $line;
    my ($ip, $dd, $mon, $yyyy, $hh, $target, $status, $size, $us) =
        $line =~ $LINE ? ($1, $3, $4, $5, $6, $11, $13, $14, $17) : ();
    if (!defined $ip || !exists $MONTH{$mon}) {
        $malformed++;
        next;
    }
    $ips{$ip} = 1;
    $status[substr($status, 0, 1)]++;
    $bytes += $size unless $size eq '-';
    $hours{"$yyyy-$MONTH{$mon}-${dd}T$hh"}++;
    my $q = index($target, '?');
    push @{ $times{ $q < 0 ? $target : substr($target, 0, $q) } }, $us + 0;
}
close($in);

# count/total as a percentage with two decimals, rounded half-up, in integer arithmetic.
sub pct {
    my ($count, $total) = @_;
    use integer;
    my $h = $total ? ($count * 20000 + $total) / (2 * $total) : 0;
    return sprintf('%d.%02d', $h / 100, $h % 100);
}

my $requests = $lines - $malformed;
my @out = ("lines=$lines", "requests=$requests", "malformed=$malformed",
    'unique_ips=' . scalar(keys %ips), "bytes=$bytes");
push @out, "status ${_}xx $status[$_] " . pct($status[$_], $requests) for 1 .. 5;
push @out, "hour $_ $hours{$_}" for sort keys %hours;

my @by_count = sort { @{ $times{$b} } <=> @{ $times{$a} } or $a cmp $b } keys %times;
my $rank = 0;
push @out, 'top_count ' . ++$rank . ' ' . scalar(@{ $times{$_} }) . " $_" for grep { defined } @by_count[0 .. 9];

my @p95;
for my $url (keys %times) {
    my $n = @{ $times{$url} };
    next if $n < MIN_P95_REQUESTS;
    my @sorted = sort { $a <=> $b } @{ $times{$url} };
    my $at = do { use integer; (95 * $n + 99) / 100 - 1 };   # nearest rank: ceil(0.95 n), 0-based
    push @p95, [$sorted[$at], $n, $url];
}
@p95 = sort { $b->[0] <=> $a->[0] or $a->[2] cmp $b->[2] } @p95;
$rank = 0;
push @out, 'top_p95 ' . ++$rank . " $_->[0] $_->[1] $_->[2]" for grep { defined } @p95[0 .. 9];

binmode(STDOUT);
print join("\n", @out), "\n";
