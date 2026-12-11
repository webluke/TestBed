/*
 * Task: http - minimal HTTP/1.1 server on raw TCP sockets.
 *
 * C's standard library has no networking at all, so this uses the operating system's socket
 * API instead (not the C standard library): Winsock2 on Windows (linked with ws2_32) and BSD /
 * POSIX sockets on Linux and macOS. A few macros hide the small differences between the two.
 *
 * Design: one thread, one blocking accept() loop. For each connection: read until the end of
 * the request headers ("\r\n\r\n"), route on the path of the request line, send the whole
 * response (headers + body) with a single send() so Nagle's algorithm cannot delay it, then
 * close. Connections that send nothing (the harness's readiness probe) are simply closed.
 * /shutdown answers "bye" and leaves the loop so the process exits with code 0.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
typedef SOCKET socket_t;
#  define CLOSE_SOCKET closesocket
#  define SHUT_WR_FLAG SD_SEND
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <signal.h>
#  include <sys/socket.h>
#  include <sys/time.h>
#  include <unistd.h>
typedef int socket_t;
#  define INVALID_SOCKET (-1)
#  define CLOSE_SOCKET close
#  define SHUT_WR_FLAG SHUT_WR
#endif

#define REQUEST_MAX 8192

/* Sends all of buf, looping over partial writes. */
static void send_all(socket_t s, const char *buf, size_t len)
{
    while (len > 0) {
        int n = send(s, buf, (int)len, 0);
        if (n <= 0)
            return;
        buf += n;
        len -= (size_t)n;
    }
}

static void respond(socket_t s, int status, const char *content_type, const char *body, size_t body_len)
{
    const char *reason = status == 200 ? "OK" : "Not Found";
    char head[256];
    int head_len = snprintf(head, sizeof head,
                            "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %zu\r\n"
                            "Connection: close\r\n\r\n",
                            status, reason, content_type, body_len);
    char *msg = malloc((size_t)head_len + body_len);
    if (!msg)
        return;
    memcpy(msg, head, (size_t)head_len);
    memcpy(msg + head_len, body, body_len);
    send_all(s, msg, (size_t)head_len + body_len);
    free(msg);
}

/* Builds {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} into a malloc'd buffer. */
static char *json_body(long k, size_t *len_out)
{
    if (k < 0)
        k = 0;
    long long sum = 0;
    for (long i = 0; i < k; i++)
        sum += (long long)i * i;

    size_t cap = 64 + (size_t)k * 32;               /* each item is at most ~25 bytes */
    char *buf = malloc(cap);
    if (!buf)
        return NULL;
    size_t len = (size_t)snprintf(buf, cap, "{\"n\":%ld,\"sum\":%lld,\"items\":[", k, sum);
    for (long i = 0; i < k; i++)
        len += (size_t)snprintf(buf + len, cap - len, "%s{\"id\":%ld,\"sq\":%lld}",
                                i ? "," : "", i, (long long)i * i);
    len += (size_t)snprintf(buf + len, cap - len, "]}");
    *len_out = len;
    return buf;
}

/* Returns the integer value of parameter "n" in a query string like "n=10&x=y" (0 if absent). */
static long query_n(const char *query)
{
    for (const char *p = query; p && *p; ) {
        if (p[0] == 'n' && p[1] == '=')
            return strtol(p + 2, NULL, 10);
        p = strchr(p, '&');
        if (p)
            p++;
    }
    return 0;
}

/* Handles one connection. Returns 1 when the server should shut down. */
static int handle(socket_t s)
{
    char req[REQUEST_MAX + 1];
    size_t len = 0;
    while (len < REQUEST_MAX) {
        int n = recv(s, req + len, (int)(REQUEST_MAX - len), 0);
        if (n <= 0)
            break;                                  /* closed (readiness probe), error or timeout */
        len += (size_t)n;
        req[len] = '\0';
        if (strstr(req, "\r\n\r\n"))
            break;
    }
    req[len] = '\0';
    if (len == 0)
        return 0;

    /* Request line: METHOD SP target SP version. Cut the target out and split off the query. */
    char *target = strchr(req, ' ');
    if (!target)
        return 0;
    target++;
    char *end = strpbrk(target, " \r\n");
    if (end)
        *end = '\0';
    char *query = strchr(target, '?');
    if (query)
        *query++ = '\0';

    if (strcmp(target, "/") == 0) {
        respond(s, 200, "text/plain", "Hello, World!", 13);
    } else if (strcmp(target, "/json") == 0) {
        size_t body_len = 0;
        char *body = json_body(query_n(query), &body_len);
        if (body) {
            respond(s, 200, "application/json", body, body_len);
            free(body);
        }
    } else if (strcmp(target, "/shutdown") == 0) {
        respond(s, 200, "text/plain", "bye", 3);
        return 1;
    } else {
        respond(s, 404, "text/plain", "Not Found", 9);
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: http port\n");
        return 1;
    }
#ifdef _WIN32
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        fprintf(stderr, "WSAStartup failed\n");
        return 1;
    }
#endif

    socket_t server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (server == INVALID_SOCKET) {
        fprintf(stderr, "socket() failed\n");
        return 1;
    }
#ifndef _WIN32
    /* A client that disconnects early must not kill the server with SIGPIPE. */
    signal(SIGPIPE, SIG_IGN);
    /* Allow an immediate restart on the same port (on Windows SO_REUSEADDR means something else). */
    int yes = 1;
    setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
#endif

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)atoi(argv[1]));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);  /* 127.0.0.1 */
    if (bind(server, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(server, SOMAXCONN) != 0) {
        fprintf(stderr, "cannot listen on 127.0.0.1:%s\n", argv[1]);
        return 1;
    }

    int done = 0;
    while (!done) {
        socket_t client = accept(server, NULL, NULL);
        if (client == INVALID_SOCKET)
            continue;
        /* Don't let a silent client block the single-threaded loop forever: 5 s receive timeout. */
#ifdef _WIN32
        DWORD timeout_ms = 5000;
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, (const char *)&timeout_ms, sizeof timeout_ms);
#else
        struct timeval tv = { 5, 0 };
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
#endif
        done = handle(client);
        shutdown(client, SHUT_WR_FLAG);             /* send FIN after the response data */
        CLOSE_SOCKET(client);
    }

    CLOSE_SOCKET(server);
#ifdef _WIN32
    WSACleanup();
#endif
    return 0;
}
