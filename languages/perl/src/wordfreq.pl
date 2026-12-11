#!/usr/bin/perl
# Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
#
# Approach: read the file line by line in :raw mode (a newline always separates words, so no
# word spans two lines), lower-case each line with lc and pull out words with the global match
# /[a-z]+/g in list context, counting them in a hash. The sort comparator orders by count
# descending, then word ascending; cmp is byte-wise because no locale pragma is in effect.
use strict;
use warnings;

my $path = $ARGV[0] // die "usage: wordfreq.pl path\n";
open(my $fh, '<:raw', $path) or die "cannot open $path: $!\n";
my %counts;
my $total = 0;
while (my $line = <$fh>) {
    for my $w (lc($line) =~ /[a-z]+/g) {
        $counts{$w}++;
        $total++;
    }
}
close($fh);

my @top = sort { $counts{$b} <=> $counts{$a} || $a cmp $b } keys %counts;
splice(@top, 10) if @top > 10;

my $out = "total=$total\nunique=" . scalar(keys %counts) . "\n";
$out .= "$_ $counts{$_}\n" for @top;
print $out;
