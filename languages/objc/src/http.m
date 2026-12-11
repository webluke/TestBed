// Task: http - minimal HTTP/1.1 server on 127.0.0.1:<port> until GET /shutdown.
//
// Approach: Foundation has no HTTP server (NSURLSession is client-only), and its stream/socket
// classes differ between Apple and GNUstep, so the listening socket uses the POSIX (BSD) socket
// API, which Objective-C inherits from C: socket/bind/listen/accept/recv/send. Foundation is used
// for the HTTP-level work: routing on NSString paths, building the JSON body with
// NSMutableString and encoding responses as NSData.
//
// One thread serves connections one at a time: read until the end of the request head
// ("\r\n\r\n"), route on the path, send a response with Content-Length and `Connection: close`,
// then close the connection. That matches what the harness sends (Connection: close). Each
// connection runs inside its own @autoreleasepool so temporary objects are freed right away.

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

/// Creates a listening TCP socket bound to 127.0.0.1:port, or returns -1.
static int listenOn(int port)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);              // 127.0.0.1
    if (bind(fd, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(fd, 128) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/// Writes every byte, looping over partial sends.
static void sendAll(int fd, NSData *data)
{
    const char *bytes = [data bytes];
    NSUInteger left = [data length];
    while (left > 0) {
        ssize_t n = send(fd, bytes, left, 0);
        if (n <= 0) return;
        bytes += n;
        left -= (NSUInteger)n;
    }
}

/// Reads until the end of the request head and returns the request target ("/json?n=10"),
/// or nil if the client closed the connection without sending a request.
static NSString *readRequestTarget(int fd)
{
    char buffer[65536];
    size_t used = 0;
    while (used < sizeof buffer - 1) {
        ssize_t n = recv(fd, buffer + used, sizeof buffer - 1 - used, 0);
        if (n <= 0) break;
        used += (size_t)n;
        buffer[used] = '\0';
        if (strstr(buffer, "\r\n\r\n") != NULL) break;
    }
    buffer[used] = '\0';

    // Request line: METHOD SP target SP version
    char *target = strchr(buffer, ' ');
    if (target == NULL) return nil;
    target++;
    char *end = strpbrk(target, " \r\n");
    if (end == NULL) return nil;
    *end = '\0';
    return [NSString stringWithUTF8String:target];
}

/// The /json body: {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]}
static NSString *jsonBody(long n)
{
    NSMutableString *items = [NSMutableString string];
    long long sum = 0;
    for (long i = 0; i < n; i++) {
        long long sq = (long long)i * i;
        sum += sq;
        [items appendFormat:(i == 0 ? @"{\"id\":%ld,\"sq\":%lld}" : @",{\"id\":%ld,\"sq\":%lld}"), i, sq];
    }
    return [NSString stringWithFormat:@"{\"n\":%ld,\"sum\":%lld,\"items\":[%@]}", n, sum, items];
}

/// Returns the integer value of `name` in a query string such as "n=10&x=y" (0 if absent).
static long queryInteger(NSString *query, NSString *name)
{
    NSString *prefix = [name stringByAppendingString:@"="];
    NSArray *pairs = [query componentsSeparatedByString:@"&"];
    for (NSUInteger i = 0; i < [pairs count]; i++) {
        NSString *pair = [pairs objectAtIndex:i];
        if ([pair hasPrefix:prefix]) return (long)[[pair substringFromIndex:[prefix length]] integerValue];
    }
    return 0;
}

static void respond(int fd, int status, NSString *type, NSString *body)
{
    NSData *bodyData = [body dataUsingEncoding:NSUTF8StringEncoding];
    NSString *head = [NSString stringWithFormat:
        @"HTTP/1.1 %d %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
        status, status == 200 ? @"OK" : @"Not Found", type, (unsigned long)[bodyData length]];
    NSMutableData *response = [NSMutableData dataWithData:[head dataUsingEncoding:NSUTF8StringEncoding]];
    [response appendData:bodyData];
    sendAll(fd, response);
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: http port\n");
            return 1;
        }
        signal(SIGPIPE, SIG_IGN);     // a client hanging up early must not kill the server
        int server = listenOn(atoi(argv[1]));
        if (server < 0) {
            perror("listen");
            return 1;
        }

        BOOL running = YES;
        while (running) {
            int client = accept(server, NULL, NULL);
            if (client < 0) continue;
            @autoreleasepool {
                NSString *target = readRequestTarget(client);
                if (target != nil) {
                    NSRange mark = [target rangeOfString:@"?"];
                    NSString *path = mark.location == NSNotFound ? target : [target substringToIndex:mark.location];
                    NSString *query = mark.location == NSNotFound ? @"" : [target substringFromIndex:mark.location + 1];

                    if ([path isEqualToString:@"/"]) {
                        respond(client, 200, @"text/plain", @"Hello, World!");
                    } else if ([path isEqualToString:@"/json"]) {
                        respond(client, 200, @"application/json", jsonBody(queryInteger(query, @"n")));
                    } else if ([path isEqualToString:@"/shutdown"]) {
                        respond(client, 200, @"text/plain", @"bye");
                        running = NO;
                    } else {
                        respond(client, 404, @"text/plain", @"Not Found");
                    }
                }
            }
            shutdown(client, SHUT_WR);
            close(client);
        }
        close(server);
    }
    return 0;
}
