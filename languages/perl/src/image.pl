#!/usr/bin/perl
# Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
#
# Approach: the file is slurped in :raw mode and the header parsed with a regex. To keep memory
# low (each Perl scalar costs ~24+ bytes), the grayscale image is stored as one packed byte row
# per line, unpacked on demand. The blur is separable: each gray row gets a horizontal 3-tap sum
# (clamped at the ends), then output row y is (hsum[y-1] + hsum[y] + hsum[y+1]) / 9 with the
# rows clamped at the top and bottom edges. This equals summing the 9 neighbours directly.
# Integer division is int($x / 9): $x is a small non-negative integer, so the double division
# followed by truncation is exact.
use strict;
use warnings;

my ($src, $dst) = @ARGV;
die "usage: image.pl input.ppm output.pgm\n" unless defined $dst;

open(my $fh, '<:raw', $src) or die "cannot open $src: $!\n";
my $data = do { local $/; <$fh> };
close($fh);

# Header: "P6" <ws> width <ws> height <ws> maxval <single ws> pixels
$data =~ /\A\s*(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s/g or die "bad PPM header\n";
die "not a binary PPM\n" unless $1 eq 'P6';
my ($w, $h) = ($2, $3);
my $pos = pos($data);

# grayscale, one packed row of bytes per image line
my @gray;
for my $y (0 .. $h - 1) {
    my @rgb = unpack('C*', substr($data, $pos + $y * $w * 3, $w * 3));
    my @g;
    for (my $k = 0; $k < @rgb; $k += 3) {
        push @g, int((299 * $rgb[$k] + 587 * $rgb[$k + 1] + 114 * $rgb[$k + 2]) / 1000);
    }
    push @gray, pack('C*', @g);
}
undef $data;

# horizontal 3-tap sum of gray row y, edges clamped
sub hsum_row {
    my @g = unpack('C*', $gray[$_[0]]);
    my @s;
    for my $x (0 .. $#g) {
        push @s, $g[$x > 0 ? $x - 1 : 0] + $g[$x] + $g[$x < $#g ? $x + 1 : $#g];
    }
    return \@s;
}

open(my $out, '>:raw', $dst) or die "cannot create $dst: $!\n";
print {$out} "P5\n$w $h\n255\n";
my ($sum, $weighted, $i) = (0, 0, 0);
my ($up, $mid) = (hsum_row(0), hsum_row(0));
for my $y (0 .. $h - 1) {
    my $down = $y < $h - 1 ? hsum_row($y + 1) : $mid;
    my @row;
    for my $x (0 .. $w - 1) {
        my $v = int(($up->[$x] + $mid->[$x] + $down->[$x]) / 9);
        push @row, $v;
        $sum += $v;
        $weighted += $v * ($i++ % 251 + 1);
    }
    print {$out} pack('C*', @row);
    ($up, $mid) = ($mid, $down);
}
close($out) or die "close failed: $!\n";

print "width=$w\n";
print "height=$h\n";
print "sum=$sum\n";
print "weighted=$weighted\n";
