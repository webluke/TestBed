// Task: ui-list - put every line of a file into the toolkit's standard list control, select and
// scroll to the middle item, wait for the paint, read the control back and exit.
//
// Approach: AppKit's NSTableView (tier 2; Apple AppKit on macOS, GNUstep GUI on Linux) inside an
// NSScrollView, fed by a data source object, which is AppKit's standard way to show a long list:
// the table asks for rows on demand. The middle row is selected with
// -selectRowIndexes:byExtendingSelection: and scrolled to with -scrollRowToVisible:, then the
// window is drawn with -display. Everything is read back through the table: -numberOfRows,
// -selectedRow and the text the table shows for a row.
//   * macOS: a view-based table (the current AppKit model). The delegate hands out an NSTextField
//     per visible row, reusing fields through -makeViewWithIdentifier:owner:; a row's text is read
//     from -viewAtColumn:row:makeIfNecessary: (made on demand for rows scrolled out of view).
//   * GNUstep GUI 0.30 only has cell-based tables: the data source returns each row's string from
//     -tableView:objectValueForTableColumn:row:. Its -preparedCellAtColumn:row: does not load the
//     row's value into the cell (it holds whatever row was drawn last), so a row's text is fetched
//     the way the table fetches it: from the table's -dataSource for the table's own column.
//
// Objective-C notes: the file is read with NSString and split with
// -componentsSeparatedByString:. The file builds with ARC (macOS) and manual reference counting
// (GNUstep): alloc/init objects are released through BENCH_RELEASE / BENCH_AUTORELEASE, which do
// nothing under ARC.

#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#define BENCH_AUTORELEASE(obj) (obj)
#define BENCH_RETAIN(obj) (obj)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#define BENCH_AUTORELEASE(obj) [(obj) autorelease]
#define BENCH_RETAIN(obj) [(obj) retain]
#endif

/// Serves the lines to the table on demand: AppKit's standard model for long lists.
@interface LinesSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
    NSArray *lines;
}
- (id)initWithLines:(NSArray *)allLines;
@end

@implementation LinesSource

- (id)initWithLines:(NSArray *)allLines
{
    if ((self = [super init]) != nil) lines = BENCH_RETAIN(allLines);
    return self;
}

#if !__has_feature(objc_arc)
- (void)dealloc
{
    [lines release];
    [super dealloc];
}
#endif

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return (NSInteger)[lines count];
}

#ifdef GNUSTEP
- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    (void)tableView;
    (void)column;
    return [lines objectAtIndex:(NSUInteger)row];
}
#else
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    (void)column;
    NSTextField *field = [tableView makeViewWithIdentifier:@"line" owner:self];
    if (field == nil) {
        field = BENCH_AUTORELEASE([[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 440, 17)]);
        [field setEditable:NO];
        [field setBezeled:NO];
        [field setDrawsBackground:NO];
        [field setIdentifier:@"line"];          // lets the table reuse the field for other rows
    }
    [field setStringValue:[lines objectAtIndex:(NSUInteger)row]];
    return field;
}
#endif

@end

/// The text the table shows in `row`.
static NSString *rowText(NSTableView *table, NSInteger row)
{
#ifdef GNUSTEP
    NSTableColumn *column = [[table tableColumns] objectAtIndex:0];
    return [[table dataSource] tableView:table objectValueForTableColumn:column row:row];
#else
    return [(NSTextField *)[table viewAtColumn:0 row:row makeIfNecessary:YES] stringValue];
#endif
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: ui-list list-path\n");
            return 1;
        }
        NSString *text = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]
                                                   encoding:NSUTF8StringEncoding
                                                      error:NULL];
        if (text == nil) {
            fprintf(stderr, "cannot read %s\n", argv[1]);
            return 1;
        }
        NSMutableArray *lines = [NSMutableArray arrayWithArray:[text componentsSeparatedByString:@"\n"]];
        if ([lines count] > 0 && [[lines lastObject] length] == 0) [lines removeLastObject];
        for (NSUInteger i = 0; i < [lines count]; i++) {
            NSString *line = [lines objectAtIndex:i];
            if ([line hasSuffix:@"\r"]) [lines replaceObjectAtIndex:i withObject:[line substringToIndex:[line length] - 1]];
        }

        [NSApplication sharedApplication];
#ifndef GNUSTEP
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];   // a regular app, even from a shell
#endif

        NSWindow *window = [[NSWindow alloc]
            initWithContentRect:NSMakeRect(200, 100, 480, 640)
                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                        backing:NSBackingStoreBuffered
                          defer:NO];
        [window setReleasedWhenClosed:NO];
        [window setTitle:@"Bench List"];

        NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 480, 640)];
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"line"];
        [column setWidth:440];
        [table addTableColumn:column];
        [table setHeaderView:nil];
        LinesSource *source = [[LinesSource alloc] initWithLines:lines];
        [table setDataSource:source];
        [table setDelegate:source];

        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[window contentView] bounds]];
        [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [scroll setHasVerticalScroller:YES];
        [scroll setDocumentView:table];
        [[window contentView] addSubview:scroll];

        [table reloadData];
        NSInteger middle = (NSInteger)[lines count] / 2;
        [table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)middle] byExtendingSelection:NO];
        [table scrollRowToVisible:middle];

        [window makeKeyAndOrderFront:nil];
        [window display];
        [window displayIfNeeded];

        NSInteger count = [table numberOfRows];
        NSInteger rows[3] = { 0, count - 1, [table selectedRow] };
        const char *names[3] = { "first", "last", "selected" };
        printf("items=%ld\n", (long)count);
        for (int i = 0; i < 3; i++) printf("%s=%s\n", names[i], [rowText(table, rows[i]) UTF8String]);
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
        [table setDataSource:nil];
        [table setDelegate:nil];
        BENCH_RELEASE(scroll);
        BENCH_RELEASE(source);
        BENCH_RELEASE(column);
        BENCH_RELEASE(table);
        BENCH_RELEASE(window);
    }
    return 0;
}
