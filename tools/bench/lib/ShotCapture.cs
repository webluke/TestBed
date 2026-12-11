// ShotCapture.cs - finds a program's window by its title and captures it, per OS (`bench shots`).
//
//   Windows  user32/gdi32/dwmapi: EnumWindows (visible, not cloaked, exact title; owned by one of
//            the job's processes preferred). The capture thread is made per-monitor DPI aware, so
//            all coordinates are physical pixels. DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS)
//            gives the visible bounds (without the invisible resize borders). PrintWindow with
//            PW_RENDERFULLCONTENT draws the window into a DIB section, also when it is covered and
//            for DirectX/WPF/WinUI content; if that yields a blank image, the window is brought to
//            the front and BitBlt-ed from the screen instead.
//   Linux    libX11 (X11 or XWayland, e.g. WSLg): XQueryTree walk from the root, title from
//            _NET_WM_NAME (UTF-8) or WM_NAME (XFetchName), owner from _NET_WM_PID where the
//            toolkit sets it, map state from XGetWindowAttributes, pixels from XGetImage(ZPixmap).
//            The program gets GDK_BACKEND=x11 and GSK_RENDERER=cairo in shots mode so GTK 4 uses
//            XWayland with software drawing (a GL window reads back blank). Toolkits that only use
//            Wayland under WSLg (Qt without libxcb-cursor0, winit/egui) have no X11 window: no-window.
//   macOS    the window list from CGWindowListCopyWindowInfo (through `osascript -l JavaScript`;
//            owner pid, name, layer), the capture with `screencapture -x -o -l<window id>`. Without
//            the Screen Recording permission macOS hides other apps' window names and refuses the
//            capture ("could not create image from display"); see MacPermissionHint.
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json.Nodes;

namespace Bench;

/// <param name="Status">ok | no-window | capture-failed</param>
/// <param name="Image">the pixels (Windows, Linux)</param>
/// <param name="Png">a finished PNG (macOS: screencapture's)</param>
sealed record CaptureResult(string Status, string? Message = null, RgbImage? Image = null, byte[]? Png = null, bool PermissionDenied = false);

static class ShotCapture
{
    public const string MacPermissionHint =
        "macOS refused the screen capture (\"could not create image from display\"): the program the capture runs under " +
        "needs the Screen Recording permission. On the Mac open System Settings > Privacy & Security > " +
        "Screen & System Audio Recording and turn it on for that program: over SSH that is /usr/libexec/sshd-keygen-wrapper " +
        "(add it with the + button; Cmd+Shift+G types the path), in a local session it is your terminal app. Then run `bench shots` again.";

    /// <summary>How long to keep looking for the window (it may appear a moment after the output).</summary>
    static readonly TimeSpan FindTimeout = TimeSpan.FromSeconds(2);

    public static CaptureResult Capture(string title, Func<IReadOnlyList<int>> pids)
    {
        if (OperatingSystem.IsWindows()) return WinShot.Capture(title, pids);
        if (OperatingSystem.IsMacOS()) return MacShot.Capture(title, pids);
        return X11Shot.Capture(title, pids);
    }

    /// <summary>Calls <paramref name="find"/> until it returns a window or the time is up.</summary>
    public static T? Retry<T>(Func<T?> find) where T : struct
    {
        var sw = Stopwatch.StartNew();
        while (true)
        {
            var w = find();
            if (w != null || sw.Elapsed > FindTimeout) return w;
            Thread.Sleep(100);
        }
    }

    /// <summary>True if every pixel has the same colour (a capture that drew nothing).</summary>
    public static bool Blank(byte[] rgb)
    {
        for (int i = 3; i < rgb.Length; i++) if (rgb[i] != rgb[i % 3]) return false;
        return true;
    }
}

// ============================================================================================
// Windows
// ============================================================================================
static class WinShot
{
    public static CaptureResult Capture(string title, Func<IReadOnlyList<int>> pids)
    {
        // Per-monitor DPI awareness for this thread only: physical pixels everywhere.
        var oldCtx = N.SetThreadDpiAwarenessContext(N.DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        try
        {
            var hwnd = ShotCapture.Retry<IntPtr>(() => Find(title, pids()) is var h && h != IntPtr.Zero ? h : null);
            if (hwnd == null) return new("no-window", $"no visible top-level window titled \"{title}\"");
            var h = hwnd.Value;
            if (!N.GetWindowRect(h, out var wr)) return new("capture-failed", "GetWindowRect failed");
            if (N.DwmGetWindowAttribute(h, N.DWMWA_EXTENDED_FRAME_BOUNDS, out N.RECT fr, Marshal.SizeOf<N.RECT>()) != 0) fr = wr;
            // The visible frame inside the window rectangle.
            int x0 = Math.Max(0, fr.Left - wr.Left), y0 = Math.Max(0, fr.Top - wr.Top);
            int ww = wr.Right - wr.Left, wh = wr.Bottom - wr.Top;
            int w = Math.Min(fr.Right - fr.Left, ww - x0), hgt = Math.Min(fr.Bottom - fr.Top, wh - y0);
            if (w <= 0 || hgt <= 0) return new("capture-failed", $"window has no size ({ww}x{wh})");

            var full = Grab(ww, wh, (mem, _) => N.PrintWindow(h, mem, N.PW_RENDERFULLCONTENT));
            var img = full != null ? Crop(full, ww, x0, y0, w, hgt) : null;
            string? note = null;
            if (img == null || ShotCapture.Blank(img.Rgb))
            {
                // Fallback: bring it to the front and copy it from the screen.
                if (N.IsIconic(h)) N.ShowWindow(h, N.SW_RESTORE);
                N.SetForegroundWindow(h);
                N.BringWindowToTop(h);
                Thread.Sleep(300);
                var scr = Grab(w, hgt, (mem, screen) => N.BitBlt(mem, 0, 0, w, hgt, screen, fr.Left, fr.Top, N.SRCCOPY | N.CAPTUREBLT));
                if (scr == null) return new("capture-failed", "PrintWindow and BitBlt both failed");
                img = new RgbImage(w, hgt, scr);
                note = "PrintWindow drew nothing; copied from the screen";
                if (ShotCapture.Blank(img.Rgb)) return new("capture-failed", "the captured image is blank (PrintWindow and screen copy)");
            }
            return new("ok", note, img);
        }
        finally
        {
            if (oldCtx != IntPtr.Zero) N.SetThreadDpiAwarenessContext(oldCtx);
        }
    }

    static IntPtr Find(string title, IReadOnlyList<int> pids)
    {
        IntPtr owned = IntPtr.Zero, any = IntPtr.Zero;
        var buf = new char[title.Length + 2];
        N.EnumWindows((h, _) =>
        {
            if (!N.IsWindowVisible(h)) return true;
            if (N.DwmGetWindowAttribute(h, N.DWMWA_CLOAKED, out int cloaked, 4) == 0 && cloaked != 0) return true;
            if (N.GetWindowTextLengthW(h) != title.Length) return true;
            int n = N.GetWindowTextW(h, buf, buf.Length);
            if (n != title.Length || !buf.AsSpan(0, n).SequenceEqual(title)) return true;
            N.GetWindowThreadProcessId(h, out uint pid);
            if (pids.Contains((int)pid)) { owned = h; return false; }
            if (any == IntPtr.Zero) any = h;
            return true;
        }, IntPtr.Zero);
        return owned != IntPtr.Zero ? owned : any;
    }

    /// <summary>A w x h 32-bit top-down DIB section, drawn into by <paramref name="draw"/>(memDC, screenDC);
    /// returns its pixels as RGB, or null if drawing failed.</summary>
    static byte[]? Grab(int w, int h, Func<IntPtr, IntPtr, bool> draw)
    {
        IntPtr screen = N.GetDC(IntPtr.Zero), mem = IntPtr.Zero, bmp = IntPtr.Zero, old = IntPtr.Zero;
        try
        {
            mem = N.CreateCompatibleDC(screen);
            var bi = new N.BITMAPINFOHEADER { biSize = 40, biWidth = w, biHeight = -h, biPlanes = 1, biBitCount = 32 };
            bmp = N.CreateDIBSection(screen, ref bi, 0, out var bits, IntPtr.Zero, 0);
            if (bmp == IntPtr.Zero) return null;
            old = N.SelectObject(mem, bmp);
            if (!draw(mem, screen)) return null;
            N.GdiFlush();
            var bgra = new byte[w * h * 4];
            Marshal.Copy(bits, bgra, 0, bgra.Length);
            var rgb = new byte[w * h * 3];
            for (int i = 0, j = 0; i < bgra.Length; i += 4, j += 3) { rgb[j] = bgra[i + 2]; rgb[j + 1] = bgra[i + 1]; rgb[j + 2] = bgra[i]; }
            return rgb;
        }
        finally
        {
            if (old != IntPtr.Zero) N.SelectObject(mem, old);
            if (bmp != IntPtr.Zero) N.DeleteObject(bmp);
            if (mem != IntPtr.Zero) N.DeleteDC(mem);
            N.ReleaseDC(IntPtr.Zero, screen);
        }
    }

    static RgbImage Crop(byte[] rgb, int fullW, int x0, int y0, int w, int h)
    {
        var o = new byte[w * h * 3];
        for (int y = 0; y < h; y++) Buffer.BlockCopy(rgb, ((y0 + y) * fullW + x0) * 3, o, y * w * 3, w * 3);
        return new RgbImage(w, h, o);
    }

    static class N
    {
        public static readonly IntPtr DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4;
        public const int DWMWA_EXTENDED_FRAME_BOUNDS = 9, DWMWA_CLOAKED = 14;
        public const uint PW_RENDERFULLCONTENT = 2;
        public const int SRCCOPY = 0x00CC0020, CAPTUREBLT = 0x40000000;
        public const int SW_RESTORE = 9;

        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

        [StructLayout(LayoutKind.Sequential)]
        public struct BITMAPINFOHEADER
        {
            public uint biSize;
            public int biWidth, biHeight;
            public ushort biPlanes, biBitCount;
            public uint biCompression, biSizeImage;
            public int biXPelsPerMeter, biYPelsPerMeter;
            public uint biClrUsed, biClrImportant;
            public uint pad0, pad1;   // room for the one RGBQUAD of a BITMAPINFO (unused with BI_RGB, 32 bpp)
        }

        public delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);

        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] public static extern int GetWindowTextLengthW(IntPtr h);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, [Out] char[] buf, int max);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
        [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT value, int size);
        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int value, int size);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateDIBSection(IntPtr dc, ref BITMAPINFOHEADER bi, uint usage, out IntPtr bits, IntPtr section, uint offset);
        [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr dc, IntPtr obj);
        [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
        [DllImport("gdi32.dll")] public static extern bool BitBlt(IntPtr dst, int x, int y, int w, int h, IntPtr src, int sx, int sy, int rop);
        [DllImport("gdi32.dll")] public static extern bool GdiFlush();
    }
}

// ============================================================================================
// Linux: X11 / XWayland through libX11
// ============================================================================================
static class X11Shot
{
    const string Lib = "libX11.so.6";
    delegate int ErrorHandler(IntPtr dpy, IntPtr ev);
    delegate int DestroyImageFn(IntPtr img);
    static readonly ErrorHandler IgnoreErrors = (_, _) => 0;   // kept alive: Xlib holds the pointer
    static int handlerSet;

    public static CaptureResult Capture(string title, Func<IReadOnlyList<int>> pids)
    {
        IntPtr dpy;
        try
        {
            // Xlib's default error handler exits the process, e.g. on BadMatch or a window that was just destroyed.
            if (Interlocked.Exchange(ref handlerSet, 1) == 0) XSetErrorHandler(IgnoreErrors);
            dpy = XOpenDisplay(IntPtr.Zero);
        }
        catch (DllNotFoundException) { return new("capture-failed", $"{Lib} not found"); }
        if (dpy == IntPtr.Zero) return new("capture-failed", $"cannot open X display \"{Environment.GetEnvironmentVariable("DISPLAY")}\"");
        try
        {
            var win = ShotCapture.Retry<ulong>(() => Find(dpy, title, pids()) is var w && w != 0 ? w : null);
            if (win == null) return new("no-window", $"no viewable X11 window titled \"{title}\"");
            var attrs = Marshal.AllocHGlobal(256);
            try
            {
                if (XGetWindowAttributes(dpy, win.Value, attrs) == 0) return new("capture-failed", "XGetWindowAttributes failed");
                int w = Marshal.ReadInt32(attrs, 8), h = Marshal.ReadInt32(attrs, 12);
                var img = XGetImage(dpy, win.Value, 0, 0, (uint)w, (uint)h, ~0UL, 2 /* ZPixmap */);
                if (img == IntPtr.Zero) return new("capture-failed", $"XGetImage failed for a {w}x{h} window");
                try
                {
                    var rgb = ToRgb(img, out int iw, out int ih, out string? err);
                    if (rgb == null) return new("capture-failed", err);
                    if (ShotCapture.Blank(rgb)) return new("capture-failed", "the captured image is blank");
                    return new("ok", null, new RgbImage(iw, ih, rgb));
                }
                finally
                {
                    // XDestroyImage is a macro over the image's own f.destroy_image (offset 96 on 64-bit).
                    var fn = Marshal.ReadIntPtr(img, 96);
                    if (fn != IntPtr.Zero) Marshal.GetDelegateForFunctionPointer<DestroyImageFn>(fn)(img);
                }
            }
            finally { Marshal.FreeHGlobal(attrs); }
        }
        finally { XCloseDisplay(dpy); }
    }

    /// <summary>The window titled <paramref name="title"/>: one owned (_NET_WM_PID) by <paramref name="pids"/> first,
    /// else any viewable one (Tk and raw Xlib programs do not set _NET_WM_PID).</summary>
    static ulong Find(IntPtr dpy, string title, IReadOnlyList<int> pids)
    {
        ulong netName = XInternAtom(dpy, "_NET_WM_NAME", false), utf8 = XInternAtom(dpy, "UTF8_STRING", false);
        ulong netPid = XInternAtom(dpy, "_NET_WM_PID", false);
        ulong owned = 0, any = 0;
        var attrs = Marshal.AllocHGlobal(256);
        try
        {
            void Walk(ulong w, int depth)
            {
                if (owned != 0 || depth > 6) return;
                if (XQueryTree(dpy, w, out _, out _, out var kids, out uint n) == 0) return;
                var children = new ulong[n];
                for (int i = 0; i < n; i++) children[i] = (ulong)Marshal.ReadInt64(kids, i * 8);
                if (kids != IntPtr.Zero) XFree(kids);
                foreach (var c in children)
                {
                    if (owned != 0) return;
                    if (Title(dpy, c, netName, utf8) == title && XGetWindowAttributes(dpy, c, attrs) != 0
                        && Marshal.ReadInt32(attrs, 92) == 2 /* IsViewable */ && Marshal.ReadInt32(attrs, 8) > 1)
                    {
                        var pid = Cardinal(dpy, c, netPid);
                        if (pid.HasValue && pids.Contains((int)pid.Value)) { owned = c; return; }
                        if (any == 0) any = c;
                    }
                    Walk(c, depth + 1);
                }
            }
            Walk(XDefaultRootWindow(dpy), 0);
        }
        finally { Marshal.FreeHGlobal(attrs); }
        return owned != 0 ? owned : any;
    }

    static string? Title(IntPtr dpy, ulong w, ulong netName, ulong utf8)
    {
        if (XGetWindowProperty(dpy, w, netName, 0, 1024, false, utf8, out _, out int fmt, out ulong n, out _, out var data) == 0 && data != IntPtr.Zero)
        {
            try { if (fmt == 8 && n > 0) return Marshal.PtrToStringUTF8(data, (int)n); }
            finally { XFree(data); }
        }
        if (XFetchName(dpy, w, out var name) != 0 && name != IntPtr.Zero)
        {
            try { return Marshal.PtrToStringUTF8(name); }   // Latin-1 really; the titles are ASCII
            finally { XFree(name); }
        }
        return null;
    }

    static ulong? Cardinal(IntPtr dpy, ulong w, ulong atom)
    {
        if (XGetWindowProperty(dpy, w, atom, 0, 1, false, 6 /* XA_CARDINAL */, out _, out int fmt, out ulong n, out _, out var data) != 0 || data == IntPtr.Zero) return null;
        try { return fmt == 32 && n > 0 ? (ulong)Marshal.ReadInt64(data) : null; }   // format 32 = C longs
        finally { XFree(data); }
    }

    /// <summary>XImage (ZPixmap, 24/32 bits per pixel, any channel masks) to RGB.</summary>
    static byte[]? ToRgb(IntPtr img, out int w, out int h, out string? err)
    {
        w = Marshal.ReadInt32(img, 0);
        h = Marshal.ReadInt32(img, 4);
        var data = Marshal.ReadIntPtr(img, 16);
        int byteOrder = Marshal.ReadInt32(img, 24), bpl = Marshal.ReadInt32(img, 44), bpp = Marshal.ReadInt32(img, 48);
        ulong rm = (ulong)Marshal.ReadInt64(img, 56), gm = (ulong)Marshal.ReadInt64(img, 64), bm = (ulong)Marshal.ReadInt64(img, 72);
        err = null;
        if (bpp is not (24 or 32) || rm == 0 || gm == 0 || bm == 0) { err = $"unsupported X image format ({bpp} bits per pixel)"; return null; }
        var src = new byte[bpl * h];
        Marshal.Copy(data, src, 0, src.Length);
        static (int Shift, double Scale) Ch(ulong m)
        {
            int s = System.Numerics.BitOperations.TrailingZeroCount(m);
            return (s, 255.0 / (m >> s));
        }
        var (rs, rk) = Ch(rm); var (gs, gk) = Ch(gm); var (bs, bk) = Ch(bm);
        int step = bpp / 8;
        var rgb = new byte[w * h * 3];
        for (int y = 0, j = 0; y < h; y++)
            for (int x = 0; x < w; x++, j += 3)
            {
                int o = y * bpl + x * step;
                ulong px = byteOrder == 0   // LSBFirst
                    ? src[o] | (ulong)src[o + 1] << 8 | (ulong)src[o + 2] << 16 | (step == 4 ? (ulong)src[o + 3] << 24 : 0)
                    : step == 4 ? (ulong)src[o] << 24 | (ulong)src[o + 1] << 16 | (ulong)src[o + 2] << 8 | src[o + 3]
                                : (ulong)src[o] << 16 | (ulong)src[o + 1] << 8 | src[o + 2];
                rgb[j] = (byte)Math.Round(((px & rm) >> rs) * rk);
                rgb[j + 1] = (byte)Math.Round(((px & gm) >> gs) * gk);
                rgb[j + 2] = (byte)Math.Round(((px & bm) >> bs) * bk);
            }
        return rgb;
    }

    [DllImport(Lib)] static extern IntPtr XOpenDisplay(IntPtr name);
    [DllImport(Lib)] static extern int XCloseDisplay(IntPtr dpy);
    [DllImport(Lib)] static extern IntPtr XSetErrorHandler(ErrorHandler handler);
    [DllImport(Lib)] static extern ulong XDefaultRootWindow(IntPtr dpy);
    [DllImport(Lib)] static extern int XQueryTree(IntPtr dpy, ulong w, out ulong root, out ulong parent, out IntPtr children, out uint n);
    [DllImport(Lib)] static extern int XFree(IntPtr p);
    [DllImport(Lib)] static extern int XGetWindowAttributes(IntPtr dpy, ulong w, IntPtr attrs);
    [DllImport(Lib)] static extern ulong XInternAtom(IntPtr dpy, string name, bool onlyIfExists);
    [DllImport(Lib)] static extern int XFetchName(IntPtr dpy, ulong w, out IntPtr name);
    [DllImport(Lib)] static extern int XGetWindowProperty(IntPtr dpy, ulong w, ulong prop, long offset, long length, bool delete, ulong reqType,
        out ulong actualType, out int actualFormat, out ulong nItems, out ulong bytesAfter, out IntPtr data);
    [DllImport(Lib)] static extern IntPtr XGetImage(IntPtr dpy, ulong d, int x, int y, uint w, uint h, ulong planeMask, int format);
}

// ============================================================================================
// macOS: CGWindowListCopyWindowInfo (via osascript JXA) + screencapture
// ============================================================================================
static class MacShot
{
    // kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID.
    const string ListScript =
        "ObjC.import('CoreGraphics');" +
        "var a = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0))) || [];" +
        "JSON.stringify(a.map(function (w) { return { id: w.kCGWindowNumber, pid: w.kCGWindowOwnerPID, " +
        "name: w.kCGWindowName || '', layer: w.kCGWindowLayer, owner: w.kCGWindowOwnerName || '' }; }))";

    public static CaptureResult Capture(string title, Func<IReadOnlyList<int>> pids)
    {
        string? listError = null;
        var id = ShotCapture.Retry<long>(() =>
        {
            var r = Process.RunAndCaptureText("osascript", ["-l", "JavaScript", "-e", ListScript]);
            if (r.ExitStatus.ExitCode != 0) { listError = r.StandardError.Trim(); return null; }
            var list = (JsonNode.Parse(r.StandardOutput) as JsonArray ?? new()).OfType<JsonObject>()
                .Where(w => (w["layer"]?.GetValue<long>() ?? 0) == 0).ToList();
            var mine = pids();
            bool Owned(JsonObject w) => mine.Contains((int)(w["pid"]?.GetValue<long>() ?? -1));
            string Name(JsonObject w) => w["name"]?.GetValue<string>() ?? "";
            // Without the Screen Recording permission the names of other apps' windows are hidden,
            // so an owned window without a name counts as well.
            var pick = list.FirstOrDefault(w => Owned(w) && Name(w) == title)
                       ?? list.FirstOrDefault(w => Owned(w) && Name(w) == "")
                       ?? list.FirstOrDefault(w => Name(w) == title);
            return pick?["id"]?.GetValue<long>();
        });
        if (id == null) return new("no-window", $"no on-screen window titled \"{title}\"" + (listError != null ? $" (window list: {listError})" : ""));

        var file = Path.Combine(Paths.Tmp, $"shot-{Environment.ProcessId}-{Guid.NewGuid():N}.png");
        try
        {
            var r = Process.RunAndCaptureText("screencapture", ["-x", "-o", $"-l{id}", file]);
            var err = (r.StandardError + r.StandardOutput).Trim();
            if (err.Contains("could not create image", StringComparison.OrdinalIgnoreCase))
                return new("capture-failed", ShotCapture.MacPermissionHint, PermissionDenied: true);
            if (r.ExitStatus.ExitCode != 0 || !File.Exists(file) || new FileInfo(file).Length == 0)
                return new("capture-failed", $"screencapture exited {r.ExitStatus.ExitCode}: {err}");
            return new("ok", null, Png: File.ReadAllBytes(file));
        }
        finally { try { File.Delete(file); } catch { } }
    }
}
