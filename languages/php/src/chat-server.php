<?php
// Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//
// One thread, one stream_select() loop over non-blocking core streams (stream_socket_server /
// stream_socket_accept; ext/sockets is not needed). Each client has an input buffer, split into
// lines at "\n" (one trailing "\r" stripped) so any TCP segmentation works, and an output
// buffer. A JOIN's OK and a MSG's broadcast line are appended to the output buffers in the order
// the server processes them, which gives exactly-once delivery and per-sender order without any
// locking. After each round of reads, every non-empty output buffer is written as far as the
// socket takes it; what is left waits in the buffer (select's write set), so a slow reader never
// loses data and never blocks the others. QUIT answers BYE and closes once the buffer is drained.
//
// PHP notes: PHP has no threads in the standard CLI build (and no fork on Windows), so select()
// is the standard-library way to serve hundreds of connections (in groups of 250 sockets on
// Windows, whose PHP build limits select() to 256). stream_set_read_buffer(0) makes
// fread() read straight from the socket, so the select() readiness and the data agree. A MSG's
// text is copied as raw bytes (PHP strings are byte strings), never decoded.
declare(strict_types=1);

const NAME = '/\A[A-Za-z0-9_-]{1,32}\z/';
const SELECT_GROUP = 250; // sockets per select() set (see ChatServer::select)

final class Client
{
    public string $in = '';
    public string $out = '';
    public ?string $room = null;
    public string $prefix = '';   // "<room> <name>: "
    public bool $closing = false; // QUIT seen: close when $out is drained

    /** @param resource $sock */
    public function __construct(public $sock)
    {
    }
}

final class ChatServer
{
    /** @var array<int, Client> socket id => client */
    private array $clients = [];
    /** @var array<string, array<int, Client>> room => members by socket id */
    private array $rooms = [];
    /** @var resource */
    private $server;

    public function __construct(int $port)
    {
        $ctx = stream_context_create(['socket' => ['backlog' => 511]]);
        $server = stream_socket_server("tcp://127.0.0.1:$port", $errno, $errstr, STREAM_SERVER_BIND | STREAM_SERVER_LISTEN, $ctx);
        if ($server === false) {
            fwrite(STDERR, "listen failed: $errstr ($errno)\n");
            exit(1);
        }
        stream_set_blocking($server, false);
        $this->server = $server;
    }

    private function leave(int $id, Client $c): void
    {
        if ($c->room !== null) {
            unset($this->rooms[$c->room][$id]);
            $c->room = null;
        }
    }

    private function drop(int $id): void
    {
        $c = $this->clients[$id];
        $this->leave($id, $c);
        fclose($c->sock);
        unset($this->clients[$id]);
    }

    /** Handles one line; returns false for SHUTDOWN. */
    private function command(int $id, Client $c, string $line): bool
    {
        if (strncmp($line, 'MSG ', 4) === 0 && $c->room !== null) {
            $msg = $c->prefix . substr($line, 4) . "\n";
            foreach ($this->rooms[$c->room] as $member) {
                $member->out .= $msg;
            }
        } elseif (strncmp($line, 'JOIN ', 5) === 0 && $c->room === null) {
            $parts = explode(' ', $line);
            if (count($parts) !== 3 || !preg_match(NAME, $parts[1]) || !preg_match(NAME, $parts[2])) {
                $c->out .= "ERR\n";
            } else {
                $c->room = $parts[1];
                $c->prefix = "$parts[1] $parts[2]: ";
                $this->rooms[$c->room][$id] = $c;
                $c->out .= "OK\n";
            }
        } elseif ($line === 'QUIT') {
            $this->leave($id, $c);
            $c->out .= "BYE\n";
            $c->closing = true;
        } elseif ($line === 'SHUTDOWN') {
            $c->out .= "BYE\n";
            return false;
        } else {
            $c->out .= "ERR\n";
        }
        return true;
    }

    /** Reads what a client sent and handles its complete lines; returns false for SHUTDOWN. */
    private function readFrom(int $id, Client $c): bool
    {
        $data = fread($c->sock, 65536);
        if ($data === false || $data === '') {
            if (feof($c->sock) || $data === false) {
                $this->drop($id);           // disconnected without QUIT
            }
            return true;
        }
        $c->in .= $data;
        $start = 0;
        while (!$c->closing && ($nl = strpos($c->in, "\n", $start)) !== false) {
            $end = $nl > $start && $c->in[$nl - 1] === "\r" ? $nl - 1 : $nl;
            $line = substr($c->in, $start, $end - $start);
            $start = $nl + 1;
            if (!$this->command($id, $c, $line)) {
                return false;
            }
        }
        $c->in = $c->closing ? '' : substr($c->in, $start);
        return true;
    }

    /** Writes as much of a client's output buffer as the socket takes now. */
    private function flush(int $id, Client $c): void
    {
        if ($c->out !== '') {
            $n = @fwrite($c->sock, $c->out);
            if ($n === false) {
                $this->drop($id);           // the client has gone away
                return;
            }
            $c->out = $n === strlen($c->out) ? '' : substr($c->out, $n);
        }
        if ($c->out === '' && $c->closing) {
            $this->drop($id);
        }
    }

    /**
     * Waits until some sockets are readable or writable. select() takes at most FD_SETSIZE
     * sockets per set, and PHP's Windows build compiles FD_SETSIZE as 256 (sockets past the 256th
     * are silently ignored). With more sockets than one group holds, the groups are polled without
     * waiting, and when none is ready the first group is waited on for at most 1 ms.
     */
    private static function select(array $read, array $write): array
    {
        $except = null;
        if (count($read) <= SELECT_GROUP && count($write) <= SELECT_GROUP) {
            return @stream_select($read, $write, $except, null) === false ? [[], []] : [$read, $write];
        }
        $readGroups = array_chunk($read, SELECT_GROUP);
        $writeGroups = array_chunk($write, SELECT_GROUP);
        for ($wait = 0; ; $wait = 1000) {
            $readyR = $readyW = [];
            for ($g = 0, $n = max(count($readGroups), count($writeGroups)); $g < $n; $g++) {
                $r = $readGroups[$g] ?? [];
                $w = $writeGroups[$g] ?? [];
                if (@stream_select($r, $w, $except, 0, $g === 0 ? $wait : 0) > 0) {
                    array_push($readyR, ...$r);
                    array_push($readyW, ...$w);
                }
            }
            if ($readyR || $readyW) {
                return [$readyR, $readyW];
            }
        }
    }

    public function run(): void
    {
        while (true) {
            $read = [$this->server];
            $write = [];
            foreach ($this->clients as $c) {
                if (!$c->closing) {
                    $read[] = $c->sock;
                }
                if ($c->out !== '') {
                    $write[] = $c->sock;
                }
            }
            [$read] = self::select($read, $write);
            foreach ($read as $sock) {
                if ($sock === $this->server) {
                    while (($conn = @stream_socket_accept($this->server, 0)) !== false) {
                        stream_set_blocking($conn, false);
                        stream_set_read_buffer($conn, 0);
                        stream_set_write_buffer($conn, 0);
                        $this->clients[(int) $conn] = new Client($conn);
                    }
                    continue;
                }
                $id = (int) $sock;
                if (isset($this->clients[$id]) && !$this->readFrom($id, $this->clients[$id])) {
                    $this->shutdown($this->clients[$id]);
                    return;
                }
            }
            foreach ($this->clients as $id => $c) {
                $this->flush($id, $c);
            }
        }
    }

    /** SHUTDOWN: BYE to the requester, then every connection and the listener are closed. */
    private function shutdown(Client $requester): void
    {
        stream_set_blocking($requester->sock, true);
        fwrite($requester->sock, $requester->out);
        foreach ($this->clients as $c) {
            fclose($c->sock);
        }
        fclose($this->server);
    }
}

(new ChatServer((int) $argv[1]))->run();
