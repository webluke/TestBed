#!/usr/bin/perl
# Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
#
# Core modules only: opendir/readdir + lstat with an explicit stack list both trees, core
# Digest::SHA (since 5.10) hashes every file (addfile reads it in chunks), File::Path's
# make_path creates the output folders and File::Copy's copy copies the content. Names stay
# byte strings, so on Linux/macOS the relative paths are the UTF-8 bytes from readdir and the
# default string sort (cmp without `use locale`) is exactly the required UTF-8 byte order.
#
# Windows: native Win32 perl (Strawberry) implements readdir/stat/open with the ANSI code-page
# APIs, so names outside that code page (e.g. Chinese on cp1252) come back with '?' and cannot
# be opened, and no core module enumerates folders with FindFirstFileW. As for fswalk,
# lang.json lists this task for Linux and macOS only.
use strict;
use warnings;
use Digest::SHA;
use File::Copy qw(copy);
use File::Path qw(make_path);

die "usage: backup-sync.pl src dst out\n" unless @ARGV == 3;
my ($src_root, $dst_root, $out_root) = @ARGV;

# Relative path ("/"-separated) -> SHA-256 hex of every regular file under $root.
sub scan {
    my ($root) = @_;
    my %out;
    my @stack = ([$root, '']);
    while (my $top = pop @stack) {
        my ($path, $rel) = @$top;
        opendir(my $dh, $path) or die "cannot open $path: $!\n";
        my @names = grep { $_ ne '.' && $_ ne '..' } readdir $dh;
        closedir($dh);
        for my $name (@names) {
            my $full = "$path/$name";
            my $child = $rel eq '' ? $name : "$rel/$name";
            lstat($full) or die "cannot stat $full: $!\n";
            if (-d _) {
                push @stack, [$full, $child];
            } elsif (-f _) {
                $out{$child} = Digest::SHA->new(256)->addfile($full, 'b')->hexdigest;
            }
        }
    }
    return \%out;
}

my $src = scan($src_root);
my $dst = scan($dst_root);

my ($copy, $delete, $same, $copied_bytes) = (0, 0, 0, 0);
my @plan;
my %all = (%$src, %$dst);
for my $rel (sort keys %all) {
    if (!exists $src->{$rel}) {
        push @plan, "DELETE\t$rel\t$dst->{$rel}";
        $delete++;
    } elsif (exists $dst->{$rel} && $dst->{$rel} eq $src->{$rel}) {
        push @plan, "SAME\t$rel\t$src->{$rel}";
        $same++;
    } else {
        push @plan, "COPY\t$rel\t$src->{$rel}";
        $copy++;
        my $target = "$out_root/$rel";
        (my $dir = $target) =~ s{/[^/]*\z}{};
        make_path($dir);
        copy("$src_root/$rel", $target) or die "cannot copy $rel: $!\n";
        $copied_bytes += -s $target;
    }
}
make_path($out_root);                     # exists even if nothing was copied

binmode(STDOUT);
print join("\n",
    'src_files=' . scalar(keys %$src), 'dst_files=' . scalar(keys %$dst),
    "copy=$copy", "delete=$delete", "same=$same", "copied_bytes=$copied_bytes", @plan), "\n";
