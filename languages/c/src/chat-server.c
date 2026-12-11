/*
 * Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
 *
 * C's standard library has no networking, so this uses the operating system's socket API (not the
 * C standard library), as the http task does: Winsock 2 on Windows (ws2_32), BSD sockets on Linux
 * and macOS. A few macros hide the differences (closesocket/close, WSAPoll/poll, FIONBIO/O_NONBLOCK).
 *
 * Design: one thread and one poll() event loop over non-blocking sockets - the classic C way to
 * hold hundreds of connections. Each client has an input buffer (bytes up to the next '\n') and
 * an output buffer. A MSG line is formatted once and appended to the output buffer of every member
 * of the room, sender included, in the order the server reads the lines; because one thread does
 * everything, every receiver sees one room's messages in the same order, a client receives
 * exactly the messages processed after its OK, and nothing can overtake anything. Output is sent
 * right away as far as the socket takes it; the rest waits for POLLOUT, so a slow reader only
 * grows its own buffer and never blocks the server. QUIT queues BYE and closes the connection
 * once the BYE has been sent. SHUTDOWN sends BYE, closes every socket and exits 0.
 * Rooms are kept in a small array searched linearly (the data has 20 rooms).
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
typedef SOCKET socket_t;
#  define CLOSE_SOCKET closesocket
#  define poll WSAPoll
#  define WOULD_BLOCK() (WSAGetLastError() == WSAEWOULDBLOCK)
#  define SEND_FLAGS 0
#else
#  include <arpa/inet.h>
#  include <errno.h>
#  include <fcntl.h>
#  include <netinet/in.h>
#  include <poll.h>
#  include <signal.h>
#  include <sys/socket.h>
#  include <unistd.h>
typedef int socket_t;
#  define INVALID_SOCKET (-1)
#  define CLOSE_SOCKET close
#  define WOULD_BLOCK() (errno == EAGAIN || errno == EWOULDBLOCK)
#  ifdef MSG_NOSIGNAL
#    define SEND_FLAGS MSG_NOSIGNAL                /* Linux: no SIGPIPE on a closed peer */
#  else
#    define SEND_FLAGS 0                           /* macOS: SIGPIPE is ignored in main */
#  endif
#endif

static void die(const char *msg)
{
    fprintf(stderr, "chat-server: %s\n", msg);
    exit(1);
}

static void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        die("out of memory");
    return p;
}

static void set_nonblocking(socket_t s)
{
#ifdef _WIN32
    u_long on = 1;
    ioctlsocket(s, FIONBIO, &on);
#else
    fcntl(s, F_SETFL, fcntl(s, F_GETFL, 0) | O_NONBLOCK);
#endif
}

/* ------------------------------------------------------------------ clients and rooms */

typedef struct {
    char *data;
    size_t len, cap;
} Buf;

static void buf_append(Buf *b, const char *p, size_t n)
{
    if (b->len + n > b->cap) {
        while (b->len + n > b->cap)
            b->cap = b->cap ? b->cap * 2 : 1024;
        b->data = xrealloc(b->data, b->cap);
    }
    memcpy(b->data + b->len, p, n);
    b->len += n;
}

typedef struct Client {
    socket_t sock;
    Buf in, out;
    size_t out_sent;              /* bytes of out already sent */
    int room;                     /* -1: not joined */
    char name[33];
    int quitting;                 /* BYE queued: close once out is empty */
    int dead;                     /* to be removed at the end of this loop iteration */
} Client;

typedef struct {
    char name[33];
    Client **members;
    size_t n, cap;
} Room;

static Client **clients;
static size_t n_clients, cap_clients;
static Room *rooms;
static size_t n_rooms, cap_rooms;

static int find_room(const char *name)
{
    for (size_t i = 0; i < n_rooms; i++)
        if (strcmp(rooms[i].name, name) == 0)
            return (int)i;
    if (n_rooms == cap_rooms) {
        cap_rooms = cap_rooms ? cap_rooms * 2 : 16;
        rooms = xrealloc(rooms, cap_rooms * sizeof(Room));
    }
    Room *r = &rooms[n_rooms];
    memset(r, 0, sizeof *r);
    strcpy(r->name, name);
    return (int)n_rooms++;
}

static void leave_room(Client *c)
{
    if (c->room < 0)
        return;
    Room *r = &rooms[c->room];
    for (size_t i = 0; i < r->n; i++) {
        if (r->members[i] == c) {
            r->members[i] = r->members[--r->n];   /* order of members does not matter */
            break;
        }
    }
    c->room = -1;
}

/* Sends as much of c's pending output as the socket takes now. */
static void flush_client(Client *c)
{
    while (c->out_sent < c->out.len && !c->dead) {
        int n = send(c->sock, c->out.data + c->out_sent, (int)(c->out.len - c->out_sent), SEND_FLAGS);
        if (n > 0) {
            c->out_sent += (size_t)n;
        } else {
            if (n < 0 && WOULD_BLOCK())
                return;
            c->dead = 1;                           /* gone away: writes to it are ignored */
        }
    }
    if (c->out_sent == c->out.len) {
        c->out.len = c->out_sent = 0;
        if (c->quitting)
            c->dead = 1;                           /* BYE is out: close */
    }
}

static void reply(Client *c, const char *text)
{
    buf_append(&c->out, text, strlen(text));
    flush_client(c);
}

/* 1..32 characters of A-Z a-z 0-9 _ - */
static int valid_name(const char *s, size_t n)
{
    if (n < 1 || n > 32)
        return 0;
    for (size_t i = 0; i < n; i++) {
        char ch = s[i];
        if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '_' || ch == '-'))
            return 0;
    }
    return 1;
}

static int shutting_down;

/* Handles one line (without its line end). */
static void command(Client *c, const char *line, size_t len)
{
    if (len >= 4 && memcmp(line, "MSG ", 4) == 0 && c->room >= 0) {
        Room *r = &rooms[c->room];
        size_t head = strlen(r->name) + 1 + strlen(c->name) + 2;
        char *msg = xrealloc(NULL, head + (len - 4) + 1);
        sprintf(msg, "%s %s: ", r->name, c->name);
        memcpy(msg + head, line + 4, len - 4);
        msg[head + len - 4] = '\n';
        for (size_t i = 0; i < r->n; i++) {
            buf_append(&r->members[i]->out, msg, head + len - 3);
            flush_client(r->members[i]);
        }
        free(msg);
    } else if (len >= 5 && memcmp(line, "JOIN ", 5) == 0 && c->room < 0) {
        const char *room = line + 5, *sp = memchr(room, ' ', len - 5);
        const char *name = sp ? sp + 1 : NULL;
        size_t room_len = sp ? (size_t)(sp - room) : 0, name_len = sp ? (size_t)(line + len - name) : 0;
        if (!sp || !valid_name(room, room_len) || !valid_name(name, name_len)) {
            reply(c, "ERR\n");
            return;
        }
        char room_name[33];
        memcpy(room_name, room, room_len);
        room_name[room_len] = '\0';
        memcpy(c->name, name, name_len);
        c->name[name_len] = '\0';
        c->room = find_room(room_name);
        Room *r = &rooms[c->room];
        if (r->n == r->cap) {
            r->cap = r->cap ? r->cap * 2 : 32;
            r->members = xrealloc(r->members, r->cap * sizeof(Client *));
        }
        r->members[r->n++] = c;
        reply(c, "OK\n");
    } else if (len == 4 && memcmp(line, "QUIT", 4) == 0) {
        leave_room(c);
        c->quitting = 1;
        reply(c, "BYE\n");
    } else if (len == 8 && memcmp(line, "SHUTDOWN", 8) == 0) {
        reply(c, "BYE\n");
        shutting_down = 1;
    } else {
        reply(c, "ERR\n");
    }
}

/* Reads what has arrived and runs every complete line. */
static void read_client(Client *c)
{
    char tmp[16384];
    int n = recv(c->sock, tmp, sizeof tmp, 0);
    if (n <= 0) {
        if (n < 0 && WOULD_BLOCK())
            return;
        c->dead = 1;                               /* disconnected without QUIT */
        return;
    }
    buf_append(&c->in, tmp, (size_t)n);
    size_t start = 0;
    for (;;) {
        char *nl = memchr(c->in.data + start, '\n', c->in.len - start);
        if (!nl)
            break;
        size_t len = (size_t)(nl - (c->in.data + start));
        if (len > 0 && c->in.data[start + len - 1] == '\r')
            len--;                                 /* "\r\n" line end */
        command(c, c->in.data + start, len);
        start = (size_t)(nl - c->in.data) + 1;
        if (c->quitting || c->dead || shutting_down)
            break;
    }
    memmove(c->in.data, c->in.data + start, c->in.len - start);
    c->in.len -= start;
}

static void close_client(Client *c)
{
    leave_room(c);
    CLOSE_SOCKET(c->sock);
    free(c->in.data);
    free(c->out.data);
    free(c);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: chat-server port\n");
        return 2;
    }
#ifdef _WIN32
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0)
        die("WSAStartup failed");
#else
    signal(SIGPIPE, SIG_IGN);
#endif
    socket_t listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (listener == INVALID_SOCKET)
        die("socket failed");
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)atoi(argv[1]));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(listener, (struct sockaddr *)&addr, sizeof addr) != 0)
        die("bind failed");
    if (listen(listener, 512) != 0)
        die("listen failed");
    set_nonblocking(listener);

    struct pollfd *fds = NULL;
    size_t cap_fds = 0;
    while (!shutting_down) {
        /* One pollfd per socket: the listener first, then every client. */
        if (cap_fds < n_clients + 1) {
            cap_fds = (n_clients + 1) * 2;
            fds = xrealloc(fds, cap_fds * sizeof(struct pollfd));
        }
        fds[0].fd = listener;
        fds[0].events = POLLIN;
        fds[0].revents = 0;
        for (size_t i = 0; i < n_clients; i++) {
            fds[i + 1].fd = clients[i]->sock;
            fds[i + 1].events = (short)(clients[i]->quitting ? 0 : POLLIN);
            if (clients[i]->out.len > clients[i]->out_sent)
                fds[i + 1].events |= POLLOUT;
            fds[i + 1].revents = 0;
        }
        size_t polled = n_clients;
        if (poll(fds, (unsigned long)(polled + 1), -1) < 0)
            die("poll failed");

        for (size_t i = 0; i < polled && !shutting_down; i++) {
            Client *c = clients[i];
            short ev = fds[i + 1].revents;
            if (ev & POLLOUT)
                flush_client(c);
            if ((ev & (POLLIN | POLLHUP | POLLERR)) && !c->quitting && !c->dead)
                read_client(c);
            else if ((ev & (POLLHUP | POLLERR)) && !(ev & POLLIN))
                c->dead = 1;
        }
        if (fds[0].revents & POLLIN) {                      /* accept every waiting connection */
            for (;;) {
                socket_t s = accept(listener, NULL, NULL);
                if (s == INVALID_SOCKET)
                    break;
                set_nonblocking(s);
                Client *c = calloc(1, sizeof(Client));
                if (!c)
                    die("out of memory");
                c->sock = s;
                c->room = -1;
                if (n_clients == cap_clients) {
                    cap_clients = cap_clients ? cap_clients * 2 : 64;
                    clients = xrealloc(clients, cap_clients * sizeof(Client *));
                }
                clients[n_clients++] = c;
            }
        }
        /* Remove closed clients (keeping the order of the rest). */
        size_t kept = 0;
        for (size_t i = 0; i < n_clients; i++) {
            if (clients[i]->dead && !shutting_down)
                close_client(clients[i]);
            else
                clients[kept++] = clients[i];
        }
        n_clients = kept;
    }

    /* SHUTDOWN: deliver the pending BYE (blocking), then close every connection. */
    for (size_t i = 0; i < n_clients; i++) {
        Client *c = clients[i];
        if (c->out.len > c->out_sent && !c->dead) {
#ifdef _WIN32
            u_long off = 0;
            ioctlsocket(c->sock, FIONBIO, &off);
#else
            fcntl(c->sock, F_SETFL, fcntl(c->sock, F_GETFL, 0) & ~O_NONBLOCK);
#endif
            flush_client(c);
        }
        close_client(c);
    }
    CLOSE_SOCKET(listener);
#ifdef _WIN32
    WSACleanup();
#endif
    return 0;
}
