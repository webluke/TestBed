// Task: hello - print one line. Measures process start-up cost.
//
// Objective-C notes: the program links Foundation (its standard library) like any Objective-C
// program, so loading the Objective-C runtime and Foundation is part of the measured cost.
// NSLog is not used because it writes to stderr and adds a timestamp; stdout is written with
// printf, which Objective-C inherits from C.

#import <Foundation/Foundation.h>
#include <stdio.h>

int main(void)
{
    @autoreleasepool {
        NSString *greeting = @"Hello, World!";
        printf("%s\n", [greeting UTF8String]);
    }
    return 0;
}
