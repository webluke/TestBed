#!/usr/bin/perl
# Task: sort - generate N LCG integers into a Perl array, sort with the built-in sort, print stats.
#
# sort { $a <=> $b } is Perl's standard numeric sort (a merge sort); perl recognises this exact
# comparator block and uses a built-in C comparison instead of calling the block per compare.
use strict;
use warnings;

use constant MOD => 2147483647;

my $n = int($ARGV[0] // die "usage: sort.pl N\n");
my $state = 12345;
my @values;
for (1 .. $n) {
    $state = ($state * 48271) % MOD;
    push @values, $state;
}
@values = sort { $a <=> $b } @values;    # sorted in place (perl optimises @x = sort @x)

my $checksum = 0;                        # stays below 2^53, inside Perl's 64-bit integers
for my $i (0 .. $#values) {
    $checksum += ($values[$i] % 1000) * ($i % 1000);
}
print "min=$values[0]\n";
print "max=$values[-1]\n";
print "median=$values[int($n / 2)]\n";
print "checksum=$checksum\n";
