#!/usr/bin/perl
# Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
#
# An IO::Select event loop over non-blocking sockets (core IO::Socket::INET). Each client has
# an input buffer (bytes up to the next "\n") and an output buffer that is written whenever the
# socket takes more, so a slow reader never blocks the server and nothing is dropped. Lines are
# bytes throughout.
#
# Windows: native Win32 perl (Strawberry) builds select() on Winsock's fd_set with the default
# FD_SETSIZE of 64, so one select() call silently ignores every socket past the 64th. One
# ithread per connection would work but costs about 3 MB and 5 ms per thread (1.5 GB for 500
# clients), so the same loop runs in a pool of 16 worker threads (core `threads`), each
# watching at most 60 clients plus its own wake-up socket (960 clients in all). The main thread
# accepts and hands each connection to the least-loaded worker. Socket handles cloned into a
# new ithread do not work on Win32 (accept and select on the clones fail with "Bad file
# descriptor"), so the threads are started before any socket exists, and sockets travel
# between threads as descriptor numbers, re-opened with open('+<&=', fd).
# On Linux and macOS (select up to 1024 descriptors) one loop in the main thread does it all.
#
# Ordering: room membership and every client's pending output (its "outbox") live in shared
# hashes guarded by one lock. A message is appended to the outbox of every member of the room,
# sender included, under that lock, so every receiver sees one room's messages in one order and
# a sender's messages in the order it sent them; JOIN adds the member and queues its OK under
# the same lock, so a member gets exactly the messages processed after its OK. Each worker moves
# its own clients' outboxes into local buffers and writes them; a worker that queued output for
# another worker's client wakes that worker with one byte on its wake-up socket.
# QUIT removes the client from its room at once and closes it after its BYE is out. SHUTDOWN
# writes its BYE, stops every worker, closes every connection and exits with status 0.
use strict;
use warnings;
use IO::Select;
use IO::Socket::INET;
use Errno qw(EAGAIN EWOULDBLOCK EINTR);
use constant THREADED => $^O eq 'MSWin32';
use if THREADED, 'threads';
use if THREADED, 'threads::shared';
use if THREADED, 'Thread::Queue';

my $port = shift @ARGV;
die "usage: chat-server.pl port\n" unless defined $port;

use constant PER_WORKER => THREADED ? 60 : 1000;     # clients per select() call
use constant WORKERS    => THREADED ? 16 : 1;

my %rooms :shared;      # room -> {fd => 1}       these three are guarded by lock(%rooms)
my %outbox :shared;     # fd -> bytes queued for that client
my %owner :shared;      # fd -> index of the worker that owns the client
my @load :shared;       # clients per worker
my @wake_fd :shared;    # [worker] -> [read fd, write fd] of its wake-up socket pair
my @wake_pending :shared;   # [worker] -> 1 while a wake-up byte is on its way
my $stop :shared = 0;
my $started :shared = 0;
my (@inbox, $adopted);  # Thread::Queues: new client fds per worker; "taken over" acks to main
if (THREADED) {
    @inbox = map { Thread::Queue->new } 1 .. WORKERS;
    $adopted = Thread::Queue->new;
}

sub new_set { THREADED ? threads::shared::shared_clone({}) : {} }
sub would_block { $! == EAGAIN || $! == EWOULDBLOCK || $! == EINTR }
my $NAME = qr/\A[A-Za-z0-9_-]{1,32}\z/;

sub listen_on {
    IO::Socket::INET->new(
        LocalAddr => '127.0.0.1',
        LocalPort => $_[0],
        Proto     => 'tcp',
        Listen    => 512,
        ReuseAddr => $^O ne 'MSWin32',       # on Windows SO_REUSEADDR lets a second server share the port
    ) or die "listen failed: $@\n";
}

sub worker {
    my ($me, $listener) = @_;                # $listener only when the worker accepts by itself
    my %clients;                             # fd -> {sock, fd, in, out, room, name, quitting}
    my $readers = IO::Select->new();
    my $writers = IO::Select->new();
    my (%wake, %wake_w, $wake_r);            # workers to wake; their wake-up handles; ours
    if (THREADED) {
        lock($started);
        cond_wait($started) until $started;
    }
    if ($listener) {
        $readers->add($listener);
    } else {
        open($wake_r, '+<&=', $wake_fd[$me][0]) or die "wake-up socket: $!\n";
        $readers->add($wake_r);
    }

    my $add_client = sub {
        my ($sock) = @_;
        binmode($sock);
        my $fd = fileno $sock;
        { lock(%rooms); $owner{$fd} = $me; }
        $clients{$fd} = { sock => $sock, fd => $fd, in => '', out => '', room => undef, name => '' };
        $readers->add($sock);
        if (THREADED) { lock(@load); $load[$me]++ }
    };
    my $queue = sub {                        # the caller holds lock(%rooms)
        my ($fd, $data) = @_;
        $outbox{$fd} .= $data;
        $wake{ $owner{$fd} } = 1;
    };
    my $drop = sub {
        my ($c) = @_;
        {
            lock(%rooms);
            delete $rooms{ $c->{room} }{ $c->{fd} } if defined $c->{room};
            delete $outbox{ $c->{fd} };
            delete $owner{ $c->{fd} };
        }
        $readers->remove($c->{sock});
        $writers->remove($c->{sock});
        delete $clients{ $c->{fd} };
        shutdown($c->{sock}, 2);             # FIN now, even if another thread still holds the fd
        close($c->{sock});
        if (THREADED) { lock(@load); $load[$me]-- }
    };
    my $command = sub {                      # returns false when no more lines are to be read
        my ($c, $line) = @_;
        lock(%rooms);
        if (substr($line, 0, 4) eq 'MSG ' && defined $c->{room}) {
            my $data = "$c->{room} $c->{name}: " . substr($line, 4) . "\n";
            $queue->($_, $data) for keys %{ $rooms{ $c->{room} } };
        } elsif (substr($line, 0, 5) eq 'JOIN ' && !defined $c->{room}) {
            my @parts = split / /, $line, -1;
            if (@parts != 3 || $parts[1] !~ $NAME || $parts[2] !~ $NAME) {
                $queue->($c->{fd}, "ERR\n");
                return 1;
            }
            ($c->{room}, $c->{name}) = @parts[1, 2];
            $rooms{ $c->{room} } //= new_set();
            $rooms{ $c->{room} }{ $c->{fd} } = 1;
            $queue->($c->{fd}, "OK\n");
        } elsif ($line eq 'QUIT') {
            delete $rooms{ $c->{room} }{ $c->{fd} } if defined $c->{room};
            $c->{room} = undef;
            $queue->($c->{fd}, "BYE\n");
            $c->{quitting} = 1;
            return 0;
        } elsif ($line eq 'SHUTDOWN') {
            $queue->($c->{fd}, "BYE\n");
            $c->{shutdown} = 1;
            $stop = 1;
            return 0;
        } else {
            $queue->($c->{fd}, "ERR\n");
        }
        return 1;
    };

    until ($stop) {
        my ($readable) = IO::Select->select($readers, $writers, undef);
        for my $sock (@{ $readable || [] }) {
            if (defined $wake_r && $sock == $wake_r) {
                # One read only: on Win32, sysread on a re-opened socket descriptor goes through
                # ReadFile, which ignores the non-blocking flag. At most one byte is pending
                # (see %wake_pending), and the outboxes say the rest.
                sysread($sock, my $junk, 64);
                { lock(@wake_pending); $wake_pending[$me] = 0; }
                while (defined(my $fd = $inbox[$me]->dequeue_nb)) {    # connections from main
                    open(my $s, '+<&=', $fd) or die "cannot adopt fd $fd: $!\n";
                    $add_client->($s);
                    $adopted->enqueue($fd);
                }
                next;
            }
            if ($listener && $sock == $listener) {
                while (my $conn = $listener->accept()) {
                    $conn->blocking(0);
                    $add_client->($conn);
                }
                next;
            }
            my $c = $clients{ fileno $sock } or next;
            my $n = sysread($sock, $c->{in}, 65536, length $c->{in});
            if (!defined $n) {
                $drop->($c) unless would_block();
                next;
            }
            if ($n == 0) {                       # disconnected without QUIT
                $drop->($c);
                next;
            }
            while ((my $nl = index($c->{in}, "\n")) >= 0) {
                my $line = substr($c->{in}, 0, $nl + 1, '');
                chop $line;                      # the "\n"
                chop $line if substr($line, -1) eq "\r";
                next if $command->($c, $line);
                $readers->remove($sock);         # QUIT or SHUTDOWN: read nothing more
                last;
            }
        }
        # Wake the other workers that got output (all of them on SHUTDOWN) ...
        %wake = map { $_ => 1 } 0 .. WORKERS - 1 if $stop;
        for my $k (keys %wake) {
            next if $k == $me;
            unless ($wake_w{$k}) {
                open($wake_w{$k}, '+<&=', $wake_fd[$k][1]) or die "wake-up socket: $!\n";
            }
            {
                lock(@wake_pending);
                next if $wake_pending[$k];
                $wake_pending[$k] = 1;
            }
            syswrite($wake_w{$k}, 'x');
        }
        %wake = ();
        # ... then move this worker's outboxes into the local buffers and write them.
        {
            lock(%rooms);
            for my $fd (keys %clients) {
                next unless defined $outbox{$fd} && length $outbox{$fd};
                $clients{$fd}{out} .= $outbox{$fd};
                $outbox{$fd} = '';
            }
        }
        for my $c (values %clients) {
            next unless length $c->{out};
            if ($c->{shutdown}) {                # SHUTDOWN: write its BYE before stopping
                my $done = 0;
                while ($done < length $c->{out}) {
                    my $n = syswrite($c->{sock}, $c->{out}, length($c->{out}) - $done, $done);
                    last if !defined $n && !would_block();
                    $done += $n // 0;
                }
                $c->{out} = '';
                # The main thread waits in accept(): one connection wakes it up to finish.
                IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $port) if THREADED;
                next;
            }
            my $n = syswrite($c->{sock}, $c->{out});
            if (!defined $n) {
                $drop->($c) unless would_block();     # gone away: the write is ignored
                next;
            }
            substr($c->{out}, 0, $n, '');
            if (length $c->{out}) {
                $writers->add($c->{sock});
            } else {
                $writers->remove($c->{sock});
                $drop->($c) if $c->{quitting};   # BYE delivered: close now
            }
        }
    }
    for my $c (values %clients) {
        shutdown($c->{sock}, 2);
        close($c->{sock});
    }
    return;
}

if (!THREADED) {
    my $listener = listen_on($port);
    $listener->blocking(0);
    worker(0, $listener);
    close($listener);
    exit 0;
}

# Windows: the workers first (no socket may exist yet), then the sockets.
my @threads = map { my $k = $_; threads->create(sub { worker($k) }) } 0 .. WORKERS - 1;
my (@wake_keep, @clients_keep);
{
    my $l = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Listen => WORKERS)
        or die "wake-up listener: $@\n";
    for my $k (0 .. WORKERS - 1) {
        my $w = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $l->sockport)
            or die "wake-up connect: $@\n";
        my $r = $l->accept() or die "wake-up accept: $!\n";
        $_->blocking(0) for $r, $w;
        push @wake_keep, $r, $w;             # kept open for the whole run
        $wake_fd[$k] = threads::shared::shared_clone([fileno $r, fileno $w]);
        $load[$k] = 0;
        $wake_pending[$k] = 0;
    }
    close($l);
}
my $listener = listen_on($port);
{
    lock($started);
    $started = 1;
    cond_broadcast($started);
}
while (my $conn = $listener->accept()) {
    last if $stop;                           # the wake-up connection made at SHUTDOWN
    $conn->blocking(0);
    my ($k) = sort { $load[$a] <=> $load[$b] || $a <=> $b } 0 .. WORKERS - 1;
    die "too many clients\n" if $load[$k] >= PER_WORKER;
    $inbox[$k]->enqueue(fileno $conn);
    {
        lock(@wake_pending);
        syswrite($wake_keep[2 * $k + 1], 'x') unless $wake_pending[$k];
        $wake_pending[$k] = 1;
    }
    $adopted->dequeue;                       # the worker has its own handle now: drop ours
}
$_->join for @threads;
exit 0;
