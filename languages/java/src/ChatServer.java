/*
 * Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
 *
 * Approach: blocking sockets on virtual threads (Java 21+): the accept loop starts, per
 * connection, a reader thread that parses lines and a writer thread that drains the client's
 * outgoing queue (an unbounded LinkedBlockingQueue), so a slow reader never blocks its room; its
 * queue grows instead and nothing is dropped. A room is a member set guarded by its own lock: a
 * broadcast enqueues the line to every member while holding the room's lock, and JOIN adds the
 * member and enqueues its OK under the same lock, so every receiver sees one room's messages in
 * one order, a sender's messages in the order it sent them, and exactly the messages processed
 * after its OK. The writer sends whatever is queued and flushes once per batch.
 *
 * Java notes: virtual threads make the thread-per-connection style cheap (1,000 threads here are
 * not OS threads). Lines are split by hand on '\n' (one trailing '\r' stripped) and decoded as
 * UTF-8; BufferedReader.readLine would also treat a lone '\r' as a line end. QUIT and a lost
 * connection enqueue an end marker: the writer sends what is queued (BYE), then closes the socket,
 * so the reader never closes a socket the writer still needs. Writes to a client that has gone
 * away throw IOException in its writer only. SHUTDOWN sends BYE, waits for that writer, closes
 * every connection and exits with status 0.
 */
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.LinkedBlockingQueue;

public class ChatServer {
    static final String END = new String("<end>");        // queue marker (compared by identity)
    static final ConcurrentHashMap<String, Set<Client>> rooms = new ConcurrentHashMap<>();
    static final Set<Client> clients = ConcurrentHashMap.newKeySet();
    static ServerSocket listener;

    /** One connection: its socket, room membership and outgoing queue with its writer thread. */
    static final class Client {
        final Socket socket;
        final BlockingQueue<String> outgoing = new LinkedBlockingQueue<>();
        final Thread writer;
        String room, name;

        Client(Socket socket) {
            this.socket = socket;
            writer = Thread.ofVirtual().start(this::writeLoop);
        }

        /** Queues one line; never blocks. */
        void send(String line) { outgoing.add(line); }

        /** Sends what is queued, then closes the connection. */
        void closeAfterQueued() { outgoing.add(END); }

        private void writeLoop() {
            try (OutputStream out = new BufferedOutputStream(socket.getOutputStream(), 16384)) {
                var batch = new ArrayList<String>();
                while (true) {
                    batch.add(outgoing.take());
                    outgoing.drainTo(batch);
                    for (String line : batch) {
                        if (line == END) return;          // closes the stream, which flushes it
                        out.write(line.getBytes(StandardCharsets.UTF_8));
                        out.write('\n');
                    }
                    out.flush();
                    batch.clear();
                }
            } catch (IOException | InterruptedException e) {
                // the client has gone away: ignore
            } finally {
                close();
            }
        }

        void close() {
            try {
                socket.close();
            } catch (IOException e) {
                // already closed
            }
        }
    }

    public static void main(String[] args) throws IOException {
        int port = Integer.parseInt(args[0]);
        listener = new ServerSocket(port, 512, InetAddress.getLoopbackAddress());
        try {
            while (true) {
                Socket socket = listener.accept();
                socket.setTcpNoDelay(true);
                var client = new Client(socket);
                clients.add(client);
                Thread.ofVirtual().start(() -> serve(client));
            }
        } catch (IOException e) {
            // the listener was closed by SHUTDOWN
        }
    }

    static void serve(Client me) {
        try {
            // Not closed here: closing a socket's input stream closes the socket, and the writer may
            // still be sending (BYE). The writer closes the socket after the end marker.
            InputStream in = me.socket.getInputStream();
            var line = new ByteArrayOutputStream(256);
            byte[] buf = new byte[8192];
            for (int n; (n = in.read(buf)) > 0; ) {
                for (int i = 0; i < n; i++) {
                    if (buf[i] != '\n') {
                        line.write(buf[i]);
                        continue;
                    }
                    byte[] bytes = line.toByteArray();
                    int len = bytes.length > 0 && bytes[bytes.length - 1] == '\r' ? bytes.length - 1 : bytes.length;
                    line.reset();
                    if (!command(me, new String(bytes, 0, len, StandardCharsets.UTF_8))) return;
                }
            }
        } catch (IOException e) {
            // connection reset
        } finally {
            leave(me);
            clients.remove(me);
            me.closeAfterQueued();
        }
    }

    /** Handles one line; returns false when the connection is to be closed. */
    static boolean command(Client me, String line) {
        if (line.startsWith("MSG ") && me.room != null) {
            String text = me.room + " " + me.name + ": " + line.substring(4);
            Set<Client> members = rooms.get(me.room);
            synchronized (members) {
                for (Client member : members) member.send(text);
            }
        } else if (line.startsWith("JOIN ") && me.room == null) {
            String[] parts = line.split(" ", -1);
            if (parts.length != 3 || !isName(parts[1]) || !isName(parts[2])) {
                me.send("ERR");
                return true;
            }
            me.name = parts[2];
            Set<Client> members = rooms.computeIfAbsent(parts[1], k -> new LinkedHashSet<>());
            synchronized (members) {
                me.room = parts[1];
                members.add(me);
                me.send("OK");
            }
        } else if (line.equals("QUIT")) {
            leave(me);
            me.send("BYE");
            return false;
        } else if (line.equals("SHUTDOWN")) {
            shutdown(me);
        } else {
            me.send("ERR");
        }
        return true;
    }

    static void leave(Client me) {
        if (me.room == null) return;
        Set<Client> members = rooms.get(me.room);
        synchronized (members) {
            members.remove(me);
        }
        me.room = null;
    }

    /** BYE to this client (and wait until it is sent), then close everything and exit. */
    static void shutdown(Client me) {
        me.send("BYE");
        me.closeAfterQueued();
        try {
            me.writer.join();
            listener.close();
        } catch (InterruptedException | IOException e) {
            // exiting anyway
        }
        List<Client> all = new ArrayList<>(clients);
        for (Client c : all) c.close();
        System.out.flush();
        System.exit(0);
    }

    /** 1-32 characters of A-Z a-z 0-9 _ - */
    static boolean isName(String s) {
        if (s.isEmpty() || s.length() > 32) return false;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (!(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_' || c == '-')) return false;
        }
        return true;
    }
}
