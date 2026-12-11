// Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
//
// Approach: NSFileHandle reads up to 65536 bytes at a time into an NSData; each chunk is fed
// through a hand-written, table-driven CRC-32 (IEEE 802.3 polynomial 0xEDB88320) and written to
// the output handle. No library CRC is used, as the task requires.
//
// Objective-C notes: NSFileManager creates (or truncates) the output file first, because
// +fileHandleForWritingAtPath: only opens existing files. Every chunk is an autoreleased NSData,
// so each loop iteration has its own @autoreleasepool to free it immediately. The CRC loop is
// plain C over the chunk's -bytes.

#import <Foundation/Foundation.h>
#include <stdio.h>

enum { CHUNK_SIZE = 65536 };

/// Fills the 256-entry lookup table for the reflected CRC-32 polynomial.
static void makeCrcTable(uint32_t table[256])
{
    for (uint32_t n = 0; n < 256; n++) {
        uint32_t c = n;
        for (int k = 0; k < 8; k++)
            c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        table[n] = c;
    }
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: fileio input output\n");
            return 1;
        }
        NSString *inputPath = [NSString stringWithUTF8String:argv[1]];
        NSString *outputPath = [NSString stringWithUTF8String:argv[2]];

        NSFileHandle *input = [NSFileHandle fileHandleForReadingAtPath:inputPath];
        BOOL created = [[NSFileManager defaultManager] createFileAtPath:outputPath
                                                               contents:nil
                                                             attributes:nil];
        NSFileHandle *output = created ? [NSFileHandle fileHandleForWritingAtPath:outputPath] : nil;
        if (input == nil || output == nil) {
            fprintf(stderr, "cannot open %s or %s\n", argv[1], argv[2]);
            return 1;
        }

        uint32_t table[256];
        makeCrcTable(table);
        uint32_t crc = 0xFFFFFFFFu;
        unsigned long long total = 0;

        BOOL more = YES;
        while (more) {
            @autoreleasepool {
                NSData *chunk = [input readDataOfLength:CHUNK_SIZE];
                NSUInteger count = [chunk length];
                if (count == 0) {
                    more = NO;
                } else {
                    const uint8_t *bytes = [chunk bytes];
                    for (NSUInteger i = 0; i < count; i++)
                        crc = table[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
                    [output writeData:chunk];
                    total += count;
                }
            }
        }
        [input closeFile];
        [output closeFile];
        crc ^= 0xFFFFFFFFu;

        printf("bytes=%llu\n", total);
        printf("crc32=%08x\n", (unsigned int)crc);
    }
    return 0;
}
