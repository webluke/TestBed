#!/usr/bin/perl
# Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
#
# Core opendir/readdir plus lstat, with an explicit stack instead of recursion (File::Find would
# also do, but it chdirs into every folder and has no per-folder "was it empty" hook short of
# preprocess). lstat fills the "_" stat buffer once, so -d _ and -s _ need no further system call.
# Names stay byte strings: on Linux/macOS readdir returns the UTF-8 bytes, so a name is non-ASCII
# when it has a byte >= 0x80, and lc() on bytes lowercases ASCII only.
#
# Windows: native Win32 perl (Strawberry, ActiveState) implements readdir/stat with the ANSI
# code-page APIs, so a name outside that code page (e.g. Chinese on cp1252) comes back with '?'
# and cannot be opened, and no core module wraps FindFirstFileW. lang.json therefore lists this
# task for Linux and macOS only. (Cygwin/MSYS perl, e.g. Git for Windows' perl, passes UTF-8 and works.)
use strict;
use warnings;

my $root = shift @ARGV;
die "usage: fswalk.pl root\n" unless defined $root;

my ($dirs, $files, $total, $empty, $non_ascii, $max_depth) = (0) x 6;
my ($largest, $largest_size) = ('', -1);
my %by_ext;                                     # extension -> [file count, total bytes]

sub extension {
    my ($name) = @_;
    my $dot = rindex($name, '.');
    return '(none)' if $dot <= 0 || $dot == length($name) - 1;
    return lc substr($name, $dot + 1);
}

my @stack = ([$root, '', 0]);
while (my $top = pop @stack) {
    my ($path, $rel, $depth) = @$top;
    opendir(my $dh, $path) or die "cannot open $path: $!\n";
    my $entries = 0;
    my $d = $depth + 1;
    while (defined(my $name = readdir $dh)) {
        next if $name eq '.' || $name eq '..';
        $entries++;
        my $full = "$path/$name";
        my $child_rel = $rel eq '' ? $name : "$rel/$name";
        $max_depth = $d if $d > $max_depth;
        $non_ascii++ if $name =~ /[^\x00-\x7F]/;
        lstat($full) or die "cannot stat $full: $!\n";
        if (-d _) {
            $dirs++;
            push @stack, [$full, $child_rel, $d];
        } else {
            $files++;
            my $size = -s _;
            $total += $size;
            my $agg = $by_ext{ extension($name) } ||= [0, 0];
            $agg->[0]++;
            $agg->[1] += $size;
            ($largest, $largest_size) = ($child_rel, $size) if $size > $largest_size;
        }
    }
    closedir($dh);
    $empty++ if $entries == 0 && $rel ne '';
}

print "dirs=$dirs\nfiles=$files\nbytes=$total\nempty_dirs=$empty\n";
print "non_ascii=$non_ascii\nmax_depth=$max_depth\nlargest=$largest $largest_size\n";
my @exts = sort { $by_ext{$b}[1] <=> $by_ext{$a}[1] || $a cmp $b } keys %by_ext;
splice(@exts, 10) if @exts > 10;
print "ext=$_ $by_ext{$_}[0] $by_ext{$_}[1]\n" for @exts;
