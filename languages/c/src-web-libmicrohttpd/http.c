/*
 * Task: http - minimal HTTP/1.1 server.
 *
 * Third-party variant: GNU libmicrohttpd 1.0.11 (LGPL-2.1+, linked dynamically) parses the
 * requests, writes the status line and headers (Content-Length included) and manages the
 * connections. Like the standard-library C version it serves from one thread: the daemon runs in
 * external polling mode and main() drives it with MHD_run_wait until /shutdown has been answered
 * (the request-completed callback sets the flag), then stops the daemon and exits with 0.
 * Query arguments come from MHD's own parser (MHD_lookup_connection_value).
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <sys/socket.h>
#endif
#include <microhttpd.h>

static volatile int done;

/* Builds {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} into a malloc'd buffer. */
static char *json_body(long k, size_t *len_out)
{
    if (k < 0)
        k = 0;
    long long sum = 0;
    for (long i = 0; i < k; i++)
        sum += (long long)i * i;
    size_t cap = 64 + (size_t)k * 32;
    char *buf = malloc(cap);
    if (!buf)
        return NULL;
    size_t len = (size_t)snprintf(buf, cap, "{\"n\":%ld,\"sum\":%lld,\"items\":[", k, sum);
    for (long i = 0; i < k; i++)
        len += (size_t)snprintf(buf + len, cap - len, "%s{\"id\":%ld,\"sq\":%lld}", i ? "," : "", i, (long long)i * i);
    len += (size_t)snprintf(buf + len, cap - len, "]}");
    *len_out = len;
    return buf;
}

static enum MHD_Result reply(struct MHD_Connection *c, unsigned status, const char *type, void *body, size_t len,
                             enum MHD_ResponseMemoryMode mode)
{
    struct MHD_Response *r = MHD_create_response_from_buffer(len, body, mode);
    if (!r)
        return MHD_NO;
    MHD_add_response_header(r, MHD_HTTP_HEADER_CONTENT_TYPE, type);
    enum MHD_Result ret = MHD_queue_response(c, status, r);
    MHD_destroy_response(r);
    return ret;
}

static enum MHD_Result handler(void *cls, struct MHD_Connection *c, const char *url, const char *method,
                               const char *version, const char *upload_data, size_t *upload_data_size, void **req_cls)
{
    (void)cls; (void)method; (void)version; (void)upload_data;
    if (*req_cls == NULL) {                 /* first call: headers only */
        *req_cls = c;
        return MHD_YES;
    }
    if (*upload_data_size) {                /* ignore any request body */
        *upload_data_size = 0;
        return MHD_YES;
    }
    if (strcmp(url, "/") == 0)
        return reply(c, MHD_HTTP_OK, "text/plain", "Hello, World!", 13, MHD_RESPMEM_PERSISTENT);
    if (strcmp(url, "/json") == 0) {
        const char *n = MHD_lookup_connection_value(c, MHD_GET_ARGUMENT_KIND, "n");
        size_t len;
        char *body = json_body(n ? strtol(n, NULL, 10) : 0, &len);
        return body ? reply(c, MHD_HTTP_OK, "application/json", body, len, MHD_RESPMEM_MUST_FREE) : MHD_NO;
    }
    if (strcmp(url, "/shutdown") == 0) {
        *req_cls = (void *)&done;           /* marks this request: stop once it has been sent */
        return reply(c, MHD_HTTP_OK, "text/plain", "bye", 3, MHD_RESPMEM_PERSISTENT);
    }
    return reply(c, MHD_HTTP_NOT_FOUND, "text/plain", "Not Found", 9, MHD_RESPMEM_PERSISTENT);
}

static void completed(void *cls, struct MHD_Connection *c, void **req_cls, enum MHD_RequestTerminationCode toe)
{
    (void)cls; (void)c; (void)toe;
    if (*req_cls == (void *)&done)
        done = 1;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: http port\n");
        return 1;
    }
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)atoi(argv[1]));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);   /* 127.0.0.1 */
    struct MHD_Daemon *d = MHD_start_daemon(MHD_USE_AUTO, (uint16_t)atoi(argv[1]), NULL, NULL, handler, NULL,
                                            MHD_OPTION_SOCK_ADDR, (struct sockaddr *)&addr,
                                            MHD_OPTION_NOTIFY_COMPLETED, completed, NULL,
                                            MHD_OPTION_END);
    if (!d) {
        fprintf(stderr, "cannot listen on 127.0.0.1:%s\n", argv[1]);
        return 1;
    }
    while (!done)
        MHD_run_wait(d, -1);
    MHD_stop_daemon(d);
    return 0;
}
