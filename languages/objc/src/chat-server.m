// Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//
// Approach: Foundation has no TCP server API that is the same on Apple and GNUstep, so the
// server uses POSIX sockets from C, as the http task does. One NSThread per connection (500 at
// the default size; started with +detachNewThreadSelector:toTarget:withObject:, since GNUstep with
// the GCC runtime has no blocks) reads lines from its own C buffer and handles them in order. A
// client's socket is shared with the other threads behind an NSLock (the write lock), so a reply
// (OK, ERR, BYE) never interleaves with a broadcast line. Each room is an NSLock around its
// NSMutableArray of members, held while a message is written to every member: all receivers see
// one room's messages in the same order, and a sender's messages in the order it sent them.
// Joining adds the member and writes its OK under the same room lock, so a member gets exactly the
// messages processed after its OK. Nothing is dropped: a slow reader makes the broadcasting thread
// wait in send(). Writes to a client that has gone away fail and are ignored.
//
// Lines are handled as bytes, so a message's text is passed through exactly as it arrived.
// TCP_NODELAY is set on every connection (chat lines are small and latency matters). SHUTDOWN
// answers BYE and ends the process, which closes every connection.
//
// Memory management: the file builds with ARC (macOS) and manual reference counting (GNUstep):
// the objects made with alloc/init are released through BENCH_RELEASE, a no-op under ARC.

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#endif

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
    if (bind(fd, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(fd, SOMAXCONN) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/// One connection as seen by the other threads: its socket behind the write lock.
@interface Client : NSObject {
@public
    int fd;
    NSLock *writeLock;
}
- (id)initWithSocket:(int)socket;
- (void)send:(const void *)bytes length:(size_t)length;
@end

@implementation Client

- (id)initWithSocket:(int)socket
{
    if ((self = [super init])) {
        fd = socket;
        writeLock = [[NSLock alloc] init];
    }
    return self;
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
    [writeLock release];
    [super dealloc];
}
#endif

- (void)send:(const void *)bytes length:(size_t)length
{
    [writeLock lock];
    const char *p = bytes;
    while (length > 0) {                     // a client that has gone away is ignored
        ssize_t n = send(fd, p, length, 0);
        if (n <= 0) break;
        p += n;
        length -= (size_t)n;
    }
    [writeLock unlock];
}

@end

@interface Room : NSObject {
@public
    NSLock *lock;
    NSMutableArray *members;
}
@end

@implementation Room

- (id)init
{
    if ((self = [super init])) {
        lock = [[NSLock alloc] init];
        members = [[NSMutableArray alloc] init];
    }
    return self;
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
    [lock release];
    [members release];
    [super dealloc];
}
#endif

@end

static NSLock *roomsLock;
static NSMutableDictionary *rooms;           // name -> Room

static Room *roomNamed(NSString *name)
{
    [roomsLock lock];
    Room *r = [rooms objectForKey:name];
    if (r == nil) {
        r = [[Room alloc] init];
        [rooms setObject:r forKey:name];
        BENCH_RELEASE(r);                    // the dictionary keeps it
    }
    [roomsLock unlock];
    return r;
}

/// 1-32 characters of A-Z a-z 0-9 _ -
static BOOL validName(const char *s, size_t n)
{
    if (n < 1 || n > 32) return NO;
    for (size_t i = 0; i < n; i++) {
        char c = s[i];
        if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' || c == '-')) return NO;
    }
    return YES;
}

@interface Connection : NSObject
+ (void)serve:(NSNumber *)socket;
@end

@implementation Connection

/// Serves one connection until QUIT, SHUTDOWN or disconnect.
+ (void)serve:(NSNumber *)socket
{
    @autoreleasepool {
        int fd = [socket intValue];
        int one = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        Client *me = [[Client alloc] initWithSocket:fd];
        Room *room = nil;                    // the joined room
        char prefix[80];                     // "room name: "
        size_t prefixLength = 0;

        size_t cap = 65536, start = 0, end = 0, outCap = 4096;
        char *buf = malloc(cap), *out = malloc(outCap);
        BOOL quit = NO;
        while (!quit) {
            // The next line: from `start` up to the next '\n' (read more until there is one).
            char *nl = memchr(buf + start, '\n', end - start);
            if (nl == NULL) {
                if (start > 0) {
                    memmove(buf, buf + start, end - start);
                    end -= start;
                    start = 0;
                }
                if (end == cap) buf = realloc(buf, cap *= 2);
                ssize_t n = recv(fd, buf + end, cap - end, 0);
                if (n <= 0) break;           // disconnected without QUIT (a partial last line is dropped)
                end += (size_t)n;
                continue;
            }
            char *line = buf + start;
            size_t length = (size_t)(nl - line);
            start = (size_t)(nl - buf) + 1;
            if (length > 0 && line[length - 1] == '\r') length--;

            if (length >= 4 && memcmp(line, "MSG ", 4) == 0 && room != nil) {
                size_t total = prefixLength + length - 4 + 1;
                if (total > outCap) out = realloc(out, outCap = total * 2);
                memcpy(out, prefix, prefixLength);
                memcpy(out + prefixLength, line + 4, length - 4);
                out[total - 1] = '\n';
                [room->lock lock];
                for (NSUInteger i = 0; i < [room->members count]; i++) [[room->members objectAtIndex:i] send:out length:total];
                [room->lock unlock];
            } else if (length >= 5 && memcmp(line, "JOIN ", 5) == 0 && room == nil) {
                const char *args = line + 5, *argsEnd = line + length;
                const char *sp = memchr(args, ' ', (size_t)(argsEnd - args));
                if (sp == NULL || memchr(sp + 1, ' ', (size_t)(argsEnd - sp - 1)) != NULL ||
                    !validName(args, (size_t)(sp - args)) || !validName(sp + 1, (size_t)(argsEnd - sp - 1))) {
                    [me send:"ERR\n" length:4];
                    continue;
                }
                NSString *name = [[NSString alloc] initWithBytes:args length:(NSUInteger)(sp - args) encoding:NSASCIIStringEncoding];
                room = roomNamed(name);
                BENCH_RELEASE(name);
                [room->lock lock];
                [room->members addObject:me];
                [me send:"OK\n" length:3];   // under the room lock: before any message processed later
                [room->lock unlock];
                prefixLength = (size_t)(argsEnd - args);
                memcpy(prefix, args, prefixLength);
                memcpy(prefix + prefixLength, ": ", 2);
                prefixLength += 2;
            } else if (length == 4 && memcmp(line, "QUIT", 4) == 0) {
                quit = YES;
            } else if (length == 8 && memcmp(line, "SHUTDOWN", 8) == 0) {
                [me send:"BYE\n" length:4];
                shutdown(fd, SHUT_WR);
                exit(0);                     // closes every connection
            } else {
                [me send:"ERR\n" length:4];
            }
        }
        if (room != nil) {                   // leave the room (QUIT or disconnect)
            [room->lock lock];
            [room->members removeObjectIdenticalTo:me];
            [room->lock unlock];
        }
        if (quit) [me send:"BYE\n" length:4];
        shutdown(fd, SHUT_WR);
        close(fd);
        free(buf);
        free(out);
        BENCH_RELEASE(me);
    }
}

@end

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: chat-server port\n");
            return 1;
        }
        signal(SIGPIPE, SIG_IGN);            // a client hanging up early must not kill the server
        roomsLock = [[NSLock alloc] init];
        rooms = [[NSMutableDictionary alloc] init];
        int server = listenOn(atoi(argv[1]));
        if (server < 0) {
            perror("listen");
            return 1;
        }
        for (;;) {
            int client = accept(server, NULL, NULL);
            if (client < 0) continue;
            @autoreleasepool {
                [NSThread detachNewThreadSelector:@selector(serve:) toTarget:[Connection class] withObject:[NSNumber numberWithInt:client]];
            }
        }
    }
    return 0;
}
