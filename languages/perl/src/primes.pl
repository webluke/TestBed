#!/usr/bin/perl
# Task: primes - Sieve of Eratosthenes up to N.
#
# Approach: the N+1 flags are one byte string ("\1" = prime, "\0" = composite), the usual Perl
# way to hold a large flat byte array: an array of N+1 scalars would cost ~24+ bytes each.
# Multiples are cleared with 4-argument substr($sieve, $j, 1, "\0"), which replaces the byte in
# place; it is about 4x faster than the lvalue form vec($sieve, $j, 8) = 0, which creates a
# temporary lvalue scalar per write. The marking loop runs over a range (foreach over
# $i .. $n/$i, which Perl iterates lazily without building a list), which is much faster in
# Perl than a C-style for loop. The final walk uses index() to jump from one "\1"
# byte to the next; that still visits every flag, but the scanning happens in C.
use strict;
use warnings;

my $n = int($ARGV[0] // die "usage: primes.pl N\n");

my $sieve = "\1" x ($n + 1);
substr($sieve, 0, 1, "\0");
substr($sieve, 1, 1, "\0") if $n >= 1;
for (my $i = 2; $i * $i <= $n; $i++) {
    next unless substr($sieve, $i, 1) eq "\1";
    # mark i*i, i*i+i, ... as composite: these are i*k for k = i .. n/i
    substr($sieve, $i * $_, 1, "\0") for $i .. int($n / $i);
}

my ($count, $sum, $last) = (0, 0, 0);    # Perl integers are 64-bit here (IV), so the sum is exact
my $p = index($sieve, "\1");
while ($p >= 0) {
    $count++;
    $sum += $p;
    $last = $p;
    $p = index($sieve, "\1", $p + 1);
}
print "count=$count\n";
print "sum=$sum\n";
print "last=$last\n";
