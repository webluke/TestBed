<?php
// Task: ui-list - fill the platform's standard list control with every line of a file, select and
// show the middle item, wait for the paint, read the control back and exit.
//
// Approach (GUI tier 3): PHP has no GUI toolkit in its distribution, so this calls the OS API with
// the bundled FFI extension, as ui-window.php does (on Windows the run command loads
// ext/php_ffi.dll by absolute path).
//
// Windows: a Win32 LISTBOX, loaded the standard bulk way: LB_INITSTORAGE to reserve memory,
// WM_SETREDRAW off, one LB_ADDSTRING per line, redraw on. All lines are converted to UTF-16 once,
// into one buffer with a NUL after each line, and LB_ADDSTRING gets a pointer into it (the list box
// copies the text). LB_SETCURSEL selects item N/2 and scrolls it into view; ShowWindow +
// UpdateWindow wait for the paint; LB_GETCOUNT, LB_GETTEXT and LB_GETCURSEL read the control back.
//
// macOS: AppKit through the Objective-C runtime: one FFI::cdef() per objc_msgSend
// prototype. NSTableView is AppKit's standard list control and a data source is its standard way
// to show a long list: a small Objective-C class (BenchListSource) is created at run time with
// objc_allocateClassPair, and its two data-source methods (numberOfRowsInTableView: and
// tableView:objectValueForTableColumn:row:) are PHP closures that FFI turns into C function
// pointers. The table asks only for the rows it draws. [window display] draws synchronously
// (the spec's first paint); the item texts are then read back from the control's cells with
// preparedCellAtColumn:row: (the table fills the cell from its data source) and the selection
// with selectedRow.
//
// Linux: Xlib, the only windowing API reachable there without a toolkit, has no list control, and
// the spec rules out a hand-made one.
// BENCH_HOLD_MS (screenshots only) keeps the window up after printing (see the end of main).
declare(strict_types=1);

/** BENCH_HOLD_MS, for screenshots only: how long to keep the window open after printing (0 = not at all). */
function hold_ms(): int
{
    return (int) (getenv('BENCH_HOLD_MS') ?: 0);
}

/** Objective-C runtime access for macOS: classes, selectors and typed objc_msgSend calls. */
final class ObjC
{
    private const LIBOBJC = '/usr/lib/libobjc.A.dylib';
    private static ?FFI $runtime = null;
    private static ?FFI $appkit = null;
    /** @var array<string, FFI> one FFI scope per objc_msgSend prototype */
    private static array $senders = [];

    public static function runtime(): FFI
    {
        if (self::$runtime === null) {
            self::$runtime = FFI::cdef('void *objc_getClass(const char *name); void *sel_registerName(const char *name);
                void *objc_allocateClassPair(void *superclass, const char *name, size_t extra);
                void objc_registerClassPair(void *cls);', self::LIBOBJC);
            // Loading AppKit registers its classes with the runtime (the path resolves in the dyld shared cache).
            self::$appkit = FFI::cdef('', '/System/Library/Frameworks/AppKit.framework/AppKit');
        }
        return self::$runtime;
    }

    public static function cls(string $name): FFI\CData
    {
        return self::runtime()->objc_getClass($name);
    }

    /**
     * Sends $selector to $receiver. $ret is the C return type and $params the C types of the
     * arguments after self and _cmd, e.g. send('void', 'CGRect', $view, 'setFrame:', [0.0, 0.0, 480.0, 320.0]).
     */
    public static function send(string $ret, string $params, mixed $receiver, string $selector, mixed ...$args): mixed
    {
        $key = "$ret($params)";
        $ffi = self::$senders[$key] ??= FFI::cdef(
            'typedef struct { double x, y, width, height; } CGRect;' .
            "$ret objc_msgSend(void *self, void *op" . ($params === '' ? '' : ", $params") . ');',
            self::LIBOBJC
        );
        foreach ($args as $i => $arg) {
            if (is_array($arg)) {              // [x, y, width, height] -> this scope's CGRect
                $rect = $ffi->new('CGRect');   // (FFI struct types are not shared between scopes)
                [$rect->x, $rect->y, $rect->width, $rect->height] = $arg;
                $args[$i] = $rect;
            }
        }
        return $ffi->objc_msgSend($receiver, self::runtime()->sel_registerName($selector), ...$args);
    }

    public static function str(string $s): FFI\CData
    {
        return self::send('void *', 'const char *', self::cls('NSString'), 'stringWithUTF8String:', $s);
    }

    public static function text(FFI\CData $nsString): string
    {
        return self::send('const char *', '', $nsString, 'UTF8String');    // FFI copies a returned const char * into a PHP string
    }

    /**
     * Adds a method implemented by a PHP closure to a class being built. $imp is the C type of the
     * implementation (FFI turns the closure into a native function pointer), $types its
     * Objective-C type encoding.
     */
    public static function addMethod(FFI\CData $cls, string $selector, string $imp, callable $fn, string $types): void
    {
        $ffi = self::$senders["imp:$imp"] ??= FFI::cdef("typedef $imp; bool class_addMethod(void *cls, void *name, Imp imp, const char *types);", self::LIBOBJC);
        $ffi->class_addMethod($cls, self::runtime()->sel_registerName($selector), $fn, $types);
    }

    public static function make(string $class, string $init = 'init'): FFI\CData
    {
        return self::send('void *', '', self::send('void *', '', self::cls($class), 'alloc'), $init);
    }
}

/**
 * Win32 access for Windows (user32, gdi32, kernel32 through FFI; one FFI scope per DLL). Windows
 * use the window class procedure DefWindowProcW itself, so no PHP callback is ever needed. Strings
 * cross as NUL-terminated UTF-16, converted from and to PHP's UTF-8 with MultiByteToWideChar /
 * WideCharToMultiByte.
 */
final class Win32
{
    public const WS_OVERLAPPEDWINDOW = 0x00CF0000, WS_CHILD = 0x40000000, WS_VISIBLE = 0x10000000;
    public const WS_BORDER = 0x00800000, WS_VSCROLL = 0x00200000, WS_TABSTOP = 0x00010000;
    private const CP_UTF8 = 65001, WM_SETFONT = 0x0030, WM_TIMER = 0x0113, PM_REMOVE = 1;

    public static FFI $user32;
    /** SendMessageW once more, with LPARAM declared as a pointer (strings and handles). */
    public static FFI $user32Ptr;
    public static FFI $kernel32;
    public static FFI $gdi32;
    private static FFI\CData $instance;
    private static FFI\CData $className;               // must outlive the registered class

    public static function load(): void
    {
        self::$kernel32 = FFI::cdef(<<<'C'
            void *GetModuleHandleW(const uint16_t *name);
            void *GetProcAddress(void *module, const char *name);
            int MultiByteToWideChar(unsigned int codePage, unsigned int flags, const char *s, int n, uint16_t *w, int wn);
            int WideCharToMultiByte(unsigned int codePage, unsigned int flags, const uint16_t *w, int wn, char *s, int n,
                                    void *defaultChar, void *usedDefault);
            C, 'kernel32.dll');
        self::$user32 = FFI::cdef(<<<'C'
            typedef struct { unsigned int cbSize, style; void *lpfnWndProc; int cbClsExtra, cbWndExtra;
                             void *hInstance, *hIcon, *hCursor, *hbrBackground;
                             const uint16_t *lpszMenuName, *lpszClassName; void *hIconSm; } WNDCLASSEXW;
            typedef struct { void *hwnd; unsigned int message; uintptr_t wParam; intptr_t lParam;
                             unsigned int time; int x, y; unsigned int lPrivate; } MSG;
            typedef struct { int left, top, right, bottom; } RECT;
            unsigned short RegisterClassExW(const WNDCLASSEXW *wc);
            int UnregisterClassW(const uint16_t *name, void *instance);
            int AdjustWindowRectEx(RECT *rect, unsigned int style, int menu, unsigned int exStyle);
            void *CreateWindowExW(unsigned int exStyle, const uint16_t *cls, const uint16_t *title, unsigned int style,
                                  int x, int y, int w, int h, void *parent, uintptr_t menuOrId, void *instance, void *param);
            int DestroyWindow(void *hwnd);
            int ShowWindow(void *hwnd, int cmd);
            int UpdateWindow(void *hwnd);
            int RedrawWindow(void *hwnd, void *rect, void *region, unsigned int flags);
            intptr_t SendMessageW(void *hwnd, unsigned int msg, uintptr_t wParam, intptr_t lParam);
            int SetWindowTextW(void *hwnd, const uint16_t *text);
            int GetWindowTextLengthW(void *hwnd);
            int GetWindowTextW(void *hwnd, uint16_t *buf, int max);
            int PeekMessageW(MSG *msg, void *hwnd, unsigned int min, unsigned int max, unsigned int remove);
            int GetMessageW(MSG *msg, void *hwnd, unsigned int min, unsigned int max);
            int TranslateMessage(const MSG *msg);
            intptr_t DispatchMessageW(const MSG *msg);
            uintptr_t SetTimer(void *hwnd, uintptr_t id, unsigned int ms, void *proc);
            int KillTimer(void *hwnd, uintptr_t id);
            void *LoadCursorW(void *instance, uintptr_t name);
            C, 'user32.dll');
        self::$user32Ptr = FFI::cdef('intptr_t SendMessageW(void *hwnd, unsigned int msg, uintptr_t wParam, void *lParam);', 'user32.dll');
        self::$gdi32 = FFI::cdef('void *GetStockObject(int object);', 'gdi32.dll');
        self::$instance = self::$kernel32->GetModuleHandleW(null);
    }

    /** The integer value of a pointer (FFI::cast to an integer type would read the memory it points to). */
    public static function addr(?FFI\CData $p): int
    {
        return $p === null ? 0 : self::$kernel32->cast('uintptr_t *', FFI::addr($p))[0];
    }

    /** A NUL-terminated UTF-16 copy of a UTF-8 string. */
    public static function wide(string $s): FFI\CData
    {
        $n = strlen($s) === 0 ? 0 : self::$kernel32->MultiByteToWideChar(self::CP_UTF8, 0, $s, strlen($s), null, 0);
        $w = self::$kernel32->new('uint16_t[' . ($n + 1) . ']');     // zero-filled: the terminator is there
        if ($n > 0) {
            self::$kernel32->MultiByteToWideChar(self::CP_UTF8, 0, $s, strlen($s), $w, $n);
        }
        return $w;
    }

    /** The first $len UTF-16 units of $w as UTF-8. */
    public static function utf8(FFI\CData $w, int $len): string
    {
        if ($len === 0) {
            return '';
        }
        $n = self::$kernel32->WideCharToMultiByte(self::CP_UTF8, 0, $w, $len, null, 0, null, null);
        $s = self::$kernel32->new("char[$n]");
        self::$kernel32->WideCharToMultiByte(self::CP_UTF8, 0, $w, $len, $s, $n, null, null);
        return FFI::string($s, $n);
    }

    public static function send(FFI\CData $hwnd, int $msg, int $wParam = 0, int $lParam = 0): int
    {
        return self::$user32->SendMessageW($hwnd, $msg, $wParam, $lParam);
    }

    /** A window's or control's text, read back from it (WM_GETTEXT under the hood). */
    public static function text(FFI\CData $hwnd): string
    {
        $len = self::$user32->GetWindowTextLengthW($hwnd);
        $buf = self::$kernel32->new('uint16_t[' . ($len + 1) . ']');
        return self::utf8($buf, self::$user32->GetWindowTextW($hwnd, $buf, $len + 1));
    }

    public static function setText(FFI\CData $hwnd, string $text): void
    {
        self::$user32->SetWindowTextW($hwnd, self::wide($text));
    }

    /** Handles every queued message (activation, focus, the paints of the controls). */
    public static function pump(): void
    {
        $msg = self::$user32->new('MSG');
        while (self::$user32->PeekMessageW(FFI::addr($msg), null, 0, 0, self::PM_REMOVE) !== 0) {
            self::$user32->TranslateMessage(FFI::addr($msg));
            self::$user32->DispatchMessageW(FFI::addr($msg));
        }
    }

    /** Registers a window class whose procedure is DefWindowProcW and creates a top-level window
     *  with a client area of $w x $h. $background is a system colour index (COLOR_*). */
    public static function window(string $class, string $title, int $w, int $h, int $background): FFI\CData
    {
        $u = self::$user32;
        self::$className = self::wide($class);
        $wc = $u->new('WNDCLASSEXW');
        $wc->cbSize = FFI::sizeof($wc);
        $wc->lpfnWndProc = self::$kernel32->GetProcAddress(self::$kernel32->GetModuleHandleW(self::wide('user32.dll')), 'DefWindowProcW');
        $wc->hInstance = self::$instance;
        $wc->hCursor = $u->LoadCursorW(null, 32512);                  // IDC_ARROW
        $wc->hbrBackground = self::$kernel32->cast('void *', $background + 1);
        $wc->lpszClassName = FFI::addr(self::$className[0]);
        if ($u->RegisterClassExW(FFI::addr($wc)) === 0) {
            throw new RuntimeException('RegisterClassExW failed');
        }
        $rect = $u->new('RECT');
        [$rect->right, $rect->bottom] = [$w, $h];
        $u->AdjustWindowRectEx(FFI::addr($rect), self::WS_OVERLAPPEDWINDOW, 0, 0);
        $hwnd = $u->CreateWindowExW(0, self::$className, self::wide($title), self::WS_OVERLAPPEDWINDOW, -0x80000000, -0x80000000,
            $rect->right - $rect->left, $rect->bottom - $rect->top, null, 0, self::$instance, null);
        if ($hwnd === null) {
            throw new RuntimeException('CreateWindowExW failed');
        }
        return $hwnd;
    }

    /** A system control (STATIC, BUTTON, EDIT, LISTBOX, ...) in $parent, with the default GUI font. */
    public static function child(FFI\CData $parent, string $class, string $text, int $style, int $x, int $y, int $w, int $h, int $id): FFI\CData
    {
        $c = self::$user32->CreateWindowExW(0, self::wide($class), self::wide($text), self::WS_CHILD | self::WS_VISIBLE | $style,
            $x, $y, $w, $h, $parent, $id, self::$instance, null);
        if ($c === null) {
            throw new RuntimeException("CreateWindowExW $class failed");
        }
        self::send($c, self::WM_SETFONT, self::addr(self::$gdi32->GetStockObject(17)));   // DEFAULT_GUI_FONT
        return $c;
    }

    /** Shows the window; UpdateWindow / RedrawWindow(RDW_UPDATENOW) return after WM_PAINT has been handled. */
    public static function show(FFI\CData $hwnd): void
    {
        self::$user32->ShowWindow($hwnd, 5);                           // SW_SHOW
        self::$user32->UpdateWindow($hwnd);
        self::$user32->RedrawWindow($hwnd, null, null, 0x1 | 0x80 | 0x100);   // INVALIDATE | ALLCHILDREN | UPDATENOW
        self::pump();
    }

    /** Screenshots only (BENCH_HOLD_MS): a GetMessage loop until our window's own WM_TIMER (other
     *  WM_TIMERs on the thread are dispatched, not taken as the end). */
    public static function hold(FFI\CData $hwnd, int $ms): void
    {
        $u = self::$user32;
        $u->SetTimer($hwnd, 1, $ms, null);
        $msg = $u->new('MSG');
        while ($u->GetMessageW(FFI::addr($msg), null, 0, 0) > 0) {
            if ($msg->message === self::WM_TIMER && $msg->wParam === 1 && self::addr($msg->hwnd) === self::addr($hwnd)) {
                break;
            }
            $u->TranslateMessage(FFI::addr($msg));
            $u->DispatchMessageW(FFI::addr($msg));
        }
        $u->KillTimer($hwnd, 1);
    }

    public static function close(FFI\CData $hwnd): void
    {
        self::$user32->DestroyWindow($hwnd);                           // also destroys the child controls
        self::pump();
        self::$user32->UnregisterClassW(self::$className, self::$instance);
    }
}

/** Prints the four result lines and flushes them (complete before a screenshot hold). */
function report(int $count, string $first, string $last, string $selected): void
{
    echo "items=$count\nfirst=$first\nlast=$last\nselected=$selected\n";
    flush();
}

function run_win32(array $items): void
{
    Win32::load();
    [$lbAddString, $lbSetCurSel, $lbGetCurSel, $lbGetText, $lbGetTextLen, $lbGetCount, $lbInitStorage, $wmSetRedraw] =
        [0x0180, 0x0186, 0x0188, 0x0189, 0x018A, 0x018B, 0x01A8, 0x000B];
    // All lines in one UTF-16 buffer, each followed by a NUL; $starts[$i] = offset of line $i in
    // UTF-16 units (= bytes for ASCII; otherwise code points plus one per 4-byte UTF-8 sequence).
    $text = implode("\0", $items) . "\0";
    $wide = Win32::wide($text);
    $ascii = !preg_match('/[\x80-\xFF]/', $text);
    $starts = [];
    $at = 0;
    foreach ($items as $item) {
        $starts[] = $at;
        $at += 1 + ($ascii ? strlen($item) : preg_match_all('/[^\x80-\xBF]/', $item) + preg_match_all('/[\xF0-\xF7]/', $item));
    }

    $window = Win32::window('BenchListWindow', 'Bench List', 480, 640, 5);   // COLOR_WINDOW
    $list = Win32::child($window, 'LISTBOX', '', Win32::WS_VSCROLL | Win32::WS_BORDER | 0x1 | 0x100,   // LBS_NOTIFY | LBS_NOINTEGRALHEIGHT
        0, 0, 480, 640, 1);
    // Bulk load: reserve storage, no redraws while adding.
    $n = count($items);
    Win32::send($list, $lbInitStorage, $n, $at * 2);
    Win32::send($list, $wmSetRedraw, 0);
    foreach ($starts as $start) {
        Win32::$user32Ptr->SendMessageW($list, $lbAddString, 0, FFI::addr($wide[$start]));
    }
    Win32::send($list, $wmSetRedraw, 1);
    Win32::send($list, $lbSetCurSel, intdiv($n, 2));                  // selects and scrolls into view
    Win32::show($window);

    $itemText = function (int $index) use ($list, $lbGetText, $lbGetTextLen): string {
        $buf = Win32::$kernel32->new('uint16_t[' . (Win32::send($list, $lbGetTextLen, $index) + 1) . ']');
        return Win32::utf8($buf, Win32::$user32Ptr->SendMessageW($list, $lbGetText, $index, $buf));
    };
    $count = Win32::send($list, $lbGetCount);
    report($count, $itemText(0), $itemText($count - 1), $itemText(Win32::send($list, $lbGetCurSel)));
    // Screenshots only: with BENCH_HOLD_MS set, the message loop keeps the window live that long.
    if (hold_ms() > 0) {
        Win32::hold($window, hold_ms());
    }
    Win32::close($window);
}

function main(string $path): void
{
    $items = explode("\n", rtrim(file_get_contents($path), "\r\n"));
    $items = array_map(fn(string $line) => rtrim($line, "\r"), $items);
    if (PHP_OS_FAMILY === 'Windows') {
        run_win32($items);
        return;
    }
    if (PHP_OS_FAMILY !== 'Darwin') {
        throw new RuntimeException('ui-list needs a list control: Win32 or AppKit (see the header comment)');
    }
    $n = count($items);

    $pool = ObjC::make('NSAutoreleasePool');
    $app = ObjC::send('void *', '', ObjC::cls('NSApplication'), 'sharedApplication');
    ObjC::send('bool', 'long', $app, 'setActivationPolicy:', 0);       // NSApplicationActivationPolicyRegular

    // The data source class: NSObject subclass with the two NSTableViewDataSource methods.
    $cls = ObjC::runtime()->objc_allocateClassPair(ObjC::cls('NSObject'), 'BenchListSource', 0);
    ObjC::addMethod($cls, 'numberOfRowsInTableView:', 'long (*Imp)(void *, void *, void *)',
        fn($self, $cmd, $table): int => $n, 'q@:@');
    ObjC::addMethod($cls, 'tableView:objectValueForTableColumn:row:', 'void *(*Imp)(void *, void *, void *, void *, long)',
        fn($self, $cmd, $table, $column, int $row) => ObjC::str($items[$row]), '@@:@@q');
    ObjC::runtime()->objc_registerClassPair($cls);
    $source = ObjC::make('BenchListSource');

    $style = 1 | 2 | 4 | 8;                                            // titled, closable, miniaturizable, resizable
    $window = ObjC::send('void *', 'CGRect, unsigned long, unsigned long, bool',
        ObjC::send('void *', '', ObjC::cls('NSWindow'), 'alloc'),
        'initWithContentRect:styleMask:backing:defer:', [200.0, 100.0, 480.0, 640.0], $style, 2, false);
    ObjC::send('void', 'bool', $window, 'setReleasedWhenClosed:', false);
    ObjC::send('void', 'void *', $window, 'setTitle:', ObjC::str('Bench List'));

    $scroll = ObjC::send('void *', 'CGRect', ObjC::send('void *', '', ObjC::cls('NSScrollView'), 'alloc'),
        'initWithFrame:', [0.0, 0.0, 480.0, 640.0]);
    ObjC::send('void', 'bool', $scroll, 'setHasVerticalScroller:', true);
    $table = ObjC::send('void *', 'CGRect', ObjC::send('void *', '', ObjC::cls('NSTableView'), 'alloc'),
        'initWithFrame:', [0.0, 0.0, 480.0, 640.0]);
    $column = ObjC::send('void *', 'void *', ObjC::send('void *', '', ObjC::cls('NSTableColumn'), 'alloc'),
        'initWithIdentifier:', ObjC::str('item'));
    ObjC::send('void', 'double', $column, 'setWidth:', 460.0);
    ObjC::send('void', 'void *', $table, 'addTableColumn:', $column);
    ObjC::send('void', 'void *', $table, 'setHeaderView:', null);
    ObjC::send('void', 'void *', $table, 'setDataSource:', $source);
    ObjC::send('void', 'void *', $scroll, 'setDocumentView:', $table);
    ObjC::send('void', 'void *', $window, 'setContentView:', $scroll);
    ObjC::send('void', '', $table, 'reloadData');

    $mid = intdiv($n, 2);
    $index = ObjC::send('void *', 'unsigned long', ObjC::cls('NSIndexSet'), 'indexSetWithIndex:', $mid);
    ObjC::send('void', 'void *, bool', $table, 'selectRowIndexes:byExtendingSelection:', $index, false);
    ObjC::send('void', 'long', $table, 'scrollRowToVisible:', $mid);

    ObjC::send('void', 'void *', $window, 'makeKeyAndOrderFront:', null);
    ObjC::send('void', 'bool', $app, 'activateIgnoringOtherApps:', true);
    ObjC::send('void', '', $window, 'display');                        // draws synchronously
    ObjC::send('void', '', $window, 'displayIfNeeded');

    $cellText = fn(int $row): string => ObjC::text(ObjC::send('void *', '',
        ObjC::send('void *', 'long, long', $table, 'preparedCellAtColumn:row:', 0, $row), 'stringValue'));
    $count = ObjC::send('long', '', $table, 'numberOfRows');
    $selected = ObjC::send('long', '', $table, 'selectedRow');
    report($count, $cellText(0), $cellText($count - 1), $cellText($selected));

    // Screenshots only: with BENCH_HOLD_MS set, the run loop keeps the window live that long.
    if (hold_ms() > 0) {
        $until = ObjC::send('void *', 'double', ObjC::cls('NSDate'), 'dateWithTimeIntervalSinceNow:', hold_ms() / 1000.0);
        ObjC::send('void', 'void *', ObjC::send('void *', '', ObjC::cls('NSRunLoop'), 'currentRunLoop'), 'runUntilDate:', $until);
    }
    ObjC::send('void', '', $window, 'close');
    ObjC::send('void', '', $window, 'release');
    ObjC::send('void', '', $pool, 'drain');
}

main($argv[1]);
