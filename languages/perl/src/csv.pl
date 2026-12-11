#!/usr/bin/perl
# Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
#
# Perl's core distribution has no CSV reader (Text::CSV and Text::CSV_XS are CPAN modules), so
# this is a small RFC 4180 parser: the whole file is read as raw bytes and one anchored regex
# (\G with /gc) consumes a field at a time - either a quoted field, in which "" stands for one "
# and commas and line breaks are literal, or an unquoted run of anything but , " CR LF - together
# with the separator that follows it (a comma ends the field, CRLF/LF/CR or end of input ends the
# record). Strings stay bytes, so sort and cmp are byte order. Money is kept in integer cents.
use strict;
use warnings;

my $path = shift @ARGV;
die "usage: csv.pl input\n" unless defined $path;
open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
my $data = do { local $/; <$in> };
close($in);

my ($rows, $multiline) = (0, 0);
my (%by_cat, %by_customer);          # category -> [rows, quantity, revenue]; customer -> revenue
my ($ci, $qi, $pi, $ui, $mi);        # column indexes, taken from the header
my @rec;

sub record {
    my ($fields) = @_;
    unless (defined $ci) {
        my %col;
        @col{@$fields} = (0 .. $#$fields);
        ($ci, $qi, $pi, $ui, $mi) = @col{qw(category quantity unit_price customer comment)};
        return;
    }
    $rows++;
    $multiline++ if $fields->[$mi] =~ /[\r\n]/;
    my $qty = $fields->[$qi];
    my ($whole, $frac) = split /\./, $fields->[$pi];
    my $revenue = $qty * ($whole * 100 + $frac);
    my $agg = $by_cat{ $fields->[$ci] } ||= [0, 0, 0];
    $agg->[0]++;
    $agg->[1] += $qty;
    $agg->[2] += $revenue;
    $by_customer{ $fields->[$ui] } += $revenue;
}

my $len = length $data;
pos($data) = 0;
while (pos($data) < $len) {
    $data =~ /\G(?:"([^"]*(?:""[^"]*)*)"|([^,"\r\n]*))(,|\r\n|\n|\r|\z)/gc
        or die "malformed CSV at byte " . pos($data) . "\n";
    my ($quoted, $plain, $sep) = ($1, $2, $3);     # copy now: the s/// below resets $1..$3
    push @rec, defined $quoted ? $quoted =~ s/""/"/gr : $plain;
    if ($sep eq ',') {
        push @rec, '' if pos($data) == $len;    # trailing comma at end of input: one more empty field
        next unless pos($data) == $len;
    }
    record(\@rec);
    @rec = ();
}

sub money { my $c = shift; sprintf('%d.%02d', ($c - $c % 100) / 100, $c % 100) }

print "rows=$rows\n";
print "multiline=$multiline\n";
for my $cat (sort keys %by_cat) {
    my ($n, $q, $r) = @{ $by_cat{$cat} };
    print "$cat|$n|$q|", money($r), "\n";
}
my ($best) = sort { $by_customer{$b} <=> $by_customer{$a} || $a cmp $b } keys %by_customer;
print "top_customer=$best|", money($by_customer{$best}), "\n";
