#!/usr/bin/perl
# Task: ui-window - open a window with a label and a button, wait for the first paint, read the
# texts back from the widgets, close.
#
# Third-party variant "gui-prima": Prima 1.78 (CPAN, BSD-2), a GUI toolkit with its own widgets
# drawn on the native windowing layer (Win32 GDI on Windows, X11 on Linux, X11 via XQuartz on
# macOS). "Painted" = the main window's onPaint handler has run once; the program pumps Prima's
# event queue with $::application->yield until then.
use strict;
use warnings;
use Prima qw(Application Label Buttons);

my $painted = 0;
my $win = Prima::MainWindow->new(
    text    => 'Bench',
    size    => [480, 320],
    onPaint => sub { my ($self, $canvas) = @_; $canvas->clear; $painted = 1 },
);
my $label = $win->insert(Label => text => 'Hello, World!', origin => [40, 220], autoWidth => 1);
my $button = $win->insert(Button => text => 'Quit', origin => [40, 140],
    onClick => sub { $::application->close });
$win->show;
$::application->yield(1) until $painted;

binmode(STDOUT, ':encoding(UTF-8)');
print 'window=', $win->text, "\n";
print 'label=', $label->text, "\n";
print 'button=', $button->text, "\n";
STDOUT->flush;

# Screenshot hold (bench shots only): keep the event loop running for BENCH_HOLD_MS.
if (($ENV{BENCH_HOLD_MS} // '') =~ /\A\d+\z/) {
    Prima::Timer->new(timeout => $ENV{BENCH_HOLD_MS}, onTick => sub { $::application->close })->start;
    Prima->run;
}
$win->destroy;
exit 0;
