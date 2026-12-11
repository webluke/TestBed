<?php
// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
//
// GUI (tier 3, as in ui-list.php): PHP has no GUI toolkit in its distribution, so this calls the
// OS API with the bundled FFI extension (on Windows the run command loads ext/php_ffi.dll by
// absolute path). Both toolkits sit behind one CustomerWindow interface:
//   - Windows, Win32 controls: a LISTBOX (bulk-filled with LB_INITSTORAGE + LB_ADDSTRING while
//     WM_SETREDRAW is off; an item is renamed by delete + insert at its index), a STATIC id label,
//     four single-line EDIT controls (ES_AUTOHSCROLL, so long text is kept whole), an auto check
//     box, a multi-line EDIT for the notes ("\r\n" line breaks inside: "\n" is converted on the way
//     in and back on the way out) and a Save button. RedrawWindow(RDW_UPDATENOW) is the first paint.
//   - macOS, AppKit through the Objective-C runtime, one FFI::cdef() per objc_msgSend prototype.
//     The list is an NSTableView whose only column is bound
// to an NSArrayController's strings (Cocoa bindings, so no data-source callbacks are needed;
// renaming an item = remove + insert at its arranged index through the controller); the form is
// NSTextFields, an NSButton check box, an NSTextView in an NSScrollView for the multi-line notes
// and a Save button. [window display] draws synchronously (the first paint). The save step is
// what the Save button would run, called directly (as a UI test driver would).
// Linux: Xlib, the only windowing API reachable there without a toolkit, has no list or
// text-entry controls.
//
// HTTP: customer A uses PHP's HTTP client API, the http:// stream wrapper (fopen + stream_get_contents,
// a stream context for the PUT; ignore_errors so any status is read, the status line taken
// from stream_get_meta_data). Customer B is loaded and saved with hand-written HTTP/1.1
// requests over stream_socket_client() TCP connections. JSON: ext/json; the PUT body is an array
// built in contract order, encoded with raw UTF-8 and unescaped slashes.
// BENCH_HOLD_MS keeps the window up for screenshots (see the end of main).
declare(strict_types=1);

const FIELDS = ['name', 'email', 'phone', 'credit_limit', 'active', 'notes'];

/** BENCH_HOLD_MS, for screenshots only: how long to keep the window open after printing (0 = not at all). */
function hold_ms(): int
{
    return (int) (getenv('BENCH_HOLD_MS') ?: 0);
}

// ---- data, validation, HTTP ---------------------------------------------------------------------
/** The shared rules of biz-desktop and biz-web; returns the failing fields in order. */
function validate(array $v): array
{
    $errors = [];
    $len = preg_match_all('/[^\x80-\xBF]/', $v['name']);              // code points of valid UTF-8
    if ($len < 1 || $len > 100) {
        $errors[] = 'name';
    }
    $email = $v['email'];
    $at = strpos($email, '@');
    $domain = $at === false ? '' : substr($email, $at + 1);
    if (substr_count($email, '@') !== 1 || $at < 1 || strlen($domain) < 3 || !str_contains(substr($domain, 1, -1), '.')) {
        $errors[] = 'email';
    }
    if (!preg_match('/\A[0-9]{1,7}\z/', $v['credit_limit']) || (int) $v['credit_limit'] > 1000000) {
        $errors[] = 'credit_limit';
    }
    return $errors;
}

/** The PUT body: the seven fields in contract order, credit_limit as a JSON integer. */
function put_body(int $id, array $v): string
{
    return json_encode(['id' => $id, 'name' => $v['name'], 'email' => $v['email'], 'phone' => $v['phone'],
        'credit_limit' => (int) $v['credit_limit'], 'active' => $v['active'], 'notes' => $v['notes']],
        JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
}

/** One request through the http:// stream wrapper: [status, body]. */
function http_request(string $url, string $method = 'GET', ?string $body = null): array
{
    $options = ['method' => $method, 'ignore_errors' => true];
    if ($body !== null) {
        $options += ['header' => "Content-Type: application/json\r\n", 'content' => $body];   // the wrapper adds Content-Length
    }
    $stream = fopen($url, 'r', false, stream_context_create(['http' => $options]));
    if ($stream === false) {
        throw new RuntimeException("$method $url failed");
    }
    $data = stream_get_contents($stream);
    // The response headers, status line first ($http_response_header is deprecated from PHP 8.5 on).
    $headers = stream_get_meta_data($stream)['wrapper_data'];
    fclose($stream);
    return [(int) explode(' ', $headers[0])[1], $data];
}

/** One hand-written HTTP/1.1 exchange on a new TCP connection: [status, body]. */
function raw_request(int $port, string $method, string $path, ?string $body = null): array
{
    $sock = stream_socket_client("tcp://127.0.0.1:$port", $errno, $error);
    if ($sock === false) {
        throw new RuntimeException("connect: $error");
    }
    $head = "$method $path HTTP/1.1\r\nHost: 127.0.0.1:$port\r\n";
    if ($body !== null) {
        $head .= "Content-Type: application/json\r\nContent-Length: " . strlen($body) . "\r\n";
    }
    fwrite($sock, $head . "Connection: close\r\n\r\n" . ($body ?? ''));
    $data = stream_get_contents($sock);                                // until the server closes
    fclose($sock);
    $end = strpos($data, "\r\n\r\n");
    if ($end === false) {
        throw new RuntimeException("$method $path: no response header");
    }
    $lines = explode("\r\n", substr($data, 0, $end));
    $length = strlen($data) - $end - 4;
    foreach (array_slice($lines, 1) as $line) {
        [$name, $value] = explode(':', $line, 2) + [1 => ''];
        if (strtolower(trim($name)) === 'content-length') {
            $length = (int) trim($value);
        }
    }
    return [(int) explode(' ', $lines[0])[1], substr($data, $end + 4, $length)];
}

function esc(string $s): string
{
    return strtr($s, ['\\' => '\\\\', "\n" => '\n', "\t" => '\t']);
}

// ---- the window, per toolkit --------------------------------------------------------------------
/** The customers window: a list and the edit form, with read/write access to the widgets. */
interface CustomerWindow
{
    public function select(int $index): void;
    public function count(): int;
    public function itemText(int $index): string;
    public function setItemText(int $index, string $text): void;
    public function setId(string $id): void;
    public function id(): string;
    /** Sets the widgets of the fields in $values (strings, active a bool). */
    public function set(array $values): void;
    /** The six values as the widgets hold them. */
    public function read(): array;
    public function title(): string;
    /** Lets pending paints happen. */
    public function display(): void;
    /** Screenshots only: keeps the window live (event loop running) for $ms milliseconds. */
    public function hold(int $ms): void;
    public function close(): void;
}

// ---- Windows: Win32 controls ---------------------------------------------------------------------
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

final class Win32Window implements CustomerWindow
{
    private const LB_ADDSTRING = 0x0180, LB_INSERTSTRING = 0x0181, LB_DELETESTRING = 0x0182, LB_SETCURSEL = 0x0186;
    private const LB_GETTEXT = 0x0189, LB_GETTEXTLEN = 0x018A, LB_GETCOUNT = 0x018B, LB_INITSTORAGE = 0x01A8;
    private const WM_SETREDRAW = 0x000B, BM_GETCHECK = 0x00F0, BM_SETCHECK = 0x00F1;
    private FFI\CData $window;
    private FFI\CData $list;
    private FFI\CData $idLabel;
    /** @var array<string, FFI\CData> name, email, phone, credit_limit, notes */
    private array $fields = [];
    private FFI\CData $active;

    public function __construct(array $items)
    {
        Win32::load();
        $this->window = Win32::window('BenchCustomers', 'Customers', 800, 600, 15);   // COLOR_BTNFACE
        $id = 1;
        $child = function (string $class, string $text, int $style, int $x, int $y, int $w, int $h) use (&$id): FFI\CData {
            return Win32::child($this->window, $class, $text, $style, $x, $y, $w, $h, $id++);
        };
        $this->list = $child('LISTBOX', '', Win32::WS_BORDER | Win32::WS_VSCROLL | 0x1 | 0x100, 10, 10, 300, 580);   // LBS_NOTIFY | LBS_NOINTEGRALHEIGHT
        foreach (['Id', 'Name', 'Email', 'Phone', 'Credit limit', 'Notes'] as $i => $title) {
            $child('STATIC', $title, 0, 330, 14 + $i * 36, 100, 20);
        }
        $this->idLabel = $child('STATIC', '', 0, 440, 14, 200, 20);
        $edit = Win32::WS_BORDER | Win32::WS_TABSTOP | 0x80;          // ES_AUTOHSCROLL
        foreach (['name' => 46, 'email' => 82, 'phone' => 118, 'credit_limit' => 154] as $field => $top) {
            $this->fields[$field] = $child('EDIT', '', $edit, 440, $top, 340, 24);
        }
        $this->fields['notes'] = $child('EDIT', '', Win32::WS_BORDER | Win32::WS_TABSTOP | Win32::WS_VSCROLL
            | 0x4 | 0x40 | 0x1000, 440, 190, 340, 200);              // ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN
        $this->active = $child('BUTTON', 'Active', Win32::WS_TABSTOP | 0x3, 440, 400, 200, 24);   // BS_AUTOCHECKBOX
        $child('BUTTON', 'Save', Win32::WS_TABSTOP, 440, 440, 100, 32);   // BS_PUSHBUTTON

        // The bulk-load way: reserve storage, no redraws while adding.
        Win32::send($this->list, self::WM_SETREDRAW, 0);
        Win32::send($this->list, self::LB_INITSTORAGE, count($items), 2 * (strlen(implode('', $items)) + count($items)));
        foreach ($items as $item) {
            Win32::$user32Ptr->SendMessageW($this->list, self::LB_ADDSTRING, 0, Win32::wide($item));
        }
        Win32::send($this->list, self::WM_SETREDRAW, 1);
        Win32::show($this->window);                                    // the first paint
    }

    public function select(int $index): void
    {
        Win32::send($this->list, self::LB_SETCURSEL, $index);
    }

    public function count(): int
    {
        return Win32::send($this->list, self::LB_GETCOUNT);
    }

    public function itemText(int $index): string
    {
        $buf = Win32::$kernel32->new('uint16_t[' . (Win32::send($this->list, self::LB_GETTEXTLEN, $index) + 1) . ']');
        return Win32::utf8($buf, Win32::$user32Ptr->SendMessageW($this->list, self::LB_GETTEXT, $index, $buf));
    }

    /** A list box has no "set text": delete + insert at the index. */
    public function setItemText(int $index, string $text): void
    {
        Win32::send($this->list, self::LB_DELETESTRING, $index);
        Win32::$user32Ptr->SendMessageW($this->list, self::LB_INSERTSTRING, $index, Win32::wide($text));
        $this->select($index);
    }

    public function setId(string $id): void
    {
        Win32::setText($this->idLabel, $id);
    }

    public function id(): string
    {
        return Win32::text($this->idLabel);
    }

    public function set(array $values): void
    {
        foreach ($values as $field => $value) {
            match ($field) {
                'active' => Win32::send($this->active, self::BM_SETCHECK, $value ? 1 : 0),
                'notes' => Win32::setText($this->fields['notes'], str_replace("\n", "\r\n", $value)),
                default => Win32::setText($this->fields[$field], $value),
            };
        }
    }

    public function read(): array
    {
        $v = [];
        foreach (FIELDS as $field) {
            $v[$field] = match ($field) {
                'active' => Win32::send($this->active, self::BM_GETCHECK) === 1,
                'notes' => str_replace("\r\n", "\n", Win32::text($this->fields['notes'])),
                default => Win32::text($this->fields[$field]),
            };
        }
        return $v;
    }

    public function title(): string
    {
        return Win32::text($this->window);
    }

    public function display(): void
    {
        Win32::pump();
    }

    public function hold(int $ms): void
    {
        Win32::hold($this->window, $ms);
    }

    public function close(): void
    {
        Win32::close($this->window);
    }
}

// ---- macOS: AppKit -------------------------------------------------------------------------------
/** Objective-C runtime access for macOS: classes, selectors and typed objc_msgSend calls (as in ui-window.php). */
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

    public static function alloc(string $class): FFI\CData
    {
        return self::send('void *', '', self::cls($class), 'alloc');
    }
}

/** The customers window in AppKit: an NSTableView list and the edit form. */
final class AppKitWindow implements CustomerWindow
{
    private FFI\CData $pool;
    private FFI\CData $window;
    private FFI\CData $content;
    private FFI\CData $controller;
    private FFI\CData $table;
    private FFI\CData $idLabel;
    /** @var array<string, FFI\CData> name, email, phone, credit_limit */
    private array $fields = [];
    private FFI\CData $notes;
    private FFI\CData $active;

    public function __construct(array $items)
    {
        $this->pool = ObjC::send('void *', '', ObjC::alloc('NSAutoreleasePool'), 'init');
        $app = ObjC::send('void *', '', ObjC::cls('NSApplication'), 'sharedApplication');
        ObjC::send('bool', 'long', $app, 'setActivationPolicy:', 0);   // NSApplicationActivationPolicyRegular
        $style = 1 | 2 | 4 | 8;                                        // titled, closable, miniaturizable, resizable
        $this->window = ObjC::send('void *', 'CGRect, unsigned long, unsigned long, bool', ObjC::alloc('NSWindow'),
            'initWithContentRect:styleMask:backing:defer:', [100.0, 100.0, 800.0, 600.0], $style, 2, false);
        ObjC::send('void', 'bool', $this->window, 'setReleasedWhenClosed:', false);
        ObjC::send('void', 'void *', $this->window, 'setTitle:', ObjC::str('Customers'));
        $this->content = ObjC::send('void *', '', $this->window, 'contentView');

        // The list: an NSTableView whose only column is bound to the controller's strings.
        $array = ObjC::send('void *', 'unsigned long', ObjC::cls('NSMutableArray'), 'arrayWithCapacity:', count($items));
        foreach ($items as $item) {
            ObjC::send('void', 'void *', $array, 'addObject:', ObjC::str($item));
        }
        $this->controller = ObjC::send('void *', 'void *', ObjC::alloc('NSArrayController'), 'initWithContent:', $array);
        $this->table = ObjC::send('void *', 'CGRect', ObjC::alloc('NSTableView'), 'initWithFrame:', [0.0, 0.0, 300.0, 580.0]);
        $column = ObjC::send('void *', 'void *', ObjC::alloc('NSTableColumn'), 'initWithIdentifier:', ObjC::str('item'));
        ObjC::send('void', 'double', $column, 'setWidth:', 280.0);
        ObjC::send('void', 'void *', $this->table, 'addTableColumn:', $column);
        ObjC::send('void', 'void *', $this->table, 'setHeaderView:', null);
        ObjC::send('void', 'void *, void *, void *, void *', $column, 'bind:toObject:withKeyPath:options:',
            ObjC::str('value'), $this->controller, ObjC::str('arrangedObjects.self'), null);
        $scroll = ObjC::send('void *', 'CGRect', ObjC::alloc('NSScrollView'), 'initWithFrame:', [0.0, 0.0, 300.0, 580.0]);
        ObjC::send('void', 'bool', $scroll, 'setHasVerticalScroller:', true);
        ObjC::send('void', 'void *', $scroll, 'setDocumentView:', $this->table);
        $this->place($scroll, 10, 10, 300, 580);

        // The form.
        foreach (['Id', 'Name', 'Email', 'Phone', 'Credit limit', 'Notes'] as $i => $title) {
            $this->place($this->label($title), 330, 14 + $i * 36, 100, 20);
        }
        $this->idLabel = $this->place($this->label(''), 440, 14, 200, 20);
        foreach (['name' => 46, 'email' => 82, 'phone' => 118, 'credit_limit' => 154] as $field => $top) {
            $this->fields[$field] = $this->place(
                ObjC::send('void *', 'CGRect', ObjC::alloc('NSTextField'), 'initWithFrame:', [0.0, 0.0, 340.0, 24.0]), 440, $top, 340, 24);
        }
        $notesScroll = ObjC::send('void *', 'CGRect', ObjC::alloc('NSScrollView'), 'initWithFrame:', [0.0, 0.0, 340.0, 200.0]);
        $this->notes = ObjC::send('void *', 'CGRect', ObjC::alloc('NSTextView'), 'initWithFrame:', [0.0, 0.0, 340.0, 200.0]);
        ObjC::send('void', 'bool', $notesScroll, 'setHasVerticalScroller:', true);
        ObjC::send('void', 'void *', $notesScroll, 'setDocumentView:', $this->notes);
        $this->place($notesScroll, 440, 190, 340, 200);
        $this->active = $this->place(ObjC::send('void *', 'void *, void *, void *', ObjC::cls('NSButton'),
            'checkboxWithTitle:target:action:', ObjC::str('Active'), null, null), 440, 400, 200, 24);
        $this->place(ObjC::send('void *', 'void *, void *, void *', ObjC::cls('NSButton'),
            'buttonWithTitle:target:action:', ObjC::str('Save'), null, null), 440, 440, 100, 32);

        ObjC::send('void', 'void *', $this->window, 'makeKeyAndOrderFront:', null);
        ObjC::send('void', 'bool', $app, 'activateIgnoringOtherApps:', true);
        $this->display();                                              // the first paint
    }

    private function label(string $text): FFI\CData
    {
        return ObjC::send('void *', 'void *', ObjC::cls('NSTextField'), 'labelWithString:', ObjC::str($text));
    }

    /** Adds $view to the content view; the layout is written top-down, AppKit's y axis points up. */
    private function place(FFI\CData $view, int $x, int $top, int $w, int $h): FFI\CData
    {
        ObjC::send('void', 'CGRect', $view, 'setFrame:', [(float) $x, (float) (600 - $top - $h), (float) $w, (float) $h]);
        ObjC::send('void', 'void *', $this->content, 'addSubview:', $view);
        return $view;
    }

    public function display(): void
    {
        ObjC::send('void', '', $this->window, 'display');              // draws synchronously
        ObjC::send('void', '', $this->window, 'displayIfNeeded');
    }

    public function select(int $index): void
    {
        $set = ObjC::send('void *', 'unsigned long', ObjC::cls('NSIndexSet'), 'indexSetWithIndex:', $index);
        ObjC::send('void', 'void *, bool', $this->table, 'selectRowIndexes:byExtendingSelection:', $set, false);
        ObjC::send('void', 'long', $this->table, 'scrollRowToVisible:', $index);
    }

    public function count(): int
    {
        return ObjC::send('long', '', $this->table, 'numberOfRows');
    }

    public function itemText(int $index): string
    {
        $cell = ObjC::send('void *', 'long, long', $this->table, 'preparedCellAtColumn:row:', 0, $index);
        return ObjC::text(ObjC::send('void *', '', $cell, 'stringValue'));
    }

    /** Through the controller, so the bound table sees the change. */
    public function setItemText(int $index, string $text): void
    {
        ObjC::send('void', 'unsigned long', $this->controller, 'removeObjectAtArrangedObjectIndex:', $index);
        ObjC::send('void', 'void *, unsigned long', $this->controller, 'insertObject:atArrangedObjectIndex:', ObjC::str($text), $index);
        $this->select($index);
    }

    public function setId(string $id): void
    {
        ObjC::send('void', 'void *', $this->idLabel, 'setStringValue:', ObjC::str($id));
    }

    public function id(): string
    {
        return ObjC::text(ObjC::send('void *', '', $this->idLabel, 'stringValue'));
    }

    /** Sets the widgets of the fields in $values (strings, active a bool). */
    public function set(array $values): void
    {
        foreach ($values as $field => $value) {
            match ($field) {
                'active' => ObjC::send('void', 'long', $this->active, 'setState:', $value ? 1 : 0),
                'notes' => ObjC::send('void', 'void *', $this->notes, 'setString:', ObjC::str($value)),
                default => ObjC::send('void', 'void *', $this->fields[$field], 'setStringValue:', ObjC::str($value)),
            };
        }
    }

    /** The six values as the widgets hold them. */
    public function read(): array
    {
        $v = [];
        foreach (FIELDS as $field) {
            $v[$field] = match ($field) {
                'active' => ObjC::send('long', '', $this->active, 'state') === 1,
                'notes' => ObjC::text(ObjC::send('void *', '', $this->notes, 'string')),
                default => ObjC::text(ObjC::send('void *', '', $this->fields[$field], 'stringValue')),
            };
        }
        return $v;
    }

    public function title(): string
    {
        return ObjC::text(ObjC::send('void *', '', $this->window, 'title'));
    }

    /** Screenshots only: with BENCH_HOLD_MS set, the run loop keeps the window live that long. */
    public function hold(int $ms): void
    {
        $until = ObjC::send('void *', 'double', ObjC::cls('NSDate'), 'dateWithTimeIntervalSinceNow:', $ms / 1000.0);
        ObjC::send('void', 'void *', ObjC::send('void *', '', ObjC::cls('NSRunLoop'), 'currentRunLoop'), 'runUntilDate:', $until);
    }

    public function close(): void
    {
        ObjC::send('void', '', $this->window, 'close');
        ObjC::send('void', '', $this->window, 'release');
        ObjC::send('void', '', $this->pool, 'drain');
    }
}

// ---- the program --------------------------------------------------------------------------------
function main(int $port, string $editsPath): void
{
    if (PHP_OS_FAMILY !== 'Darwin' && PHP_OS_FAMILY !== 'Windows') {
        throw new RuntimeException('biz-desktop needs Win32 or AppKit; see the header comment');
    }
    $edits = json_decode(file_get_contents($editsPath), true, 512, JSON_THROW_ON_ERROR);
    $base = "http://127.0.0.1:$port";

    // 1. Load with the HTTP client API.
    [$status, $body] = http_request("$base/customers");
    if ($status !== 200) {
        throw new RuntimeException("GET /customers: status $status");
    }
    $customers = json_decode($body, true, 512, JSON_THROW_ON_ERROR)['customers'];

    // 2. The window.
    $items = array_map(fn(array $c): string => "{$c['id']} {$c['name']}", $customers);
    $ui = PHP_OS_FAMILY === 'Windows' ? new Win32Window($items) : new AppKitWindow($items);
    $fill = function (array $c) use ($ui): void {
        $ui->setId((string) $c['id']);
        $ui->set(['name' => $c['name'], 'email' => $c['email'], 'phone' => $c['phone'],
            'credit_limit' => (string) $c['credit_limit'], 'active' => $c['active'], 'notes' => $c['notes']]);
    };

    // 3. Customer A over the HTTP client API.
    $a = $edits['a']['id'];
    $ui->select($a - 1);
    $fill($customers[$a - 1]);
    $ui->set($edits['a']['invalid']);
    $aErrors = validate($ui->read());
    if (!$aErrors) {
        throw new RuntimeException('customer A: the invalid edit passed validation');
    }
    $ui->set($edits['a']['valid']);
    $va = $ui->read();
    if (validate($va)) {
        throw new RuntimeException('customer A: valid edit rejected: ' . implode(',', validate($va)));
    }
    [$aStatus] = http_request("$base/customers/$a", 'PUT', put_body($a, $va));
    $ui->setItemText($a - 1, "$a {$va['name']}");

    // 4. Customer B over hand-written HTTP/1.1 on raw sockets.
    $b = $edits['b']['id'];
    $ui->select($b - 1);
    [$status, $body] = raw_request($port, 'GET', "/customers/$b");
    if ($status !== 200) {
        throw new RuntimeException("GET /customers/$b: status $status");
    }
    $fill(json_decode($body, true, 512, JSON_THROW_ON_ERROR));
    $ui->set($edits['b']['valid']);
    $vb = $ui->read();
    if (validate($vb)) {
        throw new RuntimeException('customer B: valid edit rejected: ' . implode(',', validate($vb)));
    }
    [$bStatus] = raw_request($port, 'PUT', "/customers/$b", put_body($b, $vb));
    $ui->setItemText($b - 1, "$b {$vb['name']}");
    $ui->display();

    // 5. Read everything back from the widgets.
    $form = $ui->read();
    $lines = [
        'window=' . $ui->title(),
        'customers=' . $ui->count(),
        "a.id=$a",
        'a.errors=' . implode(',', $aErrors),
        "a.status=$aStatus",
        "b.id=$b",
        "b.status=$bStatus",
        'list.a=' . $ui->itemText($a - 1),
        'list.b=' . $ui->itemText($b - 1),
        'form.id=' . $ui->id(),
    ];
    foreach (FIELDS as $field) {
        $lines[] = "form.$field=" . (is_bool($form[$field]) ? ($form[$field] ? 'true' : 'false') : $form[$field]);
    }
    echo implode('', array_map(fn(string $line): string => esc($line) . "\n", $lines));
    flush();                                                           // complete before a screenshot hold

    // Screenshots only: with BENCH_HOLD_MS set, keep the window up (run loop running) after printing.
    if (hold_ms() > 0) {
        $ui->hold(hold_ms());
    }
    $ui->close();
}

main((int) $argv[1], $argv[2]);
