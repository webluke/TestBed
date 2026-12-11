<?php
// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a
// window; one pixel read back from the displayed image object; the result saved as PPM.
// Third-party variant: Imagick 3.8.1 (PECL, PHP-3.01) over ImageMagick (Windows: 7.1.1 Q16 from
// the PECL DLL zip; Ubuntu: php-imagick 3.7.0 on ImageMagick 6.9.12 Q16).
//
// ImageMagick decodes the PPM, crops (cropImage + setImagePage, which drops the crop offset from
// the page geometry) and encodes the output PPM (writeImage with the PPM coder, which writes
// exactly "P6\n<w> <h>\n255\n" for an 8-bit image without a comment). Pixels cross between
// ImageMagick and PHP as raw 8-bit RGB strings (getImageBlob() / readImageBlob() with the "rgb"
// format, depth 8); ImageMagick keeps 16-bit samples (Q16), and 8 -> 16 -> 8 bits is exact.
// Brightness, contrast and the blur stay hand-written, as in the standard-library source,
// because ImageMagick's level and convolution operators work in floating point: brightness and
// contrast are one 256-entry byte table applied with strtr(); the blur is separable with exact
// intermediate sums (rows unpacked and edge-padded, [1 4 6 4 1] horizontally, then vertically
// over five rows, rounded only at the end: (sum + 128) >> 8). Every step runs on the whole image,
// then ImageMagick cuts out the crop.
//
// GUI (tier 3, as in ui-window.php): the bundled FFI extension calls the OS windowing API (on
// Windows the run command loads ext/php_ffi.dll by absolute path).
//   - Windows, Win32: the cropped image goes into a top-down 24-bit DIB section (gdi32
//     CreateDIBSection; rows of BGR pixels padded to 4 bytes, copied in with FFI::memcpy), shown
//     by a system STATIC control with SS_BITMAP (STM_SETIMAGE), so the control paints it and no
//     window procedure in PHP is needed; UpdateWindow returns after WM_PAINT. The centre pixel is
//     read with GetPixel from the bitmap the control reports (STM_GETIMAGE) in a memory DC.
//   - Linux, Xlib: an XImage (XCreateImage, ZPixmap, 32 bits per pixel, data in malloc'ed memory
//     that XDestroyImage frees) is drawn with XPutImage on the window's first Expose; the centre
//     pixel is read back with XGetPixel from that XImage. Pixels are composed with the default
//     visual's channel masks.
//   - macOS, AppKit through objc_msgSend: an NSBitmapImageRep (24-bit RGB) in an NSImage, shown
//     by an NSImageView at 1:1; display + displayIfNeeded paint it; the centre pixel is read back
//     with getPixel:atX:y: from the representation the view's image holds.
// BENCH_HOLD_MS keeps the window up for screenshots (see the end of each backend).
declare(strict_types=1);

/** BENCH_HOLD_MS, for screenshots only: how long to keep the window open after printing (0 = not at all). */
function hold_ms(): int
{
    return (int) (getenv('BENCH_HOLD_MS') ?: 0);
}

// ---- image maths --------------------------------------------------------------------------------
/** The image's pixels as raw 8-bit RGB. */
function rgb_bytes(Imagick $im): string
{
    $im->setFormat('rgb');
    $im->setImageFormat('rgb');
    $im->setImageDepth(8);
    return $im->getImageBlob();
}

/** An ImageMagick image from raw 8-bit RGB. */
function from_rgb(int $w, int $h, string $rgb): Imagick
{
    $im = new Imagick();
    $im->setSize($w, $h);
    $im->setOption('depth', '8');
    $im->setFormat('rgb');
    $im->readImageBlob($rgb);
    return $im;
}

/** @return array{int, int, string} width, height and the RGB bytes of the PPM, decoded by ImageMagick */
function read_ppm(string $path): array
{
    $im = new Imagick($path);
    if ($im->getImageFormat() !== 'PPM') {
        throw new RuntimeException('not a PPM');
    }
    return [$im->getImageWidth(), $im->getImageHeight(), rgb_bytes($im)];
}

/** Brightness +20 (clamped), then contrast x1.2 around 128, as one byte table for strtr(). */
function tone(string $px): string
{
    $to = '';
    for ($v = 0; $v < 256; $v++) {
        $t = 6 * min(255, $v + 20) - 128;
        $to .= chr($t <= 0 ? 0 : min(255, intdiv($t, 5)));
    }
    return strtr($px, implode('', array_map('chr', range(0, 255))), $to);
}

/** 5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping, on interleaved RGB rows. */
function blur(int $w, int $h, string $src): string
{
    $stride = $w * 3;
    // Horizontal sums of row $y; same-channel neighbours are 3 apart, so with two pixels of
    // padding on each side, element $i of the row is at $p[$i + 6].
    $hsum = function (int $y) use ($src, $stride): array {
        $a = unpack('C*', substr($src, $y * $stride, $stride));
        $first = array_slice($a, 0, 3);
        $last = array_slice($a, -3);
        $p = array_merge($first, $first, $a, $last, $last);
        $s = [];
        for ($i = 0; $i < $stride; $i++) {
            $s[$i] = $p[$i] + 4 * ($p[$i + 3] + $p[$i + 9]) + 6 * $p[$i + 6] + $p[$i + 12];
        }
        return $s;
    };
    $rows = [];                                     // horizontal sums of the rows in use, by row index
    $out = [];
    for ($y = 0; $y < $h; $y++) {
        $r = [];
        foreach ([-2, -1, 0, 1, 2] as $d) {
            $yy = min(max($y + $d, 0), $h - 1);
            $r[] = $rows[$yy] ??= $hsum($yy);
        }
        unset($rows[$y - 2]);                       // no longer needed by later rows
        [$r0, $r1, $r2, $r3, $r4] = $r;
        $o = [];
        for ($i = 0; $i < $stride; $i++) {
            $o[$i] = ($r0[$i] + 4 * ($r1[$i] + $r3[$i]) + 6 * $r2[$i] + $r4[$i] + 128) >> 8;
        }
        $out[] = pack('C*', ...$o);
    }
    return implode('', $out);
}

// ---- Windows: a DIB section in a STATIC control ---------------------------------------------------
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

/** @param callable(string, array{int, int, int}): void $report gets the title and the centre pixel */
function run_win32(string $img, int $w, int $h, callable $report): void
{
    Win32::load();
    $gdi = FFI::cdef(<<<'C'
        typedef struct { unsigned int biSize; int biWidth, biHeight; unsigned short biPlanes, biBitCount;
                         unsigned int biCompression, biSizeImage; int biXPelsPerMeter, biYPelsPerMeter;
                         unsigned int biClrUsed, biClrImportant; } BITMAPINFOHEADER;
        void *CreateDIBSection(void *dc, const BITMAPINFOHEADER *info, unsigned int usage, void **bits, void *section, unsigned int offset);
        int GdiFlush(void);
        void *CreateCompatibleDC(void *dc);
        void *SelectObject(void *dc, void *object);
        unsigned int GetPixel(void *dc, int x, int y);
        int DeleteDC(void *dc);
        int DeleteObject(void *object);
        C, 'gdi32.dll');
    [$ssBitmap, $stmSetImage, $stmGetImage] = [0x0E, 0x0172, 0x0173];

    // A top-down (negative height) 24-bit DIB: rows of BGR pixels, each padded to 4 bytes.
    $bmi = $gdi->new('BITMAPINFOHEADER');
    [$bmi->biSize, $bmi->biWidth, $bmi->biHeight, $bmi->biPlanes, $bmi->biBitCount] = [FFI::sizeof($bmi), $w, -$h, 1, 24];
    $bits = $gdi->new('void *');
    $bitmap = $gdi->CreateDIBSection(null, FFI::addr($bmi), 0, FFI::addr($bits), null, 0);   // DIB_RGB_COLORS
    if ($bitmap === null) {
        throw new RuntimeException('CreateDIBSection failed');
    }
    $bgr = $img;
    for ($i = 0, $n = strlen($img); $i < $n; $i += 3) {               // swap R and B in place
        $bgr[$i] = $img[$i + 2];
        $bgr[$i + 2] = $img[$i];
    }
    $rowBytes = ($w * 3 + 3) & ~3;
    if ($rowBytes !== $w * 3) {
        $bgr = implode('', array_map(fn(string $row): string => str_pad($row, $rowBytes, "\0"), str_split($bgr, $w * 3)));
    }
    FFI::memcpy($bits, $bgr, strlen($bgr));                           // into the section's pixel memory
    $gdi->GdiFlush();

    $window = Win32::window('BenchPhotoWindow', 'Photo', $w, $h, 5);   // COLOR_WINDOW
    $view = Win32::child($window, 'STATIC', '', $ssBitmap, 0, 0, $w, $h, 1);
    Win32::$user32Ptr->SendMessageW($view, $stmSetImage, 0, $bitmap);   // IMAGE_BITMAP
    Win32::show($window);
    Win32::$user32->UpdateWindow($view);                               // returns after the control's WM_PAINT

    // Read the centre pixel from the bitmap the control shows (COLORREF = 0x00BBGGRR).
    $shown = Win32::$kernel32->cast('void *', Win32::send($view, $stmGetImage));
    $dc = $gdi->CreateCompatibleDC(null);
    $old = $gdi->SelectObject($dc, $shown);
    $ref = $gdi->GetPixel($dc, intdiv($w, 2), intdiv($h, 2));
    $gdi->SelectObject($dc, $old);
    $gdi->DeleteDC($dc);
    $report(Win32::text($window), [$ref & 0xFF, ($ref >> 8) & 0xFF, ($ref >> 16) & 0xFF]);

    // Screenshots only: with BENCH_HOLD_MS set, the message loop keeps the window live that long.
    if (hold_ms() > 0) {
        Win32::hold($window, hold_ms());
    }
    Win32::close($window);
    $gdi->DeleteObject($bitmap);
}

// ---- Linux: an XImage drawn with XPutImage ----------------------------------------------------------
/** @param callable(string, array{int, int, int}): void $report gets the title and the centre pixel */
function run_xlib(string $img, int $w, int $h, callable $report): void
{
    $x = FFI::cdef(<<<'C'
        typedef unsigned long Window;
        typedef struct _XDisplay Display;
        typedef struct _XGC *GC;
        typedef struct { void *ext_data; unsigned long visualid; int c_class;
                         unsigned long red_mask, green_mask, blue_mask; int bits_per_rgb, map_entries; } Visual;
        typedef struct _XImage XImage;
        typedef union { int type; long pad[24]; } XEvent;
        Display *XOpenDisplay(const char *name);
        int XDefaultScreen(Display *d);
        Window XRootWindow(Display *d, int screen);
        Visual *XDefaultVisual(Display *d, int screen);
        int XDefaultDepth(Display *d, int screen);
        GC XDefaultGC(Display *d, int screen);
        unsigned long XBlackPixel(Display *d, int screen);
        Window XCreateSimpleWindow(Display *d, Window parent, int x, int y, unsigned int w, unsigned int h,
                                   unsigned int border, unsigned long border_pixel, unsigned long background);
        int XStoreName(Display *d, Window w, const char *name);
        int XFetchName(Display *d, Window w, char **name_return);
        int XSelectInput(Display *d, Window w, long mask);
        int XMapWindow(Display *d, Window w);
        int XNextEvent(Display *d, XEvent *e);
        int XPending(Display *d);
        int XConnectionNumber(Display *d);
        XImage *XCreateImage(Display *d, Visual *v, unsigned int depth, int format, int offset, char *data,
                             unsigned int w, unsigned int h, int bitmap_pad, int bytes_per_line);
        int XPutImage(Display *d, Window w, GC gc, XImage *img, int sx, int sy, int dx, int dy, unsigned int w, unsigned int h);
        unsigned long XGetPixel(XImage *img, int x, int y);
        int XDestroyImage(XImage *img);
        int XSync(Display *d, int discard);
        int XFree(void *data);
        int XDestroyWindow(Display *d, Window w);
        int XCloseDisplay(Display *d);
        C, 'libX11.so.6');
    $libc = FFI::cdef('void *malloc(size_t n); struct pollfd { int fd; short events; short revents; };
        int poll(struct pollfd *fds, unsigned long n, int timeout);', 'libc.so.6');
    [$expose, $exposureMask, $zPixmap] = [12, 1 << 15, 2];

    $dpy = $x->XOpenDisplay(null);
    if ($dpy === null) {
        throw new RuntimeException('cannot open the X display');
    }
    $scr = $x->XDefaultScreen($dpy);
    $visual = $x->XDefaultVisual($dpy, $scr);
    $masks = [$visual->red_mask, $visual->green_mask, $visual->blue_mask];
    $shifts = array_map(fn(int $m): int => $m === 0 ? 0 : strlen(decbin($m & -$m)) - 1, $masks);
    // 32 bits per pixel, little-endian: each pixel is the channel values shifted into their masks.
    [$sr, $sg, $sb] = $shifts;
    $bytes = unpack('C*', $img);
    $pixels = [];
    for ($i = 1, $n = count($bytes); $i <= $n; $i += 3) {
        $pixels[] = ($bytes[$i] << $sr) | ($bytes[$i + 1] << $sg) | ($bytes[$i + 2] << $sb);
    }
    $packed = pack('V*', ...$pixels);
    $data = $libc->malloc(strlen($packed));                            // freed by XDestroyImage
    FFI::memcpy($data, $packed, strlen($packed));
    $image = $x->XCreateImage($dpy, $visual, $x->XDefaultDepth($dpy, $scr), $zPixmap, 0, $x->cast('char *', $data), $w, $h, 32, $w * 4);
    if ($image === null) {
        throw new RuntimeException('XCreateImage failed');
    }

    $black = $x->XBlackPixel($dpy, $scr);
    $win = $x->XCreateSimpleWindow($dpy, $x->XRootWindow($dpy, $scr), 0, 0, $w, $h, 0, $black, $black);
    $x->XStoreName($dpy, $win, 'Photo');
    $x->XSelectInput($dpy, $win, $exposureMask);
    $x->XMapWindow($dpy, $win);
    $gc = $x->XDefaultGC($dpy, $scr);
    $event = $x->new('XEvent');
    // Handles one event: every Expose (re)draws the image. Returns true for an Expose.
    $handle = function () use ($x, $dpy, $event, $expose, $win, $gc, $image, $w, $h): bool {
        $x->XNextEvent($dpy, FFI::addr($event));
        if ($event->type !== $expose) {
            return false;
        }
        $x->XPutImage($dpy, $win, $gc, $image, 0, 0, 0, 0, $w, $h);
        return true;
    };
    while (!$handle()) {                                               // the first Expose: mapped and drawn
    }
    $x->XSync($dpy, 0);                                                // the drawing requests have reached the server

    $name = $x->new('char *');
    $x->XFetchName($dpy, $win, FFI::addr($name));
    $title = FFI::string($name);
    $x->XFree($name);
    $p = $x->XGetPixel($image, intdiv($w, 2), intdiv($h, 2));
    $report($title, [($p & $masks[0]) >> $sr, ($p & $masks[1]) >> $sg, ($p & $masks[2]) >> $sb]);

    // Screenshots only: with BENCH_HOLD_MS set, keep handling events that long. Xlib has no timers,
    // so poll() on the X connection (with a timeout) is the event loop.
    if (hold_ms() > 0) {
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
    $x->XDestroyImage($image);
    $x->XDestroyWindow($dpy, $win);
    $x->XCloseDisplay($dpy);
}

// ---- macOS: NSBitmapImageRep in an NSImageView ------------------------------------------------------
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

/** @param callable(string, array{int, int, int}): void $report gets the title and the centre pixel */
function run_appkit(string $img, int $w, int $h, callable $report): void
{
    $pool = ObjC::send('void *', '', ObjC::alloc('NSAutoreleasePool'), 'init');
    $app = ObjC::send('void *', '', ObjC::cls('NSApplication'), 'sharedApplication');
    ObjC::send('bool', 'long', $app, 'setActivationPolicy:', 0);       // NSApplicationActivationPolicyRegular

    // The rep allocates its own pixel buffer (planes = NULL); the rows are copied into it.
    $rep = ObjC::send('void *', 'void *, long, long, long, long, bool, bool, void *, long, long', ObjC::alloc('NSBitmapImageRep'),
        'initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:',
        null, $w, $h, 8, 3, false, false, ObjC::str('NSDeviceRGBColorSpace'), 0, 24);
    $rowBytes = ObjC::send('long', '', $rep, 'bytesPerRow');
    $rows = $rowBytes === $w * 3 ? $img : implode('', array_map(
        fn(string $row): string => str_pad($row, $rowBytes, "\0"), str_split($img, $w * 3)));
    FFI::memcpy(ObjC::send('void *', '', $rep, 'bitmapData'), $rows, strlen($rows));
    // NSSize {double, double} is passed like two doubles (two floating-point registers).
    $image = ObjC::send('void *', 'double, double', ObjC::alloc('NSImage'), 'initWithSize:', (float) $w, (float) $h);
    ObjC::send('void', 'void *', $image, 'addRepresentation:', $rep);

    $style = 1 | 2 | 4;                                                // titled, closable, miniaturizable
    $window = ObjC::send('void *', 'CGRect, unsigned long, unsigned long, bool', ObjC::alloc('NSWindow'),
        'initWithContentRect:styleMask:backing:defer:', [100.0, 100.0, (float) $w, (float) $h], $style, 2, false);
    ObjC::send('void', 'bool', $window, 'setReleasedWhenClosed:', false);
    ObjC::send('void', 'void *', $window, 'setTitle:', ObjC::str('Photo'));
    $view = ObjC::send('void *', 'CGRect', ObjC::alloc('NSImageView'), 'initWithFrame:', [0.0, 0.0, (float) $w, (float) $h]);
    ObjC::send('void', 'unsigned long', $view, 'setImageScaling:', 2); // NSImageScaleNone: 1:1
    ObjC::send('void', 'void *', $view, 'setImage:', $image);
    ObjC::send('void', 'void *', $window, 'setContentView:', $view);
    ObjC::send('void', 'void *', $window, 'makeKeyAndOrderFront:', null);
    ObjC::send('void', 'bool', $app, 'activateIgnoringOtherApps:', true);
    ObjC::send('void', '', $window, 'display');                        // draws synchronously
    ObjC::send('void', '', $window, 'displayIfNeeded');

    // Read the centre pixel back from the image the view shows (its first representation).
    $shown = ObjC::send('void *', '', ObjC::send('void *', '', ObjC::send('void *', '', $view, 'image'), 'representations'), 'firstObject');
    $px = FFI::cdef()->new('unsigned long[4]');                    // (a static FFI::new is deprecated in PHP 8.6)
    ObjC::send('void', 'unsigned long *, long, long', $shown, 'getPixel:atX:y:', $px, intdiv($w, 2), intdiv($h, 2));
    $report(ObjC::text(ObjC::send('void *', '', $window, 'title')), [$px[0], $px[1], $px[2]]);

    // Screenshots only: with BENCH_HOLD_MS set, the run loop keeps the window live that long.
    if (hold_ms() > 0) {
        $until = ObjC::send('void *', 'double', ObjC::cls('NSDate'), 'dateWithTimeIntervalSinceNow:', hold_ms() / 1000.0);
        ObjC::send('void', 'void *', ObjC::send('void *', '', ObjC::cls('NSRunLoop'), 'currentRunLoop'), 'runUntilDate:', $until);
    }
    ObjC::send('void', '', $window, 'close');
    ObjC::send('void', '', $window, 'release');
    ObjC::send('void', '', $pool, 'drain');
}

// ---- the program -------------------------------------------------------------------------------
function main(array $argv): void
{
    [, $src, $dst] = $argv;
    [$cx, $cy, $cw, $ch] = array_map('intval', array_slice($argv, 3, 4));
    [$w, $h, $px] = read_ppm($src);
    $image = from_rgb($w, $h, blur($w, $h, tone($px)));                // steps 2-4 on the whole image
    $image->cropImage($cw, $ch, $cx, $cy);                             // step 5
    $image->setImagePage(0, 0, 0, 0);
    $crop = rgb_bytes($image);

    $report = function (string $title, array $center) use ($dst, $image, $cw, $ch, $crop): void {
        $image->setFormat('ppm');                                      // ImageMagick's PPM coder
        $image->setImageFormat('ppm');
        $image->writeImage($dst);
        $sums = [0, 0, 0];
        $bytes = unpack('C*', $crop);
        for ($i = 1, $n = count($bytes); $i <= $n; $i += 3) {
            $sums[0] += $bytes[$i];
            $sums[1] += $bytes[$i + 1];
            $sums[2] += $bytes[$i + 2];
        }
        [$mx, $my] = [intdiv($cw, 2), intdiv($ch, 2)];
        echo "window=$title\nwidth=$cw\nheight=$ch\nsum_r=$sums[0]\nsum_g=$sums[1]\nsum_b=$sums[2]\n",
            "center=$mx,$my:", implode(',', $center), "\n";
        flush();                                                       // complete before a screenshot hold
    };
    match (PHP_OS_FAMILY) {
        'Darwin' => run_appkit($crop, $cw, $ch, $report),
        'Linux' => run_xlib($crop, $cw, $ch, $report),
        'Windows' => run_win32($crop, $cw, $ch, $report),
        default => throw new RuntimeException('no native GUI binding for ' . PHP_OS_FAMILY),
    };
}

main($argv);
