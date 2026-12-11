#!/usr/bin/perl
# Task: ui-list - a GUI list with N items: fill, select the middle one, show, read back.
#
# Third-party variant "gui-prima": Prima 1.78 (CPAN). The list control is Prima::ListBox, filled
# in one call through its items property (an array of strings; Prima draws only the visible rows).
# focusedItem selects the item in a single-selection list and scrolls it into view. "Painted" =
# the list's own paint handler has run once: a ListBox subclass whose on_paint calls the original
# and then sets the flag. (Paint is a single-handler notification in Prima, so an observer added
# with add_notification is not a reliable signal: on Windows it never fired, and the program
# waited until some unrelated window message arrived.)
use strict;
use warnings;
use Prima qw(Application Lists);

my $path = shift @ARGV // die "usage: ui-list.pl list.txt\n";
open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
chomp(my @lines = <$in>);
close($in);

our $painted = 0;

package BenchListBox {
    use parent -norequire, 'Prima::ListBox';
    sub on_paint { my $self = shift; $self->SUPER::on_paint(@_); $main::painted = 1 }
}
my $win = Prima::MainWindow->new(text => 'Bench List', size => [480, 640]);
my $list = $win->insert(BenchListBox =>
    pack     => { fill => 'both', expand => 1 },
    items    => \@lines,
);
$list->focusedItem(int(@lines / 2));
$win->show;
$::application->yield(1) until $painted;

my $n = $list->count;
print 'items=', $n, "\n";
print 'first=', $list->get_item_text(0), "\n";
print 'last=', $list->get_item_text($n - 1), "\n";
print 'selected=', $list->get_item_text($list->focusedItem), "\n";
STDOUT->flush;

# Screenshot hold (bench shots only): keep the event loop running for BENCH_HOLD_MS.
if (($ENV{BENCH_HOLD_MS} // '') =~ /\A\d+\z/) {
    Prima::Timer->new(timeout => $ENV{BENCH_HOLD_MS}, onTick => sub { $::application->close })->start;
    Prima->run;
}
$win->destroy;
exit 0;
