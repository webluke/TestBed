#!/usr/bin/perl
# Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
#
# Third-party variant "image-imager": Imager 1.041 (CPAN) decodes the PPM (its built-in PNM
# reader, Imager->read with type => 'pnm') and hands out the pixels one row at a time with
# getsamples (8-bit samples, packed). Grayscale, the blur and the PGM are the stdlib row's code:
# Imager's own convert/filter steps round differently from the spec (floating point), and its PNM
# writer always adds a "#CREATOR: Imager" comment line, so the header and bytes are written by hand.
# The grayscale image is one packed byte row per line; the blur is separable: each gray row gets a
# horizontal 3-tap sum (clamped at the ends), then output row y is (hsum[y-1] + hsum[y] +
# hsum[y+1]) / 9 with the rows clamped at the top and bottom edges. int($x / 9) is exact here.
use strict;
use warnings;
use Imager;

my ($src, $dst) = @ARGV;
die "usage: image.pl input.ppm output.pgm\n" unless defined $dst;

my $img = Imager->new;
$img->read(file => $src, type => 'pnm') or die 'cannot read ', $src, ': ', $img->errstr, "\n";
my ($w, $h) = ($img->getwidth, $img->getheight);

# grayscale, one packed row of bytes per image line
my @gray;
for my $y (0 .. $h - 1) {
    my @rgb = unpack('C*', scalar $img->getsamples(y => $y, channels => [0, 1, 2], type => '8bit'));
    my @g;
    for (my $k = 0; $k < @rgb; $k += 3) {
        push @g, int((299 * $rgb[$k] + 587 * $rgb[$k + 1] + 114 * $rgb[$k + 2]) / 1000);
    }
    push @gray, pack('C*', @g);
}
undef $img;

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
