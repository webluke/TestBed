#!/usr/bin/perl
# Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
#
# Compress::Raw::Zlib (core since 5.10) is Perl's binding to zlib. The gzip header is parsed by
# hand to get FNAME, then the raw deflate stream (-WindowBits => -MAX_WBITS) is inflated in 1 MiB
# input chunks; -CRC32 => 1 has zlib keep the CRC-32 of the output as a verification step (the CRC
# loop itself is what fileio measures). total_in() tells where the deflate data ended, so the
# 8-byte trailer (CRC-32, size mod 2^32, little-endian) is read from there and compared.
# IO::Uncompress::Gunzip (also core) would do the header and trailer itself, but is a pure-Perl
# layer on top of this module and does not verify the trailer unless Strict is set.
use strict;
use warnings;

use Compress::Raw::Zlib;

use constant { FHCRC => 2, FEXTRA => 4, FNAME => 8, FCOMMENT => 16, CHUNK => 1 << 20 };

my $path = shift @ARGV;
die "usage: gunzip.pl input\n" unless defined $path;
open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
my $data = do { local $/; <$in> };
close($in);

die "not a gzip/deflate file\n" unless substr($data, 0, 3) eq "\x1f\x8b\x08";
my $flags = ord substr($data, 3, 1);
my $pos = 10;
$pos += 2 + unpack('v', substr($data, $pos, 2)) if $flags & FEXTRA;
my $name = '';
if ($flags & FNAME) {
    my $end = index($data, "\0", $pos);
    $name = substr($data, $pos, $end - $pos);
    $pos = $end + 1;
}
$pos = index($data, "\0", $pos) + 1 if $flags & FCOMMENT;
$pos += 2 if $flags & FHCRC;

my ($inflater, $status) = Compress::Raw::Zlib::Inflate->new(-WindowBits => -MAX_WBITS, -CRC32 => 1);
die "inflateInit failed: $status\n" unless $status == Z_OK;
my ($size, $lines) = (0, 0);
for (my $start = $pos; $start < length $data; $start += CHUNK) {
    my $chunk = substr($data, $start, CHUNK);
    $status = $inflater->inflate($chunk, my $out);
    die "inflate failed: $status\n" unless $status == Z_OK || $status == Z_STREAM_END;
    $size += length $out;
    $lines += ($out =~ tr/\n//);
    last if $status == Z_STREAM_END;
}
die "truncated deflate stream\n" unless $status == Z_STREAM_END;

my ($want_crc, $want_size) = unpack('V V', substr($data, $pos + $inflater->total_in(), 8));
die "gzip trailer mismatch\n" unless $want_crc == $inflater->crc32() && $want_size == $size % 4294967296;

print "name=$name\n";
print "bytes=$size\n";
print "lines=$lines\n";
printf "crc32=%08x\n", $want_crc;
