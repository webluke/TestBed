#!/usr/bin/perl
# Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
# maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
#
# Third-party variant "gui-prima": Prima 1.78 (CPAN). The pixel maths is plain Perl:
#   * brightness +20 and contrast x1.2 are one 256-entry tone curve applied to the whole pixel
#     string with tr/// (built once with eval, one byte -> one byte);
#   * the blur is separable on the interleaved RGB rows: each row is padded with two copies of its
#     edge pixels (the horizontal clamp), then h = p[i] + 4p[i+3] + 6p[i+6] + 4p[i+9] + p[i+12]
#     (sums up to 4080); the vertical pass combines five of those rows, with the row index clamped
#     at the top and bottom, as (a + 4b + 6c + 4d + e + 128) >> 8. All integers, so exact.
# Every step runs over the whole image; only the crop rectangle's bytes are kept afterwards.
# Display: a Prima::Image (im::RGB, stored as B,G,R bytes, bottom-up; the rows are handed over
# top-down with the reverse flag) painted 1:1 by the window's onPaint with put_image. The centre
# pixel is read back from that Prima::Image with ->pixel (y counted from the bottom in Prima).
use strict;
use warnings;
use Prima qw(Application);

die "usage: photo-edit.pl input.ppm output.ppm x y w h\n" unless @ARGV == 6;
my ($src, $dst, $cx, $cy, $cw, $ch) = @ARGV;

open(my $fh, '<:raw', $src) or die "cannot open $src: $!\n";
my $data = do { local $/; <$fh> };
close($fh);
$data =~ /\A\s*(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s/g or die "bad PPM header\n";
die "not a binary PPM\n" unless $1 eq 'P6';
my ($w, $h) = ($2, $3);
my $pixels = substr($data, pos($data), $w * $h * 3);
undef $data;

# Brightness +20, then contrast x1.2 around 128: one lookup table, applied with tr///.
my @curve = map {
    my $v = $_ + 20;
    $v = 255 if $v > 255;
    my $t = 6 * $v - 128;
    $t <= 0 ? 0 : ($t / 5 >= 255 ? 255 : int($t / 5));
} 0 .. 255;
my $tone = eval sprintf('sub { $_[0] =~ tr/%s/%s/ }',
    join('', map { sprintf '\\x%02x', $_ } 0 .. 255),
    join('', map { sprintf '\\x%02x', $curve[$_] } 0 .. 255)) or die $@;
$tone->($pixels);

# Horizontal pass of row y: array of 3w sums, edge pixels repeated twice on each side.
my $rowlen = $w * 3;
sub hpass {
    my $row = substr($pixels, $_[0] * $rowlen, $rowlen);
    my @p = unpack('C*', substr($row, 0, 3) x 2 . $row . substr($row, -3) x 2);
    return [map { $p[$_] + 4 * $p[$_ + 3] + 6 * $p[$_ + 6] + 4 * $p[$_ + 9] + $p[$_ + 12] } 0 .. $rowlen - 1];
}

my @hrows = map { hpass($_ < 0 ? 0 : $_) } -2 .. 2;        # rows y-2 .. y+2 for y = 0
my @crop;                                                    # packed RGB rows of the crop
for my $y (0 .. $h - 1) {
    my ($r0, $r1, $r2, $r3, $r4) = @hrows;
    my $out = pack('C*', map { ($r0->[$_] + 4 * $r1->[$_] + 6 * $r2->[$_] + 4 * $r3->[$_] + $r4->[$_] + 128) >> 8 } 0 .. $rowlen - 1);
    push @crop, substr($out, $cx * 3, $cw * 3) if $y >= $cy && $y < $cy + $ch;
    shift @hrows;
    my $next = $y + 3;
    push @hrows, hpass($next < $h ? $next : $h - 1);
}

# Per-channel sums and the output file.
my @sum = (0, 0, 0);
for my $row (@crop) {
    my @v = unpack('C*', $row);
    for (my $i = 0; $i < @v; $i += 3) {
        $sum[0] += $v[$i];
        $sum[1] += $v[$i + 1];
        $sum[2] += $v[$i + 2];
    }
}
open(my $out, '>:raw', $dst) or die "cannot create $dst: $!\n";
print {$out} "P6\n$cw $ch\n255\n", @crop or die "write failed: $!\n";
close($out) or die "close failed: $!\n";

# Show it: B,G,R bytes, rows top-down (reverse => 1), no padding (lineSize).
my $bgr = join('', @crop);
$bgr =~ s/(.)(.)(.)/$3$2$1/gs;
my $image = Prima::Image->new(width => $cw, height => $ch, type => im::RGB);
$image->set(data => $bgr, lineSize => $cw * 3, reverse => 1);
undef $bgr;

my $painted = 0;
my $win = Prima::MainWindow->new(
    text    => 'Photo',
    size    => [$cw, $ch],
    onPaint => sub { my ($self, $canvas) = @_; $canvas->put_image(0, 0, $image); $painted = 1 },
);
$win->show;
$::application->yield(1) until $painted;

my ($px, $py) = (int($cw / 2), int($ch / 2));
my $rgb = $image->pixel($px, $ch - 1 - $py);
print 'window=', $win->text, "\n";
print "width=$cw\nheight=$ch\n";
print "sum_r=$sum[0]\nsum_g=$sum[1]\nsum_b=$sum[2]\n";
printf "center=%d,%d:%d,%d,%d\n", $px, $py, ($rgb >> 16) & 255, ($rgb >> 8) & 255, $rgb & 255;
STDOUT->flush;

# Screenshot hold (bench shots only): keep the event loop running for BENCH_HOLD_MS.
if (($ENV{BENCH_HOLD_MS} // '') =~ /\A\d+\z/) {
    Prima::Timer->new(timeout => $ENV{BENCH_HOLD_MS}, onTick => sub { $::application->close })->start;
    Prima->run;
}
$win->destroy;
exit 0;
