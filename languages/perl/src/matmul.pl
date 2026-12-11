#!/usr/bin/perl
# Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
#
# Approach: arrays of array references (Perl's 2-D arrays). B is transposed first so the inner
# product walks two rows in step (i-j-k order on A and B^T). The LCG product stays below 2^47,
# so it is exact in Perl's 64-bit integers (IV).
use strict;
use warnings;

use constant MOD => 2147483647;

my $n = int($ARGV[0] // die "usage: matmul.pl n\n");
my $state = 42;

# Fills an n x n matrix in row-major order from the shared LCG state.
sub fill {
    my @m;
    for my $i (0 .. $n - 1) {
        my @row;
        for my $j (0 .. $n - 1) {
            $state = ($state * 48271) % MOD;
            push @row, $state / 2147483647.0;
        }
        push @m, \@row;
    }
    return \@m;
}

my $ma = fill();
my $mb = fill();
my @bt = map { my $j = $_; [map { $_->[$j] } @$mb] } 0 .. $n - 1;    # bt[j] = column j of B

my ($trace, $total) = (0.0, 0.0);
my $last = $n - 1;
for my $i (0 .. $last) {
    my $arow = $ma->[$i];
    for my $j (0 .. $last) {
        my $bcol = $bt[$j];
        my $s = 0.0;
        $s += $arow->[$_] * $bcol->[$_] for 0 .. $last;
        $trace += $s if $i == $j;
        $total += $s;
    }
}
printf "trace=%.6f\n", $trace;
printf "sum=%.6f\n", $total;
