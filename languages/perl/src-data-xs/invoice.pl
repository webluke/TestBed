#!/usr/bin/perl
# Task: invoice - an invoice run with exact money arithmetic.
#
# Third-party variant "data-xs": the five input files are read with Text::CSV_XS 1.65 (CPAN, C/XS),
# getline with bind_columns, instead of the standard-library row's split on ','. Everything else
# is the standard-library row: prices every accepted order line, groups the lines into one invoice
# per customer and writes the invoices file. Money is integers only: unit prices in
# ten-thousandths (parsed from the digit strings, never through a float), everything after the
# line discount in cents. Perl's integers are 64-bit; `use integer` makes / an exact integer
# division (all values are non-negative, so truncation = floor) instead of a float division.
# Files are read and written as raw bytes: names pass through unchanged as UTF-8.
use strict;
use warnings;
use integer;

use Text::CSV_XS;

die "usage: invoice.pl customers products orders tax discounts output\n" unless @ARGV == 6;
my ($customers_path, $products_path, $orders_path, $tax_path, $discounts_path, $out_path) = @ARGV;

my $csv = Text::CSV_XS->new({ binary => 1, decode_utf8 => 0, auto_diag => 2 });

# Calls $each->(@fields) for every data row (the header line is skipped).
sub each_row {
    my ($path, $each) = @_;
    open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
    my $header = $csv->getline($in) or die "$path: empty file\n";
    my @f;
    $csv->bind_columns(\(@f[0 .. $#$header]));
    $each->(@f) while $csv->getline($in);
    $csv->eof or $csv->error_diag;
    $csv->bind_columns(undef);
    close($in);
}

sub price4 {
    my ($whole, $frac) = split /\./, $_[0];
    return $whole * 10000 + $frac;
}

sub cents { sprintf('%d.%02d', $_[0] / 100, $_[0] % 100) }

my (%customer, %product, %rate, @tiers);
each_row($customers_path, sub { $customer{ $_[0] } = [$_[1], $_[2]] });            # id -> [name, region]
each_row($products_path,  sub { $product{ $_[0] } = [price4($_[2]), $_[3]] });     # sku -> [price4, class]
each_row($tax_path,       sub { $rate{"$_[0]|$_[1]"} = $_[2] + 0 });
each_row($discounts_path, sub { push @tiers, [$_[0] + 0, $_[1] + 0] });
@tiers = sort { $b->[0] <=> $a->[0] } @tiers;

sub discount_bp {
    my ($qty) = @_;
    for my $t (@tiers) {                   # largest threshold first
        return $t->[1] if $qty >= $t->[0];
    }
    return 0;
}

# customer id -> list of [order_id, sku, qty, price4, bp, amount_cents, tax class]
my %lines;
my $rejected = 0;
each_row($orders_path, sub {
    my ($order_id, undef, $cid, $sku, $qty) = @_;
    my $p = $product{$sku};
    $qty += 0;
    if (!exists $customer{$cid} || !defined $p || $qty < 1 || $qty > 999) {
        $rejected++;
        return;
    }
    my ($price4, $cls) = @$p;
    my $bp = discount_bp($qty);
    my $gross4 = $qty * $price4;
    my $net4 = $gross4 - ($gross4 * $bp + 5000) / 10000;    # discount rounded half-up to 1/10000
    my $amount = ($net4 + 50) / 100;                        # line amount rounded half-up to cents
    push @{ $lines{$cid} }, [$order_id, $sku, $qty, $price4, $bp, $amount, $cls];
});

open(my $out, '>:raw', $out_path) or die "cannot write $out_path: $!\n";
my ($n_invoices, $n_lines, $g_sub, $g_tax) = (0, 0, 0, 0);
my ($largest_id, $largest_total) = ('', -1);
for my $cid (sort keys %lines) {                            # byte order (no locale)
    my ($name, $region) = @{ $customer{$cid} };
    $n_invoices++;
    my @text = ("INVOICE|$n_invoices|$cid|$name|$region");
    my %taxable = (S => 0, R => 0);
    for my $l (@{ $lines{$cid} }) {
        my ($order_id, $sku, $qty, $price4, $bp, $amount, $cls) = @$l;
        push @text, sprintf('LINE|%s|%s|%d|%d.%04d|%d|%s', $order_id, $sku, $qty, $price4 / 10000, $price4 % 10000, $bp, cents($amount));
        $taxable{$cls} += $amount;
    }
    $n_lines += @{ $lines{$cid} };
    my $subtotal = $taxable{S} + $taxable{R};
    push @text, 'SUBTOTAL|' . cents($subtotal);
    my $tax = 0;
    for my $cls ('S', 'R') {
        my $r = $rate{"$region|$cls"};
        my $t = ($taxable{$cls} * $r + 5000) / 10000;       # tax per class rounded half-up to cents
        $tax += $t;
        push @text, "TAX|$cls|$r|" . cents($taxable{$cls}) . '|' . cents($t);
    }
    my $total = $subtotal + $tax;
    push @text, 'TOTAL|' . cents($total), "END\n";
    print {$out} join("\n", @text);                         # one write per invoice
    $g_sub += $subtotal;
    $g_tax += $tax;
    ($largest_id, $largest_total) = ($cid, $total) if $total > $largest_total;   # lowest id wins ties
}
print {$out} "GRAND|$n_invoices|$n_lines|" . cents($g_sub) . '|' . cents($g_tax) . '|' . cents($g_sub + $g_tax) . "\n";
close($out) or die "cannot write $out_path: $!\n";

binmode(STDOUT);
print 'customers=' . scalar(keys %customer) . "\n",
    "invoices=$n_invoices\n",
    "lines=$n_lines\n",
    "rejected=$rejected\n",
    'subtotal=' . cents($g_sub) . "\n",
    'tax=' . cents($g_tax) . "\n",
    'total=' . cents($g_sub + $g_tax) . "\n",
    "largest=$largest_id|" . cents($largest_total) . "\n";
