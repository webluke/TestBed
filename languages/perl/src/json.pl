#!/usr/bin/perl
# Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
#
# Parsing: a small recursive-descent JSON parser written here, driven by anchored regexes
# (\G with /gc) on one character string, so whole runs of plain string characters, whitespace
# and numbers are consumed by the regex engine instead of one Perl op per character. It accepts
# any RFC 8259 document: objects, arrays, strings with every escape incl. surrogate pairs,
# numbers, true/false/null. The input is decoded from UTF-8 first, so strings are Perl character
# strings, length() of a note is its code-point count, and cmp compares code points (the spec's
# city order). true/false become 1/0, null becomes undef.
#
# Why not JSON::PP, the JSON module in core Perl since 5.14? It was the first choice, but on this
# input it is unusable: JSON::PP 4.18 (the version in perl 5.42) checks each non-ASCII byte with
# substr($text, $at - 1), which copies the whole rest of the input every time, so the 26 MB
# default input is quadratic (hours); and even with that sidestepped, decoding the 26 MB file
# crashes Strawberry Perl 5.42.3 in about half the runs ("Attempt to free unreferenced scalar",
# "Modification of a read-only value attempted", segfault), with JSON::PP 4.18 and 4.06 alike.
# The faster JSON::XS / Cpanel::JSON::XS are CPAN modules, not core. Writing the (small) output
# uses JSON::PP's encoder.
use strict;
use warnings;

use JSON::PP;

my %UNESCAPE = ('"' => '"', '\\' => '\\', '/' => '/', b => "\b", f => "\f", n => "\n", r => "\r", t => "\t");

# Parses a JSON text (a character string) and returns the Perl data structure.
sub parse_json {
    my ($text) = @_;
    pos($text) = 0;
    my $value = parse_value(\$text);
    $text =~ /\G[ \t\r\n]*\z/gc or die "unexpected data after JSON value at offset " . pos($text) . "\n";
    return $value;
}

sub parse_value {
    my ($t) = @_;                           # reference to the text; pos($$t) is the cursor
    $$t =~ /\G[ \t\r\n]*/gc;
    return parse_string($t) if $$t =~ /\G"/gc;
    if ($$t =~ /\G\{[ \t\r\n]*/gc) {
        my %object;
        return \%object if $$t =~ /\G\}/gc;
        while (1) {
            $$t =~ /\G[ \t\r\n]*"/gc or die "expected object key at offset " . pos($$t) . "\n";
            my $key = parse_string($t);
            $$t =~ /\G[ \t\r\n]*:/gc or die "expected ':' at offset " . pos($$t) . "\n";
            $object{$key} = parse_value($t);
            $$t =~ /\G[ \t\r\n]*/gc;
            next if $$t =~ /\G,/gc;
            return \%object if $$t =~ /\G\}/gc;
            die "expected ',' or '}' at offset " . pos($$t) . "\n";
        }
    }
    if ($$t =~ /\G\[[ \t\r\n]*/gc) {
        my @array;
        return \@array if $$t =~ /\G\]/gc;
        while (1) {
            push @array, parse_value($t);
            $$t =~ /\G[ \t\r\n]*/gc;
            next if $$t =~ /\G,/gc;
            return \@array if $$t =~ /\G\]/gc;
            die "expected ',' or ']' at offset " . pos($$t) . "\n";
        }
    }
    return 0 + $1 if $$t =~ /\G(-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)/gc;
    return 1 if $$t =~ /\Gtrue/gc;
    return 0 if $$t =~ /\Gfalse/gc;
    return undef if $$t =~ /\Gnull/gc;
    die "unexpected character at offset " . pos($$t) . "\n";
}

# Called after the opening quote; returns the decoded string and leaves the cursor after the closing quote.
sub parse_string {
    my ($t) = @_;
    my $s = '';
    while (1) {
        $$t =~ /\G([^"\\\x00-\x1f]*)/gc;
        $s .= $1;
        return $s if $$t =~ /\G"/gc;
        if ($$t =~ /\G\\u([0-9a-fA-F]{4})/gc) {
            my $cp = hex $1;
            if ($cp >= 0xD800 && $cp <= 0xDBFF && $$t =~ /\G\\u([dD][c-fC-F][0-9a-fA-F]{2})/gc) {
                $cp = 0x10000 + (($cp - 0xD800) << 10) + (hex($1) - 0xDC00);    # surrogate pair
            }
            $s .= chr $cp;
        } elsif ($$t =~ /\G\\(["\\\/bfnrt])/gc) {
            $s .= $UNESCAPE{$1};
        } else {
            die "invalid string at offset " . pos($$t) . "\n";
        }
    }
}

my ($src, $dst) = @ARGV;
die "usage: json.pl input output\n" unless defined $dst;

open(my $in, '<:raw', $src) or die "cannot open $src: $!\n";
my $text = do { local $/; <$in> };
close($in);
utf8::decode($text) or die "$src is not valid UTF-8\n";
my $records = parse_json($text)->{records};

my ($active, $score_sum, $note_cp) = (0, 0, 0);
my (%tags, %cities);
for my $r (@$records) {
    $active++ if $r->{active};
    $score_sum += $r->{score};
    $tags{$_} = 1 for @{ $r->{tags} };
    $note_cp += length($r->{notes}) if defined $r->{notes};
    $cities{ $r->{address}{city} }++;
}
my @top = sort { $cities{$b} <=> $cities{$a} || $a cmp $b } keys %cities;
splice(@top, 5) if @top > 5;

my @picked = sort { $b->{score} <=> $a->{score} || $a->{id} <=> $b->{id} }
             grep { $_->{active} && $_->{score} >= 90 } @$records;
my @out = map { { id => $_->{id}, name => $_->{name}, city => $_->{address}{city}, score => $_->{score} } } @picked;
open(my $fh, '>:raw', $dst) or die "cannot create $dst: $!\n";
print {$fh} JSON::PP->new->utf8->encode(\@out) or die "write failed: $!\n";
close($fh) or die "close failed: $!\n";

binmode(STDOUT, ':encoding(UTF-8)');
print "records=", scalar(@$records), "\n";
print "active=$active\n";
printf "score_sum=%.2f\n", $score_sum;
print "unique_tags=", scalar(keys %tags), "\n";
print "note_codepoints=$note_cp\n";
print "city=$_ $cities{$_}\n" for @top;
