#!/usr/bin/perl
# Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
#
# Third-party variant "data-xs": Text::CSV_XS 1.65 (CPAN, C/XS) instead of the hand-written \G
# regex parser of the standard-library row. binary => 1 allows the quoted line breaks, and
# decode_utf8 => 0 keeps fields as bytes (the module decodes UTF-8 by default); the end of
# line (CRLF here) is detected by the module. Fields are read through bind_columns into lexicals,
# the module's fastest interface. The file is read as raw bytes, so sort and cmp are byte order.
# Money is kept in integer cents.
use strict;
use warnings;

use Text::CSV_XS;

my $path = shift @ARGV;
die "usage: csv.pl input\n" unless defined $path;
open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";

my $csv = Text::CSV_XS->new({ binary => 1, decode_utf8 => 0, auto_diag => 2 });
my $header = $csv->getline($in) or die "empty file\n";
my %col;
@col{@$header} = (0 .. $#$header);
my @f;
$csv->bind_columns(\(@f[0 .. $#$header]));
my ($ci, $qi, $pi, $ui, $mi) = @col{qw(category quantity unit_price customer comment)};

my ($rows, $multiline) = (0, 0);
my (%by_cat, %by_customer);          # category -> [rows, quantity, revenue]; customer -> revenue
while ($csv->getline($in)) {
    $rows++;
    $multiline++ if $f[$mi] =~ /[\r\n]/;
    my $qty = $f[$qi];
    my ($whole, $frac) = split /\./, $f[$pi];
    my $revenue = $qty * ($whole * 100 + $frac);
    my $agg = $by_cat{ $f[$ci] } ||= [0, 0, 0];
    $agg->[0]++;
    $agg->[1] += $qty;
    $agg->[2] += $revenue;
    $by_customer{ $f[$ui] } += $revenue;
}
$csv->eof or $csv->error_diag;
close($in);

sub money { my $c = shift; sprintf('%d.%02d', ($c - $c % 100) / 100, $c % 100) }

print "rows=$rows\n";
print "multiline=$multiline\n";
for my $cat (sort keys %by_cat) {
    my ($n, $q, $r) = @{ $by_cat{$cat} };
    print "$cat|$n|$q|", money($r), "\n";
}
my ($best) = sort { $by_customer{$b} <=> $by_customer{$a} || $a cmp $b } keys %by_customer;
print "top_customer=$best|", money($by_customer{$best}), "\n";
