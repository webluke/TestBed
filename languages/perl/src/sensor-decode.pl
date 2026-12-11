#!/usr/bin/perl
# Task: sensor-decode - decode a binary sensor packet stream with resynchronisation.
#
# The file is read with sysread in 64 KiB chunks and appended to a small rolling buffer; consumed
# bytes are cut off the front before each read, so at most one chunk plus one packet is held.
# The scan follows the spec's rule exactly: at each position a 0xA5 byte starts a candidate that
# is either valid (taken whole) or rejected as bad header / truncated / bad CRC (skip one byte).
# index() jumps over runs without a sync byte. The CRC-16/CCITT-FALSE is hand-written and
# table-driven over the bytes from unpack('C*'); payload fields are decoded with unpack's
# little-endian templates (s< = int16, l< = int32, S< = uint16). Perl integers are 64-bit, so
# the sums are exact; all statistics use integer arithmetic only.
use strict;
use warnings;

my $path = shift @ARGV;
die "usage: sensor-decode.pl input\n" unless defined $path;

use constant CHUNK      => 65536;
use constant MAX_PACKET => 3 + 8 + 2;
my %PAYLOAD_LEN = (1 => 2, 2 => 6, 3 => 8, 4 => 2);
my $SYNC = "\xA5";

my @TABLE;
for my $n (0 .. 255) {
    my $c = $n << 8;
    for (1 .. 8) {
        $c = ($c & 0x8000) ? (($c << 1) ^ 0x1021) : ($c << 1);
    }
    push @TABLE, $c & 0xFFFF;
}

# Per field: [min, max, sum].
sub new_stat { [undef, undef, 0] }
sub add_stat {
    my ($s, $v) = @_;
    $s->[0] = $v if !defined $s->[0] || $v < $s->[0];
    $s->[1] = $v if !defined $s->[1] || $v > $s->[1];
    $s->[2] += $v;
}
# sum / count rounded half away from zero.
sub mean {
    my ($s, $n) = @_;
    use integer;                     # exact 64-bit division (the values are below 2^54)
    my $q = (2 * abs($s->[2]) + $n) / (2 * $n);
    return $s->[2] < 0 ? -$q : $q;
}
# An integer in units of 10**-$d as text, e.g. (-5, 2) -> "-0.05".
sub fixed {
    my ($v, $d) = @_;
    my $digits = sprintf('%0*d', $d + 1, abs $v);
    return ($v < 0 ? '-' : '') . substr($digits, 0, -$d) . '.' . substr($digits, -$d);
}

my %count = (1 => 0, 2 => 0, 3 => 0, 4 => 0);
my $temp    = new_stat();
my $battery = new_stat();
my @accel   = (new_stat(), new_stat(), new_stat());
my @gps     = (new_stat(), new_stat());
my ($total, $bad_header, $bad_crc, $truncated, $gaps, $skipped) = (0) x 6;
my $in_gap = 0;

open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
my $buf = '';
my $pos = 0;
my $eof = 0;
while (1) {
    # Keep at least one whole packet of look-ahead unless the file has ended.
    if (!$eof && length($buf) - $pos < MAX_PACKET) {
        substr($buf, 0, $pos, '');
        $pos = 0;
        my $got = sysread($in, $buf, CHUNK, length $buf);
        die "read failed: $!\n" unless defined $got;
        if ($got) {
            $total += $got;
            next;
        }
        $eof = 1;
    }
    my $len = length $buf;
    last if $pos >= $len;
    if (substr($buf, $pos, 1) ne $SYNC) {
        my $next = index($buf, $SYNC, $pos);
        $next = $len if $next < 0;
        $gaps++, $in_gap = 1 unless $in_gap;
        $skipped += $next - $pos;
        $pos = $next;
        next;
    }
    # Candidate packet at $pos.
    my $avail = $len - $pos;
    my ($type, $plen);
    my $ok = 0;
    if ($avail < 3) {
        $truncated++;
    } else {
        ($type, $plen) = unpack('C2', substr($buf, $pos + 1, 2));
        my $want = $PAYLOAD_LEN{$type};
        if (!defined $want || $want != $plen) {
            $bad_header++;
        } elsif ($avail < 3 + $plen + 2) {
            $truncated++;
        } else {
            my $crc = 0xFFFF;
            for my $b (unpack('C*', substr($buf, $pos + 1, 2 + $plen))) {
                $crc = (($crc << 8) & 0xFFFF) ^ $TABLE[($crc >> 8) ^ $b];
            }
            if ($crc != unpack('n', substr($buf, $pos + 3 + $plen, 2))) {
                $bad_crc++;
            } else {
                $ok = 1;
            }
        }
    }
    unless ($ok) {
        $gaps++, $in_gap = 1 unless $in_gap;
        $skipped++;
        $pos++;
        next;
    }
    $count{$type}++;
    my $payload = substr($buf, $pos + 3, $plen);
    if ($type == 1) {
        add_stat($temp, unpack('s<', $payload));
    } elsif ($type == 2) {
        my ($x, $y, $z) = unpack('s<3', $payload);
        add_stat($accel[0], $x);
        add_stat($accel[1], $y);
        add_stat($accel[2], $z);
    } elsif ($type == 3) {
        my ($lat, $lon) = unpack('l<2', $payload);
        add_stat($gps[0], $lat);
        add_stat($gps[1], $lon);
    } else {
        add_stat($battery, unpack('S<', $payload));
    }
    $pos += 3 + $plen + 2;
    $in_gap = 0;
}
close($in);

sub triple {
    my ($s, $n, $conv) = @_;
    return join('/', map { $conv->($_) } $s->[0], $s->[1], mean($s, $n));
}
my $plain = sub { $_[0] };
my $deg7  = sub { fixed($_[0], 7) };

my @out = ("bytes=$total", 'packets=' . ($count{1} + $count{2} + $count{3} + $count{4}));
my $n = $count{1};
push @out, "temperature count=$n"
    . ($n ? ' min=' . fixed($temp->[0], 2) . ' max=' . fixed($temp->[1], 2) . ' mean=' . fixed(mean($temp, $n), 2) : '');
$n = $count{2};
push @out, "accel count=$n"
    . ($n ? ' x=' . triple($accel[0], $n, $plain) . ' y=' . triple($accel[1], $n, $plain) . ' z=' . triple($accel[2], $n, $plain) : '');
$n = $count{3};
push @out, "gps count=$n"
    . ($n ? ' lat=' . triple($gps[0], $n, $deg7) . ' lon=' . triple($gps[1], $n, $deg7) : '');
$n = $count{4};
push @out, "battery count=$n"
    . ($n ? " min=$battery->[0] max=$battery->[1] mean=" . mean($battery, $n) : '');
push @out, "bad_header=$bad_header", "bad_crc=$bad_crc", "truncated=$truncated", "gaps=$gaps", "skipped_bytes=$skipped";
print join("\n", @out), "\n";
