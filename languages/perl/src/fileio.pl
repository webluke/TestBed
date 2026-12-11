#!/usr/bin/perl
# Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
#
# The CRC is computed in Perl (not Digest::CRC or String::CRC32, which are not core anyway) so
# this measures the language's byte loop. Both handles are in :raw mode so no CRLF or encoding
# layer touches the bytes. unpack('C*') turns each chunk into a list of byte values. Perl's
# integers are 64-bit, so the unsigned 32-bit CRC fits and >> is a logical shift on it (no
# "use integer", which would make the operators signed).
use strict;
use warnings;

use constant CHUNK => 65536;

my ($src, $dst) = @ARGV;
die "usage: fileio.pl input output\n" unless defined $dst;

# 256-entry table for the reflected IEEE polynomial 0xEDB88320
my @table;
for my $n (0 .. 255) {
    my $c = $n;
    $c = ($c & 1) ? (0xEDB88320 ^ ($c >> 1)) : ($c >> 1) for 1 .. 8;
    push @table, $c;
}

open(my $in, '<:raw', $src) or die "cannot open $src: $!\n";
open(my $out, '>:raw', $dst) or die "cannot create $dst: $!\n";
my $crc = 0xFFFFFFFF;
my $total = 0;
while (1) {
    my $got = read($in, my $chunk, CHUNK);
    die "read failed: $!\n" unless defined $got;
    last if $got == 0;
    $crc = $table[($crc ^ $_) & 0xFF] ^ ($crc >> 8) for unpack('C*', $chunk);
    print {$out} $chunk or die "write failed: $!\n";
    $total += $got;
}
close($in);
close($out) or die "close failed: $!\n";
$crc ^= 0xFFFFFFFF;
print "bytes=$total\n";
printf "crc32=%08x\n", $crc;
