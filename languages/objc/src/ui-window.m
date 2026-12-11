// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the three texts back from the widgets and exit.
//
// Approach: AppKit (tier 2: the platform toolkit as the Objective-C SDK exposes it). On macOS that
// is Apple's AppKit; on Linux it is GNUstep GUI, the open-source AppKit implementation that ships
// with GNUstep (gnustep-devel), drawing through its X11 back end. One NSWindow holds an
// NSTextField set up as a label and an NSButton. -display draws the whole view hierarchy
// synchronously (and -displayIfNeeded finishes anything still marked dirty), which is the
// "painted once" signal. The texts are read back from -title / -stringValue.
//
// Objective-C notes: the label is configured by hand (not editable, no bezel, no background)
// instead of +labelWithString:, which is macOS 10.12+ only and missing in GNUstep. Two newer Apple
// APIs that GNUstep GUI 0.30 lacks (-setActivationPolicy:, NSBezelStyleRounded) are behind
// #ifdef GNUSTEP. The file builds
// with ARC (macOS) and manual reference counting (GNUstep): alloc/init objects are released
// through BENCH_RELEASE, which does nothing under ARC.

#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#endif

int main(void)
{
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
#ifndef GNUSTEP
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];   // a regular app, even from a shell
#endif

        NSWindow *window = [[NSWindow alloc]
            initWithContentRect:NSMakeRect(200, 200, 480, 320)
                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                        backing:NSBackingStoreBuffered
                          defer:NO];
        [window setReleasedWhenClosed:NO];
        [window setTitle:@"Bench"];

        NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(40, 240, 300, 24)];
        [label setStringValue:@"Hello, World!"];
        [label setEditable:NO];
        [label setSelectable:NO];
        [label setBezeled:NO];
        [label setDrawsBackground:NO];

        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(40, 180, 100, 32)];
        [button setTitle:@"Quit"];
#ifdef GNUSTEP
        [button setBezelStyle:NSRoundedBezelStyle];             // GNUstep GUI 0.30 has only the old name
#else
        [button setBezelStyle:NSBezelStyleRounded];
#endif
        [button setTarget:app];
        [button setAction:@selector(terminate:)];

        [[window contentView] addSubview:label];
        [[window contentView] addSubview:button];
        [window makeKeyAndOrderFront:nil];
        [window display];                        // draws the whole view hierarchy now
        [window displayIfNeeded];

        printf("window=%s\n", [[window title] UTF8String]);
        printf("label=%s\n", [[label stringValue] UTF8String]);
        printf("button=%s\n", [[button title] UTF8String]);
        fflush(stdout);

        // BENCH_HOLD_MS exists only for screenshots: keep the window up with the event loop running
        // for that many milliseconds, then close as usual.
        const char *holdText = getenv("BENCH_HOLD_MS");
        char *holdEnd = NULL;
        long holdMs = holdText != NULL && *holdText ? strtol(holdText, &holdEnd, 10) : -1;
        if (holdMs >= 0 && *holdEnd == '\0') {
            NSDate *until = [NSDate dateWithTimeIntervalSinceNow:holdMs / 1000.0];
            NSEvent *event;
            while ((event = [NSApp nextEventMatchingMask:NSUIntegerMax untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES]) != nil) {
                [NSApp sendEvent:event];
            }
        }

        [window close];
        BENCH_RELEASE(label);
        BENCH_RELEASE(button);
        BENCH_RELEASE(window);
    }
    return 0;
}
