// ProcessRun.cs - starts one program and measures it.
//
// What is measured, and how, on each OS:
//
//                 Windows                          Linux                         macOS
//   wall time     Stopwatch: start -> exit         same                          same
//   CPU time      Job Object accounting            wait4() rusage                wait4() rusage
//                 (whole process tree)             (child + reaped descendants)  (same)
//   peak memory   PeakWorkingSetSize, plus a       wait4() ru_maxrss (*)         wait4() ru_maxrss
//                 sampled sum over the job's
//                 processes for launcher trees
//   private mem   Job PeakProcessMemoryUsed        -                             -
//   I/O bytes     Job IO_COUNTERS (all I/O,        /proc/<pid>/io rchar/wchar    proc_pid_rusage diskio
//                 includes pipes/stdout)           (read on the zombie)          (physical disk only)
//
// On Unix the child is created with posix_spawn and reaped by us with waitid(WNOWAIT) and then
// wait4(), so the kernel hands us exact rusage numbers. (.NET's Process class reaps its own
// children, which would hide them; .NET only reaps the PIDs it started itself.)
//
// (*) Linux: glibc's posix_spawn shares the harness's address space until execve(), and execve()
// folds that address space's RSS high-water mark into the child's ru_maxrss, so the child would
// report the harness's peak (~150 MB). On Linux the program is therefore forked by a tiny C
// helper (tools/bench/native/spawn.c, compiled on first use with cc/gcc/clang) that measures it
// and writes the numbers to a file. Without a C compiler peak memory is left empty on Linux.
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

namespace Bench;

sealed class ProcSpec
{
    public required string File;
    public List<string> Args = new();
    public required string Cwd;
    public required Dictionary<string, string> Env;
    public TimeSpan Timeout = TimeSpan.FromMinutes(5);
    /// <summary>`bench shots`: read stdout while the program runs, so RunningProcess.StdoutBytes
    /// can tell when the output has been written (Windows; on Unix stdout is a file anyway).</summary>
    public bool StreamStdout;
    /// <summary>Windows: start the program on the harness's private desktop instead of the
    /// interactive one (task.json "windows_desktop": "private"; see Runner.UsesPrivateDesktop).</summary>
    public bool PrivateDesktop;
    /// <summary>What the notice on the private desktop says is running (language, variant, task).</summary>
    public string PrivateDesktopLabel = "";
}

sealed class Measured
{
    public int ExitCode = -1;
    public bool TimedOut;
    public string? StartError;
    public byte[] Stdout = Array.Empty<byte>();
    public byte[] Stderr = Array.Empty<byte>();
    public double WallMs;
    public double? UserMs, SysMs;
    public double? PeakRssKb, PeakPrivateKb;
    public double? IoReadBytes, IoWriteBytes;
    public int? Processes;

    public string StdoutText => Encoding.UTF8.GetString(Stdout);
    public string StderrText => Encoding.UTF8.GetString(Stderr);
    public double? CpuMs => UserMs.HasValue && SysMs.HasValue ? UserMs + SysMs : null;
}

/// <summary>Passed to the "while running" callback of server tasks.</summary>
sealed class RunningProcess
{
    public int Pid;
    public Stopwatch Clock = new();
    public Func<bool> HasExited = () => false;
    public Action Kill = () => { };
    /// <summary>Set by the driver when the process had to be killed (e.g. ignored /shutdown).</summary>
    public bool Killed;
    /// <summary>Bytes the program has written to stdout so far (Windows: needs ProcSpec.StreamStdout).</summary>
    public Func<long> StdoutBytes = () => 0;
    /// <summary>The process and its descendants that are still running (Windows: the Job Object's
    /// processes; Linux/macOS: the process group the program was started in).</summary>
    public Func<IReadOnlyList<int>> Pids = () => [];
}

static class ProcessRun
{
    /// <summary>Runs a program to completion. If <paramref name="whileRunning"/> is given it is
    /// called once the process has started (used by the HTTP task to drive load); the process is
    /// then expected to exit by itself.</summary>
    public static Measured Run(ProcSpec spec, Action<RunningProcess>? whileRunning = null)
    {
        try
        {
            return OperatingSystem.IsWindows() ? WindowsRun.Run(spec, whileRunning) : UnixRun.Run(spec, whileRunning);
        }
        catch (Exception e)
        {
            return new Measured { StartError = e.Message };
        }
    }

    /// <summary>Plain run without measurement, used for builds. Returns exit code, output, wall ms.</summary>
    public static (int Code, string Output, double Ms, bool TimedOut) Simple(string file, IEnumerable<string> args, string cwd,
        Dictionary<string, string> env, TimeSpan timeout)
    {
        var psi = new ProcessStartInfo(file, args)
        {
            WorkingDirectory = cwd, RedirectStandardOutput = true, RedirectStandardError = true,
            RedirectStandardInput = true, UseShellExecute = false, CreateNoWindow = true,
        };
        psi.Environment.Clear();
        foreach (var (k, v) in env) psi.Environment[k] = v;
        var sw = Stopwatch.StartNew();
        try
        {
            var res = Process.RunAndCaptureText(psi, timeout);
            return (res.ExitStatus.ExitCode, (res.StandardOutput + res.StandardError).Trim(), sw.Elapsed.TotalMilliseconds, res.ExitStatus.Canceled);
        }
        catch (Exception e)
        {
            return (-1, $"failed to start {file}: {e.Message}", sw.Elapsed.TotalMilliseconds, false);
        }
    }
}

// ============================================================================================
// Windows: Process + Job Object
// ============================================================================================
static class WindowsRun
{
    /// <summary>All logical CPUs except config/local.json "exclude_cpus"; null = no restriction.</summary>
    static readonly ulong? Affinity = ComputeAffinity();

    static ulong? ComputeAffinity()
    {
        var excluded = Config.ExcludedCpus();
        if (excluded.Count == 0) return null;
        int n = Math.Min(Environment.ProcessorCount, 64);
        ulong mask = n == 64 ? ulong.MaxValue : (1UL << n) - 1;
        foreach (var c in excluded) mask &= ~(1UL << c);
        if (mask == 0) return null;
        Log.Info($"measured programs avoid logical CPU(s) {string.Join(", ", excluded)} (config/local.json exclude_cpus)");
        return mask;
    }

    public static Measured Run(ProcSpec spec, Action<RunningProcess>? whileRunning)
    {
        var m = new Measured();
        var psi = new ProcessStartInfo(spec.File, spec.Args)
        {
            WorkingDirectory = spec.Cwd, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true,
            KillOnParentExit = true,
        };
        psi.Environment.Clear();
        foreach (var (k, v) in spec.Env) psi.Environment[k] = v;

        IntPtr job = Native.CreateJobObjectW(IntPtr.Zero, null);
        var limits = new Native.JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
        limits.Basic.LimitFlags = Native.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if (Affinity is ulong aff)
        {
            limits.Basic.LimitFlags |= Native.JOB_OBJECT_LIMIT_AFFINITY;
            limits.Basic.Affinity = (UIntPtr)aff;
        }
        Native.SetInformationJobObject(job, Native.JobObjectExtendedLimitInformation, ref limits, Marshal.SizeOf(limits));
        bool switched = false;
        try
        {
            if (spec.PrivateDesktop) { PrivateDesktop.Enter(spec.PrivateDesktopLabel, spec.Timeout); switched = true; }
            var rp = new RunningProcess();
            rp.Clock.Start();
            Process p;
            Stream? stdout = null, stderr = null;   // set only for a private-desktop start
            if (spec.PrivateDesktop)
                // Started suspended and put in the job before its first instruction (no race).
                (p, stdout, stderr) = PrivateDesktop.Start(spec, job);
            else
            {
                p = Process.Start(psi)!;
                if (Affinity is ulong a0) try { p.ProcessorAffinity = (IntPtr)(long)a0; } catch { /* already exited */ }
                // A tiny race: a child the program starts in its first microseconds could escape the job.
                Native.AssignProcessToJobObject(job, p.Handle);
                p.StandardInput.Close();
            }
            using var _p = p;
            rp.Pid = p.Id;
            rp.HasExited = () => p.HasExited;
            rp.Kill = () => Native.TerminateJobObject(job, 1);
            Task<(byte[], byte[])> output;
            if (spec.StreamStdout)
            {
                var so = new MemoryStream();
                var se = new MemoryStream();
                long seen = 0;
                rp.StdoutBytes = () => Interlocked.Read(ref seen);
                var outStream = stdout ?? p.StandardOutput.BaseStream;
                var errStream = stderr ?? p.StandardError.BaseStream;
                var outTask = Task.Run(async () =>
                {
                    var buf = new byte[8192];
                    int n;
                    while ((n = await outStream.ReadAsync(buf)) > 0) { so.Write(buf, 0, n); Interlocked.Add(ref seen, n); }
                });
                var errTask = errStream.CopyToAsync(se);
                output = Task.WhenAll(outTask, errTask).ContinueWith(_ => (so.ToArray(), se.ToArray()));
            }
            else if (stdout != null && stderr != null)
            {
                var so = new MemoryStream();
                var se = new MemoryStream();
                output = Task.WhenAll(Task.Run(() => stdout.CopyTo(so)), Task.Run(() => stderr.CopyTo(se)))
                    .ContinueWith(_ => { stdout.Dispose(); stderr.Dispose(); return (so.ToArray(), se.ToArray()); });
            }
            else output = p.ReadAllBytesAsync();
            rp.Pids = () => JobPids(job);

            using var sampler = new TreeSampler(job);
            using var cts = new CancellationTokenSource(spec.Timeout);
            Task? driver = whileRunning == null ? null : Task.Run(() => whileRunning(rp));
            try { p.WaitForExitAsync(cts.Token).GetAwaiter().GetResult(); }
            catch (OperationCanceledException)
            {
                m.TimedOut = true;
                Native.TerminateJobObject(job, 1);
                p.WaitForExit(5000);
            }
            m.WallMs = rp.Clock.Elapsed.TotalMilliseconds;
            if (switched) PrivateDesktop.Leave();   // usually done here; retried below once the job is gone
            m.ExitCode = p.HasExited ? p.ExitCode : -1;
            sampler.Stop();

            if (Native.QueryInformationJobObject(job, Native.JobObjectBasicAndIoAccountingInformation, out Native.JOBOBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION acct, Marshal.SizeOf<Native.JOBOBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION>(), IntPtr.Zero))
            {
                m.UserMs = acct.Basic.TotalUserTime / 10000.0;
                m.SysMs = acct.Basic.TotalKernelTime / 10000.0;
                m.IoReadBytes = acct.Io.ReadTransferCount;
                m.IoWriteBytes = acct.Io.WriteTransferCount;
                m.Processes = (int)acct.Basic.TotalProcesses;
            }
            if (Native.QueryInformationJobObject(job, Native.JobObjectExtendedLimitInformation, out Native.JOBOBJECT_EXTENDED_LIMIT_INFORMATION ext, Marshal.SizeOf<Native.JOBOBJECT_EXTENDED_LIMIT_INFORMATION>(), IntPtr.Zero))
                m.PeakPrivateKb = (double)(ulong)ext.PeakProcessMemoryUsed / 1024.0;

            var pmc = new Native.PROCESS_MEMORY_COUNTERS { cb = (uint)Marshal.SizeOf<Native.PROCESS_MEMORY_COUNTERS>() };
            double mainPeak = Native.GetProcessMemoryInfo(p.Handle, ref pmc, (int)pmc.cb) ? (ulong)pmc.PeakWorkingSetSize / 1024.0 : 0;
            m.PeakRssKb = Math.Max(mainPeak, sampler.PeakKb);

            try
            {
                var (o, e) = output.WaitAsync(TimeSpan.FromSeconds(10)).GetAwaiter().GetResult();
                m.Stdout = o; m.Stderr = e;
            }
            catch (TimeoutException) { m.Stderr = Encoding.UTF8.GetBytes("(output not closed: a child process kept the pipe open)"); }
            driver?.Wait(TimeSpan.FromSeconds(30));
            return m;
        }
        finally
        {
            Native.CloseHandle(job);   // kills what is left of the program (Electron's helpers, ...)
            if (switched) PrivateDesktop.Leave();
        }
    }

    /// <summary>Starts a program on a desktop of the harness's own (CreateDesktop + STARTUPINFO
    /// lpDesktop), for GUI tasks that must not be measured with the interactive desktop's listeners
    /// attached. Out-of-context WinEvent hooks are per desktop: on this machine Stardock Start11
    /// (Start10_64.dll in explorer.exe) registers EVENT_OBJECT_CREATE for every process, and each
    /// LB_ADDSTRING raises one, so 100,000 list items took 6-8 s on the interactive desktop and
    /// about 1 s here. The desktop is created once per harness process.
    ///
    /// The desktop is made the input desktop (SwitchDesktop) for the length of each run, so the
    /// screen shows it while the program runs and the user's desktop comes back when it exits. A
    /// desktop that is not the input one is not composited, and there GetDC(NULL)/ReleaseDC cost
    /// about twice as much: Tk takes a screen DC for every list item it measures, so a hidden
    /// desktop made tkinter's 100,000-item insert about 2x slower (3.5-5.5 s against 1.2-1.3 s
    /// switched in). If the switch fails (locked screen, UAC prompt) the run fails instead of
    /// being measured hidden. If the harness dies while switched, Ctrl+Alt+Del then Cancel
    /// returns to the normal desktop.
    /// .NET's Process cannot choose a desktop, so this calls CreateProcessW itself; the command
    /// line, inherited handles and environment are built the way Process.Start builds them.</summary>
    static class PrivateDesktop
    {
        static readonly Lazy<string> Name = new(() =>
        {
            var name = $"bench-{Environment.ProcessId}";
            var h = CreateDesktopW(name, IntPtr.Zero, IntPtr.Zero, 0, GENERIC_ALL, IntPtr.Zero);
            if (h == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), $"CreateDesktop({name})");
            _handle = h;
            // The handle stays open for the harness's lifetime: the desktop goes away with it.
            Log.Info($"GUI tasks with \"windows_desktop\": \"private\" run on desktop {name}, away from the interactive desktop's event hooks (the screen shows it while they run)");
            return name;
        });

        static IntPtr _handle;
        static Semaphore? _screen;
        static volatile bool _shown;

        /// <summary>Shows the harness's desktop. Throws (the run fails) unless the screen is on the
        /// user's "Default" desktop. One harness at a time: other harness copies (other agents) wait
        /// on a machine-wide lock, so none of them can record another harness's desktop as the one
        /// to return to. That happened once: a harness's desktop was destroyed while on screen and
        /// Windows fell back to a blank Chromium sandbox desktop.</summary>
        public static void Enter(string label, TimeSpan limit)
        {
            _ = Name.Value;
            Notice.Show(_handle, label, limit);
            _screen ??= new Semaphore(1, 1, @"Local\bench-private-desktop-screen");
            if (!_screen.WaitOne(TimeSpan.FromMinutes(10)))
                throw new InvalidOperationException("another harness kept the screen for 10 minutes (private desktop lock)");
            try
            {
                var input = InputDesktopName();
                if (input != "Default")
                    throw new InvalidOperationException($"the screen is on desktop '{input ?? "?"}', not 'Default' (locked screen, UAC prompt?); not switching");
                if (!SwitchDesktop(_handle))
                    throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "SwitchDesktop to the private desktop");
                _shown = true;
            }
            catch
            {
                _screen.Release();
                throw;
            }
            Thread.Sleep(150);   // let DWM finish the switch before the clock starts
        }

        /// <summary>Puts the screen back on "Default" and checks that it is there. Safe to call
        /// more than once; on failure it stays pending, and the next call (after the job's leftover
        /// processes are killed, at Ctrl+C, at exit) tries again.</summary>
        public static void Leave()
        {
            if (!_shown) return;
            lock (Name)
            {
                if (!_shown) return;
                for (int attempt = 0; attempt < 40; attempt++)
                {
                    var def = OpenDesktopW("Default", 0, false, DESKTOP_SWITCHDESKTOP | DESKTOP_READOBJECTS);
                    if (def != IntPtr.Zero)
                    {
                        SwitchDesktop(def);
                        CloseDesktop(def);
                    }
                    if (InputDesktopName() == "Default")
                    {
                        _shown = false;
                        _screen?.Release();
                        return;
                    }
                    Thread.Sleep(50);
                }
                Log.Error($"could not put the screen back on the Default desktop (input desktop: '{InputDesktopName() ?? "?"}'); press Ctrl+Alt+Del, then Cancel");
            }
        }

        /// <summary>A plain full-screen window at the bottom of the private desktop's z-order, so the
        /// owner can see what took the screen and how to get it back. It never takes focus or input
        /// (WS_EX_NOACTIVATE, WS_DISABLED) and is created before the program starts, so the program's
        /// own window is above it. It stays on the private desktop between runs (only seen while that
        /// desktop is on screen); each Show replaces its text. It runs on a thread of its own that is attached to the private
        /// desktop (SetThreadDesktop needs a thread with no windows yet).</summary>
        static class Notice
        {
            static Thread? _thread;
            static IntPtr _hwnd;
            static string _text = "";
            static WndProc? _proc;                       // kept alive: the window class holds a pointer to it
            static readonly ManualResetEventSlim _ready = new();

            public static void Show(IntPtr desktop, string label, TimeSpan limit)
            {
                _text = "TestBed benchmark is using the screen\n\n" + label +
                        $"\n\nThe normal desktop comes back when this program exits (at most {limit.TotalSeconds:0} s)." +
                        "\nTo go back now: Ctrl+Alt+Del, then Cancel.";
                if (_thread != null) { if (_hwnd != IntPtr.Zero) InvalidateRect(_hwnd, IntPtr.Zero, true); return; }
                _ready.Reset();
                _thread = new Thread(() => Loop(desktop)) { IsBackground = true, Name = "private-desktop notice" };
                _thread.Start();
                _ready.Wait(TimeSpan.FromSeconds(2));
            }

            static void Loop(IntPtr desktop)
            {
                try
                {
                    if (!SetThreadDesktop(desktop)) return;
                    _proc = (h, msg, w, l) =>
                    {
                        if (msg == WM_PAINT)
                        {
                            var ps = new byte[72];
                            var dc = BeginPaint(h, ps);
                            GetClientRect(h, out var rc);
                            var brush = CreateSolidBrush(0x00302010);
                            FillRect(dc, ref rc, brush);
                            DeleteObject(brush);
                            SetTextColor(dc, 0x00F0F0F0);
                            SetBkMode(dc, 1);
                            var font = CreateFontW(-28, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, "Segoe UI");
                            var old = SelectObject(dc, font);
                            var box = new RECT { Left = rc.Left + 60, Top = rc.Top + 60, Right = rc.Right - 60, Bottom = rc.Bottom - 60 };
                            DrawTextW(dc, _text, -1, ref box, 0x10 /* DT_WORDBREAK */);
                            SelectObject(dc, old);
                            DeleteObject(font);
                            EndPaint(h, ps);
                            return IntPtr.Zero;
                        }
                        return DefWindowProcW(h, msg, w, l);
                    };
                    var wc = new WNDCLASSW { lpfnWndProc = Marshal.GetFunctionPointerForDelegate(_proc), hInstance = GetModuleHandleW(null), lpszClassName = "BenchPrivateDesktopNotice" };
                    RegisterClassW(ref wc);
                    int w = GetSystemMetrics(78), hgt = GetSystemMetrics(79), x = GetSystemMetrics(76), y = GetSystemMetrics(77);   // virtual screen
                    _hwnd = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, wc.lpszClassName, "bench", WS_POPUP | WS_VISIBLE | WS_DISABLED,
                        x, y, w, hgt, IntPtr.Zero, IntPtr.Zero, wc.hInstance, IntPtr.Zero);
                    if (_hwnd != IntPtr.Zero) SetWindowPos(_hwnd, (IntPtr)1 /* HWND_BOTTOM */, 0, 0, 0, 0, 0x0013 /* NOSIZE|NOMOVE|NOACTIVATE */);
                }
                finally { _ready.Set(); }
                if (_hwnd == IntPtr.Zero) return;
                var m = new byte[64];
                while (GetMessageW(m, IntPtr.Zero, 0, 0) > 0) DispatchMessageW(m);
            }

            delegate IntPtr WndProc(IntPtr h, uint msg, IntPtr w, IntPtr l);
            [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
            struct WNDCLASSW
            {
                public uint style; public IntPtr lpfnWndProc; public int cbClsExtra, cbWndExtra;
                public IntPtr hInstance, hIcon, hCursor, hbrBackground; public string? lpszMenuName; public string lpszClassName;
            }
            [StructLayout(LayoutKind.Sequential)] struct RECT { public int Left, Top, Right, Bottom; }
            const uint WM_PAINT = 0x000F, WS_POPUP = 0x80000000, WS_VISIBLE = 0x10000000, WS_DISABLED = 0x08000000,
                       WS_EX_NOACTIVATE = 0x08000000, WS_EX_TOOLWINDOW = 0x00000080;
            [DllImport("user32.dll", SetLastError = true)] static extern bool SetThreadDesktop(IntPtr desktop);
            [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern ushort RegisterClassW(ref WNDCLASSW wc);
            [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
            static extern IntPtr CreateWindowExW(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
            [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr DefWindowProcW(IntPtr h, uint msg, IntPtr w, IntPtr l);
            [DllImport("user32.dll")] static extern int GetMessageW(byte[] msg, IntPtr h, uint min, uint max);
            [DllImport("user32.dll")] static extern IntPtr DispatchMessageW(byte[] msg);
            [DllImport("user32.dll")] static extern IntPtr BeginPaint(IntPtr h, byte[] ps);
            [DllImport("user32.dll")] static extern bool EndPaint(IntPtr h, byte[] ps);
            [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT rc);
            [DllImport("user32.dll")] static extern int FillRect(IntPtr dc, ref RECT rc, IntPtr brush);
            [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int DrawTextW(IntPtr dc, string text, int len, ref RECT rc, uint fmt);
            [DllImport("user32.dll")] static extern bool InvalidateRect(IntPtr h, IntPtr rc, bool erase);
            [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
            [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
            [DllImport("gdi32.dll")] static extern IntPtr CreateSolidBrush(uint color);
            [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
            [DllImport("gdi32.dll")] static extern uint SetTextColor(IntPtr dc, uint color);
            [DllImport("gdi32.dll")] static extern int SetBkMode(IntPtr dc, int mode);
            [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
            [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
            static extern IntPtr CreateFontW(int h, int w, int esc, int orient, int weight, uint italic, uint underline, uint strike, uint charset, uint outPrec, uint clipPrec, uint quality, uint pitch, string face);
            [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandleW(string? name);
        }

        /// <summary>The name of the desktop on screen, or null if it cannot be read (Winlogon, UAC).</summary>
        static string? InputDesktopName()
        {
            var h = OpenInputDesktop(0, false, DESKTOP_READOBJECTS);
            if (h == IntPtr.Zero) return null;
            try
            {
                var buf = new char[256];
                return GetUserObjectInformationW(h, UOI_NAME, buf, buf.Length * 2, out int len) ? new string(buf, 0, Math.Max(0, len / 2 - 1)) : null;
            }
            finally { CloseDesktop(h); }
        }

        static PrivateDesktop()
        {
            // Ctrl+C or exit while the private desktop is on screen: never let it be destroyed while shown.
            AppDomain.CurrentDomain.ProcessExit += (_, _) => Leave();
            Console.CancelKeyPress += (_, _) => Leave();
        }

        public static (Process, Stream, Stream) Start(ProcSpec spec, IntPtr job)
        {
            var desktop = Name.Value;
            using var stdin = new System.IO.Pipes.AnonymousPipeServerStream(System.IO.Pipes.PipeDirection.Out, HandleInheritability.Inheritable);
            var stdout = new System.IO.Pipes.AnonymousPipeServerStream(System.IO.Pipes.PipeDirection.In, HandleInheritability.Inheritable);
            var stderr = new System.IO.Pipes.AnonymousPipeServerStream(System.IO.Pipes.PipeDirection.In, HandleInheritability.Inheritable);
            var handles = new[] { stdin.ClientSafePipeHandle.DangerousGetHandle(), stdout.ClientSafePipeHandle.DangerousGetHandle(), stderr.ClientSafePipeHandle.DangerousGetHandle() };

            var cmd = new StringBuilder();
            cmd.Append('"').Append(spec.File.Trim().Trim('"')).Append('"');
            foreach (var a in spec.Args) { cmd.Append(' '); AppendArgument(cmd, a); }
            var env = new StringBuilder();
            foreach (var (k, v) in spec.Env.OrderBy(kv => kv.Key, StringComparer.OrdinalIgnoreCase)) env.Append(k).Append('=').Append(v).Append('\0');
            if (env.Length == 0) env.Append('\0');
            env.Append('\0');

            IntPtr cmdPtr = Marshal.StringToHGlobalUni(cmd.ToString()), envPtr = Marshal.StringToHGlobalUni(env.ToString()),
                deskPtr = Marshal.StringToHGlobalUni(desktop), handlesPtr = Marshal.AllocHGlobal(IntPtr.Size * handles.Length), attrs = IntPtr.Zero;
            try
            {
                Marshal.Copy(handles, 0, handlesPtr, handles.Length);
                IntPtr size = IntPtr.Zero;
                InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size);
                attrs = Marshal.AllocHGlobal(size);
                if (!InitializeProcThreadAttributeList(attrs, 1, 0, ref size)
                    || !UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, handlesPtr, IntPtr.Size * handles.Length, IntPtr.Zero, IntPtr.Zero))
                    throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "handle list for CreateProcess");

                var si = new STARTUPINFOEXW { lpAttributeList = attrs };
                si.StartupInfo.cb = (uint)Marshal.SizeOf<STARTUPINFOEXW>();
                si.StartupInfo.lpDesktop = deskPtr;
                si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
                (si.StartupInfo.hStdInput, si.StartupInfo.hStdOutput, si.StartupInfo.hStdError) = (handles[0], handles[1], handles[2]);
                const uint flags = CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT | EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW;
                if (!CreateProcessW(IntPtr.Zero, cmdPtr, IntPtr.Zero, IntPtr.Zero, true, flags, envPtr, spec.Cwd, ref si, out var pi))
                    throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), $"failed to start {spec.File}");
                try
                {
                    // The job carries the CPU affinity (exclude_cpus) and kill-on-close.
                    if (!Native.AssignProcessToJobObject(job, pi.hProcess))
                        throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(), "AssignProcessToJobObject");
                    var p = Process.GetProcessById((int)pi.dwProcessId);
                    _ = p.Handle;   // open it while the process is suspended, so ExitCode stays readable
                    ResumeThread(pi.hThread);
                    stdout.DisposeLocalCopyOfClientHandle();
                    stderr.DisposeLocalCopyOfClientHandle();
                    stdin.DisposeLocalCopyOfClientHandle();   // and `using` closes our end: the program reads EOF
                    return (p, stdout, stderr);
                }
                catch
                {
                    TerminateProcess(pi.hProcess, 1);
                    throw;
                }
                finally
                {
                    Native.CloseHandle(pi.hThread);
                    Native.CloseHandle(pi.hProcess);
                }
            }
            catch
            {
                stdout.Dispose();
                stderr.Dispose();
                throw;
            }
            finally
            {
                if (attrs != IntPtr.Zero) { DeleteProcThreadAttributeList(attrs); Marshal.FreeHGlobal(attrs); }
                Marshal.FreeHGlobal(handlesPtr); Marshal.FreeHGlobal(cmdPtr); Marshal.FreeHGlobal(envPtr); Marshal.FreeHGlobal(deskPtr);
            }
        }

        /// <summary>The CommandLineToArgvW quoting rules (the same as .NET's ArgumentList).</summary>
        static void AppendArgument(StringBuilder sb, string arg)
        {
            if (arg.Length > 0 && arg.IndexOfAny([' ', '\t', '\n', '\v', '"']) < 0) { sb.Append(arg); return; }
            sb.Append('"');
            for (int i = 0; i < arg.Length; i++)
            {
                int slashes = 0;
                while (i < arg.Length && arg[i] == '\\') { slashes++; i++; }
                if (i == arg.Length) { sb.Append('\\', slashes * 2); break; }
                if (arg[i] == '"') sb.Append('\\', slashes * 2 + 1).Append('"');
                else sb.Append('\\', slashes).Append(arg[i]);
            }
            sb.Append('"');
        }

        const uint GENERIC_ALL = 0x10000000, DESKTOP_SWITCHDESKTOP = 0x0100, DESKTOP_READOBJECTS = 0x0001;
        const int UOI_NAME = 2;
        const uint STARTF_USESTDHANDLES = 0x100;
        const uint CREATE_SUSPENDED = 0x4, CREATE_UNICODE_ENVIRONMENT = 0x400, EXTENDED_STARTUPINFO_PRESENT = 0x80000, CREATE_NO_WINDOW = 0x08000000;
        static readonly IntPtr PROC_THREAD_ATTRIBUTE_HANDLE_LIST = 0x20002;

        [StructLayout(LayoutKind.Sequential)]
        struct STARTUPINFOW
        {
            public uint cb;
            public IntPtr lpReserved, lpDesktop, lpTitle;
            public uint dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
            public ushort wShowWindow, cbReserved2;
            public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct STARTUPINFOEXW
        {
            public STARTUPINFOW StartupInfo;
            public IntPtr lpAttributeList;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct PROCESS_INFORMATION
        {
            public IntPtr hProcess, hThread;
            public uint dwProcessId, dwThreadId;
        }

        [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr CreateDesktopW(string name, IntPtr device, IntPtr devmode, uint flags, uint access, IntPtr sa);
        [DllImport("user32.dll", SetLastError = true)]
        static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
        [DllImport("user32.dll", SetLastError = true)]
        static extern bool SwitchDesktop(IntPtr desktop);
        [DllImport("user32.dll")]
        static extern bool CloseDesktop(IntPtr desktop);
        [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr OpenDesktopW(string name, uint flags, bool inherit, uint access);
        [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool GetUserObjectInformationW(IntPtr obj, int index, [Out] char[] info, int length, out int needed);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool CreateProcessW(IntPtr app, IntPtr cmdLine, IntPtr pa, IntPtr ta, bool inherit, uint flags,
            IntPtr env, string cwd, ref STARTUPINFOEXW si, out PROCESS_INFORMATION pi);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attr, IntPtr value, IntPtr size, IntPtr prev, IntPtr retSize);
        [DllImport("kernel32.dll")]
        static extern void DeleteProcThreadAttributeList(IntPtr list);
        [DllImport("kernel32.dll")]
        static extern uint ResumeThread(IntPtr thread);
        [DllImport("kernel32.dll")]
        static extern bool TerminateProcess(IntPtr process, uint code);
    }

    /// <summary>The ids of the processes currently in the job.</summary>
    static List<int> JobPids(IntPtr job)
    {
        var buf = Marshal.AllocHGlobal(8 + 8 * 256);
        try
        {
            if (!Native.QueryInformationJobObject(job, Native.JobObjectBasicProcessIdList, buf, 8 + 8 * 256, IntPtr.Zero)) return [];
            int n = Marshal.ReadInt32(buf, 4);
            return Enumerable.Range(0, n).Select(i => (int)Marshal.ReadIntPtr(buf, 8 + i * IntPtr.Size)).ToList();
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    /// <summary>When a launcher starts helper processes (e.g. Rscript -> Rterm), the main
    /// process's own peak working set misses them. This samples the total working set of
    /// every process in the job every 10 ms, but only while the job has more than one process.</summary>
    sealed class TreeSampler : IDisposable
    {
        readonly IntPtr _job;
        readonly Thread _thread;
        volatile bool _stop;
        public double PeakKb;

        public TreeSampler(IntPtr job)
        {
            _job = job;
            _thread = new Thread(Loop) { IsBackground = true, Priority = ThreadPriority.AboveNormal };
            _thread.Start();
        }

        void Loop()
        {
            var buf = Marshal.AllocHGlobal(8 + 8 * 256);
            try
            {
                while (!_stop)
                {
                    if (Native.QueryInformationJobObject(_job, Native.JobObjectBasicAccountingInformation, out Native.JOBOBJECT_BASIC_ACCOUNTING_INFORMATION b, Marshal.SizeOf<Native.JOBOBJECT_BASIC_ACCOUNTING_INFORMATION>(), IntPtr.Zero)
                        && b.ActiveProcesses > 1
                        && Native.QueryInformationJobObject(_job, Native.JobObjectBasicProcessIdList, buf, 8 + 8 * 256, IntPtr.Zero))
                    {
                        int n = Marshal.ReadInt32(buf, 4);
                        double total = 0;
                        for (int i = 0; i < n; i++)
                        {
                            var pid = (uint)Marshal.ReadIntPtr(buf, 8 + i * IntPtr.Size);
                            var h = Native.OpenProcess(Native.PROCESS_QUERY_LIMITED_INFORMATION | Native.PROCESS_VM_READ, false, pid);
                            if (h == IntPtr.Zero) continue;
                            var pmc = new Native.PROCESS_MEMORY_COUNTERS { cb = (uint)Marshal.SizeOf<Native.PROCESS_MEMORY_COUNTERS>() };
                            if (Native.GetProcessMemoryInfo(h, ref pmc, (int)pmc.cb)) total += (ulong)pmc.WorkingSetSize / 1024.0;
                            Native.CloseHandle(h);
                        }
                        if (total > PeakKb) PeakKb = total;
                    }
                    Thread.Sleep(10);
                }
            }
            finally { Marshal.FreeHGlobal(buf); }
        }

        public void Stop() { _stop = true; _thread.Join(1000); }
        public void Dispose() => Stop();
    }

    static class Native
    {
        public const int JobObjectBasicAccountingInformation = 1;
        public const int JobObjectBasicProcessIdList = 3;
        public const int JobObjectBasicAndIoAccountingInformation = 8;
        public const int JobObjectExtendedLimitInformation = 9;
        public const uint JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x2000;
        public const uint JOB_OBJECT_LIMIT_AFFINITY = 0x10;
        public const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;
        public const uint PROCESS_VM_READ = 0x0010;

        [StructLayout(LayoutKind.Sequential)]
        public struct IO_COUNTERS
        {
            public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
            public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct JOBOBJECT_BASIC_ACCOUNTING_INFORMATION
        {
            public long TotalUserTime, TotalKernelTime, ThisPeriodTotalUserTime, ThisPeriodTotalKernelTime;
            public uint TotalPageFaultCount, TotalProcesses, ActiveProcesses, TotalTerminatedProcesses;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct JOBOBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION
        {
            public JOBOBJECT_BASIC_ACCOUNTING_INFORMATION Basic;
            public IO_COUNTERS Io;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct JOBOBJECT_BASIC_LIMIT_INFORMATION
        {
            public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass, SchedulingClass;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        {
            public JOBOBJECT_BASIC_LIMIT_INFORMATION Basic;
            public IO_COUNTERS Io;
            public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct PROCESS_MEMORY_COUNTERS
        {
            public uint cb, PageFaultCount;
            public UIntPtr PeakWorkingSetSize, WorkingSetSize, QuotaPeakPagedPoolUsage, QuotaPagedPoolUsage,
                QuotaPeakNonPagedPoolUsage, QuotaNonPagedPoolUsage, PagefileUsage, PeakPagefileUsage;
        }

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        public static extern IntPtr CreateJobObjectW(IntPtr attrs, string? name);
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool SetInformationJobObject(IntPtr job, int cls, ref JOBOBJECT_EXTENDED_LIMIT_INFORMATION info, int len);
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool QueryInformationJobObject(IntPtr job, int cls, out JOBOBJECT_BASIC_AND_IO_ACCOUNTING_INFORMATION info, int len, IntPtr ret);
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool QueryInformationJobObject(IntPtr job, int cls, out JOBOBJECT_BASIC_ACCOUNTING_INFORMATION info, int len, IntPtr ret);
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool QueryInformationJobObject(IntPtr job, int cls, out JOBOBJECT_EXTENDED_LIMIT_INFORMATION info, int len, IntPtr ret);
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool QueryInformationJobObject(IntPtr job, int cls, IntPtr buf, int len, IntPtr ret);
        [DllImport("kernel32.dll")]
        public static extern bool TerminateJobObject(IntPtr job, uint code);
        [DllImport("kernel32.dll")]
        public static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32.dll")]
        public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("kernel32.dll", EntryPoint = "K32GetProcessMemoryInfo")]
        public static extern bool GetProcessMemoryInfo(IntPtr process, ref PROCESS_MEMORY_COUNTERS counters, int cb);
    }
}

// ============================================================================================
// Linux / macOS: posix_spawn + waitid(WNOWAIT) + wait4
// ============================================================================================
static class UnixRun
{
    static readonly bool Mac = OperatingSystem.IsMacOS();
    static readonly Lazy<string?> Helper = new(BuildHelper);

    /// <summary>Compiles tools/bench/native/spawn.c once per source version (Linux only).</summary>
    static string? BuildHelper()
    {
        if (Mac) return null;
        var src = Path.Combine(Paths.Root, "tools", "bench", "native", "spawn.c");
        if (!File.Exists(src)) return null;
        var dir = Path.Combine(Paths.Build, "native");
        var exe = Path.Combine(dir, "spawn-" + Util.Sha256File(src)[..12]);
        if (File.Exists(exe)) return exe;
        Directory.CreateDirectory(dir);
        var env = Environment.GetEnvironmentVariables().Cast<System.Collections.DictionaryEntry>()
            .ToDictionary(e => (string)e.Key, e => (string?)e.Value ?? "");
        foreach (var cc in new[] { "cc", "gcc", "clang" })
        {
            var r = ProcessRun.Simple(cc, ["-O2", "-o", exe + ".tmp", src], dir, env, TimeSpan.FromMinutes(1));
            if (r.Code == 0 && File.Exists(exe + ".tmp")) { File.Move(exe + ".tmp", exe, true); return exe; }
        }
        Log.Warn("no C compiler found to build tools/bench/native/spawn.c: peak memory will not be recorded on Linux");
        return null;
    }

    static UnixRun()
    {
        NativeLibrary.SetDllImportResolver(typeof(UnixRun).Assembly, (name, asm, path) =>
        {
            if (name == "libc")
                return NativeLibrary.Load(Mac ? "/usr/lib/libSystem.B.dylib" : "libc.so.6");
            return IntPtr.Zero;
        });
    }

    public static Measured Run(ProcSpec spec, Action<RunningProcess>? whileRunning)
    {
        var m = new Measured();
        Directory.CreateDirectory(Paths.Tmp);
        var outFile = Path.Combine(Paths.Tmp, $"stdout-{Environment.ProcessId}-{Guid.NewGuid():N}.txt");
        var errFile = Path.Combine(Paths.Tmp, $"stderr-{Environment.ProcessId}-{Guid.NewGuid():N}.txt");

        // O_* flag values differ between Linux and macOS.
        int O_WRONLY = 1, O_CREAT = Mac ? 0x200 : 0x40, O_TRUNC = Mac ? 0x400 : 0x200;
        var fa = Marshal.AllocHGlobal(1024);
        var attr = Marshal.AllocHGlobal(1024);
        var strings = new List<IntPtr>();
        IntPtr Str(string s) { var p = Marshal.StringToCoTaskMemUTF8(s); strings.Add(p); return p; }
        try
        {
            Check(N.posix_spawn_file_actions_init(fa), "file_actions_init");
            Check(N.posix_spawn_file_actions_addopen(fa, 0, "/dev/null", 0, 0), "addopen stdin");
            Check(N.posix_spawn_file_actions_addopen(fa, 1, outFile, O_WRONLY | O_CREAT | O_TRUNC, 420), "addopen stdout");
            Check(N.posix_spawn_file_actions_addopen(fa, 2, errFile, O_WRONLY | O_CREAT | O_TRUNC, 420), "addopen stderr");
            Check(N.posix_spawn_file_actions_addchdir_np(fa, spec.Cwd), "addchdir");
            Check(N.posix_spawnattr_init(attr), "spawnattr_init");
            Check(N.posix_spawnattr_setflags(attr, 2 /* POSIX_SPAWN_SETPGROUP */), "setflags");
            Check(N.posix_spawnattr_setpgroup(attr, 0), "setpgroup");

            // On Linux the measured program is started by the helper (see the header comment).
            var helper = Helper.Value;
            var resFile = outFile + ".res";
            var cmd = helper == null
                ? new[] { spec.File }.Concat(spec.Args)
                : new[] { helper, "/dev/null", outFile, errFile, spec.Cwd, resFile, spec.File }.Concat(spec.Args);
            var argv = cmd.Select(Str).Append(IntPtr.Zero).ToArray();
            var envp = spec.Env.Select(kv => Str($"{kv.Key}={kv.Value}")).Append(IntPtr.Zero).ToArray();

            var rp = new RunningProcess();
            rp.Clock.Start();
            int rc = N.posix_spawnp(out int pid, helper ?? spec.File, fa, attr, argv, envp);
            if (rc != 0) { m.StartError = $"posix_spawn failed for {spec.File}: errno {rc}"; return m; }
            rp.Pid = pid;
            bool exited = false;
            rp.HasExited = () => Volatile.Read(ref exited);
            rp.Kill = () => N.kill(-pid, 9);
            rp.StdoutBytes = () => { try { return new FileInfo(outFile).Length; } catch { return 0; } };
            rp.Pids = () => GroupPids(pid);

            // Kill the whole process group on timeout.
            using var timer = new Timer(_ => { m.TimedOut = true; N.kill(-pid, 9); }, null, spec.Timeout, Timeout.InfiniteTimeSpan);
            Task? driver = whileRunning == null ? null : Task.Run(() => whileRunning(rp));

            // 1) wait for exit but leave the zombie so /proc/<pid>/io is still readable
            var info = Marshal.AllocHGlobal(256);
            try
            {
                int P_PID = 1, WEXITED = 4, WNOWAIT = Mac ? 0x20 : 0x01000000;
                while (N.waitid(P_PID, pid, info, WEXITED | WNOWAIT) != 0 && Marshal.GetLastPInvokeError() == 4 /*EINTR*/) { }
            }
            finally { Marshal.FreeHGlobal(info); }
            m.WallMs = rp.Clock.Elapsed.TotalMilliseconds;
            Volatile.Write(ref exited, true);

            if (!Mac) ReadProcIo(pid, m);
            else ReadMacRusage(pid, m);

            // 2) reap it and collect exact rusage (includes descendants it reaped)
            var ru = Marshal.AllocHGlobal(512);
            try
            {
                int status = 0;
                while (N.wait4(pid, out status, 0, ru) < 0 && Marshal.GetLastPInvokeError() == 4) { }
                m.ExitCode = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f);
                // struct rusage: two struct timeval (16 bytes each on 64-bit), then 14 longs.
                // tv_usec is a long on Linux but a 32-bit int (+ padding) on macOS; reading the low
                // 32 bits is correct for both on little-endian CPUs because tv_usec < 1,000,000.
                m.UserMs = Marshal.ReadInt64(ru, 0) * 1000.0 + Marshal.ReadInt32(ru, 8) / 1000.0;
                m.SysMs = Marshal.ReadInt64(ru, 16) * 1000.0 + Marshal.ReadInt32(ru, 24) / 1000.0;
                long maxrss = Marshal.ReadInt64(ru, 32);
                m.PeakRssKb = Mac ? maxrss / 1024.0 : maxrss;   // macOS reports bytes, Linux kilobytes
            }
            finally { Marshal.FreeHGlobal(ru); }

            if (helper != null)
            {
                // The helper's own numbers are replaced by the measured program's.
                m.PeakRssKb = null; m.IoReadBytes = m.IoWriteBytes = null;
                var res = File.Exists(resFile) ? File.ReadAllText(resFile).Trim().Split(' ') : [];
                File.Delete(resFile);
                if (res.Length >= 2 && res[0] == "execfail")
                    m.StartError = $"could not start {spec.File}: errno {res[1]}";
                else if (res.Length >= 8 && res[0] == "ok")
                {
                    var status = int.Parse(res[1]);
                    m.ExitCode = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f);
                    m.WallMs = long.Parse(res[2]) / 1e6;
                    m.UserMs = long.Parse(res[3]) / 1000.0;
                    m.SysMs = long.Parse(res[4]) / 1000.0;
                    m.PeakRssKb = long.Parse(res[5]);
                    if (long.Parse(res[6]) >= 0) m.IoReadBytes = long.Parse(res[6]);
                    if (long.Parse(res[7]) >= 0) m.IoWriteBytes = long.Parse(res[7]);
                }
                else if (!m.TimedOut && !rp.Killed)
                    m.StartError = $"spawn helper produced no result (exit {m.ExitCode})";
            }

            driver?.Wait(TimeSpan.FromSeconds(30));
            m.Stdout = File.Exists(outFile) ? File.ReadAllBytes(outFile) : Array.Empty<byte>();
            m.Stderr = File.Exists(errFile) ? File.ReadAllBytes(errFile) : Array.Empty<byte>();
            return m;
        }
        finally
        {
            N.posix_spawn_file_actions_destroy(fa);
            N.posix_spawnattr_destroy(attr);
            Marshal.FreeHGlobal(fa);
            Marshal.FreeHGlobal(attr);
            foreach (var s in strings) Marshal.FreeCoTaskMem(s);
            try { File.Delete(outFile); File.Delete(errFile); File.Delete(outFile + ".res"); } catch { }
        }
    }

    /// <summary>The processes in process group <paramref name="pgid"/> (the program and the children it
    /// started; the program runs in a new group led by the spawned process).</summary>
    static List<int> GroupPids(int pgid)
    {
        var list = new List<int>();
        try
        {
            if (!Mac)
            {
                foreach (var dir in Directory.EnumerateDirectories("/proc"))
                {
                    if (!int.TryParse(Path.GetFileName(dir), out var p)) continue;
                    try
                    {
                        // /proc/<pid>/stat: "pid (comm) state ppid pgrp ...": comm may contain spaces.
                        var st = File.ReadAllText(Path.Combine(dir, "stat"));
                        var f = st[(st.LastIndexOf(')') + 2)..].Split(' ');
                        if (f.Length > 2 && int.Parse(f[2]) == pgid) list.Add(p);
                    }
                    catch { /* exited meanwhile */ }
                }
            }
            else
            {
                var r = Process.RunAndCaptureText("ps", ["-A", "-o", "pid=,pgid="]);
                foreach (var line in r.StandardOutput.Split('\n', StringSplitOptions.RemoveEmptyEntries))
                {
                    var f = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                    if (f.Length == 2 && int.TryParse(f[0], out var p) && int.TryParse(f[1], out var g) && g == pgid) list.Add(p);
                }
            }
        }
        catch { }
        return list;
    }

    static void Check(int rc, string what)
    {
        if (rc != 0) throw new InvalidOperationException($"{what} failed (errno {rc})");
    }

    static void ReadProcIo(int pid, Measured m)
    {
        try
        {
            foreach (var line in File.ReadAllLines($"/proc/{pid}/io"))
            {
                if (line.StartsWith("rchar:")) m.IoReadBytes = double.Parse(line[6..].Trim());
                else if (line.StartsWith("wchar:")) m.IoWriteBytes = double.Parse(line[6..].Trim());
            }
        }
        catch { /* not available (e.g. restricted /proc) */ }
    }

    static void ReadMacRusage(int pid, Measured m)
    {
        // struct rusage_info_v2: uuid[16] then uint64 fields; diskio bytes read/written at 144/152.
        var buf = Marshal.AllocHGlobal(512);
        try
        {
            if (N.proc_pid_rusage(pid, 2, buf) == 0)
            {
                m.IoReadBytes = (ulong)Marshal.ReadInt64(buf, 144);
                m.IoWriteBytes = (ulong)Marshal.ReadInt64(buf, 152);
            }
        }
        catch { }
        finally { Marshal.FreeHGlobal(buf); }
    }

    static class N
    {
        [DllImport("libc", SetLastError = true)] public static extern int posix_spawnp(out int pid, string file, IntPtr fa, IntPtr attr, IntPtr[] argv, IntPtr[] envp);
        [DllImport("libc")] public static extern int posix_spawn_file_actions_init(IntPtr fa);
        [DllImport("libc")] public static extern int posix_spawn_file_actions_destroy(IntPtr fa);
        [DllImport("libc")] public static extern int posix_spawn_file_actions_addopen(IntPtr fa, int fd, string path, int oflag, int mode);
        [DllImport("libc")] public static extern int posix_spawn_file_actions_addchdir_np(IntPtr fa, string path);
        [DllImport("libc")] public static extern int posix_spawnattr_init(IntPtr attr);
        [DllImport("libc")] public static extern int posix_spawnattr_destroy(IntPtr attr);
        [DllImport("libc")] public static extern int posix_spawnattr_setflags(IntPtr attr, short flags);
        [DllImport("libc")] public static extern int posix_spawnattr_setpgroup(IntPtr attr, int pgroup);
        [DllImport("libc", SetLastError = true)] public static extern int waitid(int idtype, int id, IntPtr info, int options);
        [DllImport("libc", SetLastError = true)] public static extern int wait4(int pid, out int status, int options, IntPtr rusage);
        [DllImport("libc")] public static extern int kill(int pid, int sig);
        [DllImport("libc")] public static extern int proc_pid_rusage(int pid, int flavor, IntPtr buffer);
    }
}
