<?php
// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit.
//
// Approach (GUI tier 3): PHP has no GUI toolkit in its distribution, but it ships the FFI
// extension (PHP 7.4+), which calls C libraries directly from PHP code. FFI is enabled for the
// CLI by default in the Debian/Ubuntu and Homebrew builds; the official Windows zip ships it as
// ext/php_ffi.dll, which the run command loads by absolute path. This calls the OS windowing API:
//   - Windows: Win32 user32 (the Win32 class below): a window class whose procedure is
//     DefWindowProcW itself (no PHP callback needed), the system STATIC and BUTTON controls,
//     ShowWindow + UpdateWindow / RedrawWindow(RDW_UPDATENOW), which return after WM_PAINT has been
//     handled, then GetWindowTextW reads the three texts back.
//   - macOS: AppKit through the Objective-C runtime (objc_getClass, sel_registerName and
//     objc_msgSend from libobjc). objc_msgSend must be called with the exact C prototype of each
//     method, so every distinct prototype gets its own small FFI::cdef() declaring objc_msgSend
//     with that signature. NSTextField(labelWithString:) is the label and NSButton the button;
//     [window display] draws the window synchronously (the spec's first paint), then title,
//     stringValue and title are read back from the three objects.
//   - Linux: Xlib (libX11.so.6). Xlib has no widgets, so the label and the button are child
//     windows whose text is their WM_NAME property (set with XStoreName, drawn with XDrawString on
//     Expose; the button gets a border). The program waits for the first Expose event of each
//     window, then reads the three names back from the X server with XFetchName.
// Each backend hands the texts to $report (which prints and flushes) before it closes, so with
// BENCH_HOLD_MS (screenshots only) the window can stay up in between, its event loop running.
declare(strict_types=1);

const TITLE = 'Bench', LABEL = 'Hello, World!', BUTTON = 'Quit';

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
            self::$runtime = FFI::cdef('void *objc_getClass(const char *name); void *sel_registerName(const char *name);', self::LIBOBJC);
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

function run_win32(callable $report): void
{
    Win32::load();
    $window = Win32::window('BenchWindow', TITLE, 480, 320, 15);       // COLOR_BTNFACE
    $label = Win32::child($window, 'STATIC', LABEL, 0x1, 40, 100, 400, 24, 1);              // SS_CENTER
    $button = Win32::child($window, 'BUTTON', BUTTON, Win32::WS_TABSTOP, 190, 160, 100, 30, 2);   // BS_PUSHBUTTON
    Win32::show($window);
    $report([Win32::text($window), Win32::text($label), Win32::text($button)]);
    // Screenshots only: with BENCH_HOLD_MS set, the message loop keeps the window live that long.
    if (hold_ms() > 0) {
        Win32::hold($window, hold_ms());
    }
    Win32::close($window);
}

function run_appkit(callable $report): void
{
    $pool = ObjC::make('NSAutoreleasePool');
    $app = ObjC::send('void *', '', ObjC::cls('NSApplication'), 'sharedApplication');
    ObjC::send('bool', 'long', $app, 'setActivationPolicy:', 0);       // NSApplicationActivationPolicyRegular

    $style = 1 | 2 | 4;                                                // titled, closable, miniaturizable
    $window = ObjC::send('void *', 'CGRect, unsigned long, unsigned long, bool',
        ObjC::send('void *', '', ObjC::cls('NSWindow'), 'alloc'),
        'initWithContentRect:styleMask:backing:defer:', [200.0, 200.0, 480.0, 320.0], $style, 2, false);
    ObjC::send('void', 'bool', $window, 'setReleasedWhenClosed:', false);
    ObjC::send('void', 'void *', $window, 'setTitle:', ObjC::str(TITLE));

    $label = ObjC::send('void *', 'void *', ObjC::cls('NSTextField'), 'labelWithString:', ObjC::str(LABEL));
    ObjC::send('void', 'CGRect', $label, 'setFrame:', [40.0, 220.0, 400.0, 24.0]);
    $button = ObjC::send('void *', 'void *, void *, void *', ObjC::cls('NSButton'), 'buttonWithTitle:target:action:',
        ObjC::str(BUTTON), null, null);
    ObjC::send('void', 'CGRect', $button, 'setFrame:', [190.0, 120.0, 100.0, 32.0]);
    $content = ObjC::send('void *', '', $window, 'contentView');
    ObjC::send('void', 'void *', $content, 'addSubview:', $label);
    ObjC::send('void', 'void *', $content, 'addSubview:', $button);

    ObjC::send('void', 'void *', $window, 'makeKeyAndOrderFront:', null);
    ObjC::send('void', 'bool', $app, 'activateIgnoringOtherApps:', true);
    ObjC::send('void', '', $window, 'display');                        // draws synchronously
    ObjC::send('void', '', $window, 'displayIfNeeded');

    $report([
        ObjC::text(ObjC::send('void *', '', $window, 'title')),
        ObjC::text(ObjC::send('void *', '', $label, 'stringValue')),
        ObjC::text(ObjC::send('void *', '', $button, 'title')),
    ]);
    // Screenshots only: with BENCH_HOLD_MS set, the run loop keeps the window live that long.
    if (hold_ms() > 0) {
        $until = ObjC::send('void *', 'double', ObjC::cls('NSDate'), 'dateWithTimeIntervalSinceNow:', hold_ms() / 1000.0);
        ObjC::send('void', 'void *', ObjC::send('void *', '', ObjC::cls('NSRunLoop'), 'currentRunLoop'), 'runUntilDate:', $until);
    }
    ObjC::send('void', '', $window, 'close');
    ObjC::send('void', '', $window, 'release');
    ObjC::send('void', '', $pool, 'drain');
}

function run_xlib(callable $report): void
{
    $x = FFI::cdef(<<<'C'
        typedef unsigned long Window;
        typedef struct _XDisplay Display;
        typedef struct _XGC *GC;
        typedef struct { int type; unsigned long serial; int send_event; Display *display; Window window; } XAnyEvent;
        typedef union { int type; XAnyEvent xany; long pad[24]; } XEvent;
        Display *XOpenDisplay(const char *name);
        int XDefaultScreen(Display *d);
        Window XRootWindow(Display *d, int screen);
        unsigned long XBlackPixel(Display *d, int screen);
        unsigned long XWhitePixel(Display *d, int screen);
        GC XDefaultGC(Display *d, int screen);
        Window XCreateSimpleWindow(Display *d, Window parent, int x, int y, unsigned int w, unsigned int h,
                                   unsigned int border, unsigned long border_pixel, unsigned long background);
        int XStoreName(Display *d, Window w, const char *name);
        int XFetchName(Display *d, Window w, char **name_return);
        int XSelectInput(Display *d, Window w, long mask);
        int XMapWindow(Display *d, Window w);
        int XMapSubwindows(Display *d, Window w);
        int XNextEvent(Display *d, XEvent *e);
        int XPending(Display *d);
        int XConnectionNumber(Display *d);
        int XDrawString(Display *d, Window w, GC gc, int x, int y, const char *s, int len);
        int XFree(void *data);
        int XDestroyWindow(Display *d, Window w);
        int XCloseDisplay(Display *d);
        C, 'libX11.so.6');
    $exposureMask = 1 << 15;
    $expose = 12;

    $dpy = $x->XOpenDisplay(null);
    if ($dpy === null) {
        fwrite(STDERR, "cannot open X display\n");
        exit(1);
    }
    $scr = $x->XDefaultScreen($dpy);
    [$black, $white] = [$x->XBlackPixel($dpy, $scr), $x->XWhitePixel($dpy, $scr)];
    $gc = $x->XDefaultGC($dpy, $scr);

    $window = $x->XCreateSimpleWindow($dpy, $x->XRootWindow($dpy, $scr), 0, 0, 480, 320, 0, $black, $white);
    $label = $x->XCreateSimpleWindow($dpy, $window, 40, 60, 400, 30, 0, $black, $white);
    $button = $x->XCreateSimpleWindow($dpy, $window, 190, 160, 100, 32, 1, $black, $white);
    // Text drawn into each window on Expose: [x offset, baseline]
    $draw = [$label => [0, 20], $button => [36, 21]];
    foreach ([$window => TITLE, $label => LABEL, $button => BUTTON] as $w => $text) {
        $x->XStoreName($dpy, $w, $text);
        $x->XSelectInput($dpy, $w, $exposureMask);
    }
    $x->XMapWindow($dpy, $window);
    $x->XMapSubwindows($dpy, $window);

    $event = $x->new('XEvent');
    // Handles one event; an Expose draws the window's text. Returns the exposed window (0 otherwise).
    $handle = function () use ($x, $dpy, $event, $expose, $draw, $label, $gc): int {
        $x->XNextEvent($dpy, FFI::addr($event));
        if ($event->type !== $expose) {
            return 0;
        }
        $w = $event->xany->window;
        if (isset($draw[$w])) {
            $text = $w === $label ? LABEL : BUTTON;
            $x->XDrawString($dpy, $w, $gc, $draw[$w][0], $draw[$w][1], $text, strlen($text));
        }
        return $w;
    };
    $pending = [$window => true, $label => true, $button => true];
    while ($pending) {
        unset($pending[$handle()]);
    }

    $result = [];
    foreach ([$window, $label, $button] as $w) {
        $name = $x->new('char *');
        $x->XFetchName($dpy, $w, FFI::addr($name));
        $result[] = FFI::string($name);
        $x->XFree($name);
    }
    $report($result);
    // Screenshots only: with BENCH_HOLD_MS set, keep handling events that long. Xlib has no timers,
    // so poll() on the X connection (with a timeout) is the event loop.
    if (hold_ms() > 0) {
        $libc = FFI::cdef('struct pollfd { int fd; short events; short revents; };
            int poll(struct pollfd *fds, unsigned long n, int timeout);', 'libc.so.6');
        $pfd = $libc->new('struct pollfd');
        [$pfd->fd, $pfd->events] = [$x->XConnectionNumber($dpy), 1];  // POLLIN
        $end = hrtime(true) + hold_ms() * 1_000_000;
        while (($left = intdiv($end - hrtime(true), 1_000_000)) > 0) {
            while ($x->XPending($dpy) > 0) {
                $handle();
            }
            $libc->poll(FFI::addr($pfd), 1, min($left, 50));
        }
    }
    $x->XDestroyWindow($dpy, $window);
    $x->XCloseDisplay($dpy);
}

function main(): void
{
    $report = function (array $texts): void {
        [$title, $label, $button] = $texts;
        echo "window=$title\nlabel=$label\nbutton=$button\n";
        flush();                                                       // complete before a screenshot hold
    };
    match (PHP_OS_FAMILY) {
        'Darwin' => run_appkit($report),
        'Linux' => run_xlib($report),
        'Windows' => run_win32($report),
        default => throw new RuntimeException('no native GUI binding for ' . PHP_OS_FAMILY),
    };
}

main();
