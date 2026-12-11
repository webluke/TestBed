// Task: backup-sync - hash a source and a destination tree with SHA-256, print a sync plan
// (COPY / DELETE / SAME per path, sorted by UTF-8 bytes) and copy new and changed files.
//
// Approach: each tree is listed with Foundation's -[NSFileManager contentsOfDirectoryAtPath:error:]
// and an explicit stack of folders; the file type comes from -attributesOfItemAtPath:error:.
// Relative paths are joined with "/". Each file is read whole into an NSData (the largest is under
// 1 MB) and hashed; path -> hex digest goes into an NSMutableDictionary (NSString equality is
// literal, so names that differ only in Unicode normalisation stay different). Paths are sorted by
// their UTF-8 bytes (strcmp on -UTF8String; -compare: would order by UTF-16 units and treat
// canonically equivalent strings as equal).
//
// COPY files are written through POSIX mkdir/open/write with the path's -UTF8String: Apple's
// Foundation passes paths through -fileSystemRepresentation, which decomposes names (NFD), so
// `ñandú.JPG` would be created under different bytes (APFS keeps names as given); the spec wants
// names written back unchanged. Reading through Foundation is fine (lookups are normalisation-
// insensitive on APFS).
//
// Neither Apple's Foundation nor GNUstep Base has a SHA-256 API (CommonCrypto is a separate
// Apple library), so FIPS 180-4 SHA-256 is written by hand in C below.

#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// ---------------------------------------------------------------- SHA-256

static const uint32_t k256[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};

#define ROTR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))

/// Compresses one 64-byte block into the state.
static void compress(uint32_t h[8], const uint8_t *block)
{
    uint32_t w[64];
    for (int t = 0; t < 16; t++) {
        w[t] = (uint32_t)block[t * 4] << 24 | (uint32_t)block[t * 4 + 1] << 16 | (uint32_t)block[t * 4 + 2] << 8 | block[t * 4 + 3];
    }
    for (int t = 16; t < 64; t++) {
        uint32_t s0 = ROTR(w[t - 15], 7) ^ ROTR(w[t - 15], 18) ^ (w[t - 15] >> 3);
        uint32_t s1 = ROTR(w[t - 2], 17) ^ ROTR(w[t - 2], 19) ^ (w[t - 2] >> 10);
        w[t] = w[t - 16] + s0 + w[t - 7] + s1;
    }
    uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int t = 0; t < 64; t++) {
        uint32_t t1 = hh + (ROTR(e, 6) ^ ROTR(e, 11) ^ ROTR(e, 25)) + ((e & f) ^ (~e & g)) + k256[t] + w[t];
        uint32_t t2 = (ROTR(a, 2) ^ ROTR(a, 13) ^ ROTR(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        hh = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    h[0] += a; h[1] += b; h[2] += c; h[3] += d;
    h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
}

/// SHA-256 of `data` as 64 lower-case hex digits.
static NSString *sha256Hex(NSData *data)
{
    uint32_t h[8] = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
    const uint8_t *bytes = [data bytes];
    size_t length = [data length], full = length / 64 * 64;
    for (size_t off = 0; off < full; off += 64) compress(h, bytes + off);
    // Padding: 0x80, zeros, then the bit length as a 64-bit big-endian number.
    uint8_t tail[128] = { 0 };
    size_t rest = length - full, tailLength = rest < 56 ? 64 : 128;
    memcpy(tail, bytes + full, rest);
    tail[rest] = 0x80;
    uint64_t bits = (uint64_t)length * 8;
    for (int i = 0; i < 8; i++) tail[tailLength - 1 - i] = (uint8_t)(bits >> (8 * i));
    for (size_t off = 0; off < tailLength; off += 64) compress(h, tail + off);
    char hex[65];
    for (int i = 0; i < 8; i++) snprintf(hex + 8 * i, 9, "%08x", h[i]);
    return [NSString stringWithUTF8String:hex];
}

// ---------------------------------------------------------------- trees

/// Relative path ("/"-separated) -> SHA-256 hex of every regular file under `root`.
static NSMutableDictionary *scan(NSString *root)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSMutableArray *stack = [NSMutableArray arrayWithObject:@""];      // relative folder paths
    while ([stack count] > 0) {
        NSString *rel = [NSString stringWithString:[stack lastObject]];   // outlives its removal (MRC)
        [stack removeLastObject];
        @autoreleasepool {
            NSString *dir = [rel length] == 0 ? root : [NSString stringWithFormat:@"%@/%@", root, rel];
            NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL];
            if (names == nil) {
                fprintf(stderr, "cannot list %s\n", [dir UTF8String]);
                exit(1);
            }
            for (NSUInteger i = 0; i < [names count]; i++) {
                NSString *name = [names objectAtIndex:i];
                NSString *relPath = [rel length] == 0 ? name : [NSString stringWithFormat:@"%@/%@", rel, name];
                NSString *full = [NSString stringWithFormat:@"%@/%@", dir, name];
                NSString *type = [[fm attributesOfItemAtPath:full error:NULL] fileType];
                if ([type isEqualToString:NSFileTypeDirectory]) {
                    [stack addObject:relPath];
                } else if ([type isEqualToString:NSFileTypeRegular]) {
                    NSData *data = [NSData dataWithContentsOfFile:full];
                    if (data == nil) {
                        fprintf(stderr, "cannot read %s\n", [full UTF8String]);
                        exit(1);
                    }
                    [out setObject:sha256Hex(data) forKey:relPath];
                }
            }
        }
    }
    return out;
}

/// Writes one copied file, creating its folders; the path's own UTF-8 bytes are used as the name.
static BOOL writeCopy(const char *target, NSData *data)
{
    char folder[4096];
    for (const char *p = strchr(target + 1, '/'); p != NULL; p = strchr(p + 1, '/')) {
        size_t len = (size_t)(p - target);
        if (len >= sizeof folder) return NO;
        memcpy(folder, target, len);
        folder[len] = '\0';
        mkdir(folder, 0755);                                            // every parent folder; EEXIST is fine
    }
    int fd = open(target, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return NO;
    const char *bytes = [data bytes];
    size_t left = [data length];
    while (left > 0) {
        ssize_t n = write(fd, bytes, left);
        if (n <= 0) { close(fd); return NO; }
        bytes += n;
        left -= (size_t)n;
    }
    return close(fd) == 0;
}

static NSInteger byUTF8Bytes(id a, id b, void *context)
{
    (void)context;
    int c = strcmp([a UTF8String], [b UTF8String]);
    return c < 0 ? NSOrderedAscending : c > 0 ? NSOrderedDescending : NSOrderedSame;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 4) {
            fprintf(stderr, "usage: backup-sync source-dir destination-dir output-dir\n");
            return 1;
        }
        NSString *srcRoot = [NSString stringWithUTF8String:argv[1]], *dstRoot = [NSString stringWithUTF8String:argv[2]];
        NSMutableDictionary *src = scan(srcRoot), *dst = scan(dstRoot);
        mkdir(argv[3], 0755);                                           // even if nothing is copied

        NSMutableSet *all = [NSMutableSet setWithArray:[src allKeys]];
        [all addObjectsFromArray:[dst allKeys]];
        NSArray *paths = [[all allObjects] sortedArrayUsingFunction:byUTF8Bytes context:NULL];
        long long copy = 0, del = 0, same = 0, copiedBytes = 0;
        NSMutableData *plan = [NSMutableData data];
        for (NSUInteger i = 0; i < [paths count]; i++) {
            @autoreleasepool {
                NSString *rel = [paths objectAtIndex:i];
                NSString *s = [src objectForKey:rel], *d = [dst objectForKey:rel];
                const char *kind;
                if (s != nil && [s isEqualToString:d]) {
                    kind = "SAME";
                    same++;
                } else if (s != nil) {
                    kind = "COPY";
                    copy++;
                    NSData *data = [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"%@/%@", srcRoot, rel]];
                    char target[4096];
                    snprintf(target, sizeof target, "%s/%s", argv[3], [rel UTF8String]);
                    if (data == nil || !writeCopy(target, data)) {
                        fprintf(stderr, "cannot copy %s\n", [rel UTF8String]);
                        return 1;
                    }
                    copiedBytes += (long long)[data length];
                } else {
                    kind = "DELETE";
                    del++;
                }
                NSString *line = [NSString stringWithFormat:@"%s\t%@\t%@\n", kind, rel, s != nil ? s : d];
                [plan appendData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            }
        }
        printf("src_files=%lu\ndst_files=%lu\ncopy=%lld\ndelete=%lld\nsame=%lld\ncopied_bytes=%lld\n",
               (unsigned long)[src count], (unsigned long)[dst count], copy, del, same, copiedBytes);
        fflush(stdout);
        fwrite([plan bytes], 1, [plan length], stdout);
    }
    return 0;
}
