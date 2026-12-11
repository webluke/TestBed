# Task 13: `ui-window` (GUI start-up)

**Arguments:** none.

This measures what it costs to bring up a GUI: time to the first painted window, memory, and the size of
what you ship. It is the desktop counterpart of `hello`.

## Which toolkit

Use, in this order of preference:

1. A GUI toolkit that ships with the language's standard distribution, for example Java/Kotlin Swing, Python tkinter or R tcltk.
2. The platform's own toolkit as the language's SDK exposes it, for example C# / VB WinForms on Windows, or Swift / Objective-C AppKit on macOS.
3. The operating system's native windowing API, called directly with only what ships with the toolchain (headers, built-in FFI). For example C/C++/assembly with Win32 (`user32`/`gdi32`) on Windows, or Xlib on Linux. This is the same rule as sockets in the `http` task. Say so in the header comment.

No third-party GUI libraries (GTK, Qt, Avalonia, Fyne, egui, LÖVE, …). A language that can only use one of those
marks the task `unsupported` with the reason. A language whose option works on some operating systems only
lists them in `lang.json`:

```json
"ui-window": { "status": "implemented", "platforms": ["windows", "darwin"], "reason": "WinForms on Windows, AppKit on macOS; nothing in the standard library on Linux" }
```

Record which option you used (1, 2 or 3) in the language README. It feeds the capability score.

## What to do

1. Create a top-level window titled `Bench`, with an inner size of about 480×320.
2. Put a text label `Hello, World!` and a push button `Quit` in it. Any layout is fine.
3. Show the window and **wait until it has actually been painted once**, using the toolkit's own signal:
   - Win32: after `UpdateWindow` returns (WM_PAINT handled);
   - WinForms: the `Shown` event, then `Application.DoEvents`/`Refresh`;
   - Swing: `invokeLater` after `setVisible(true)` + `paintImmediately`;
   - tkinter: `update()` followed by `after_idle`;
   - AppKit: `display` + `displayIfNeeded`, or the first `drawRect:`;
   - Xlib: the first `Expose` event.
4. Read the window title, the label text and the button text **back from the widgets**, not from your own variables, and print them.
5. Close the window, release the toolkit and exit with status 0. Do not wait for user input.

## Output

```
window=Bench
label=Hello, World!
button=Quit
```

The harness runs GUI tasks only where a desktop session exists. On Linux that means `DISPLAY` or `WAYLAND_DISPLAY` is set (WSLg sets it); `BENCH_GUI=0` skips them. The window appearing briefly on screen is expected.

## Screenshot hold (all GUI tasks)

This applies to every GUI task (`ui-window`, `ui-list`, `biz-desktop`, `photo-edit`). The report
shows a screenshot of each language's window, because toolkits look very different. `bench shots`
takes them. Measured runs never set this variable.

If the environment variable `BENCH_HOLD_MS` is set to a number, then after printing the output:

1. Flush standard output (the harness waits for it).
2. Keep the window open, **with the toolkit's event loop running**, for that many milliseconds. Use
   a toolkit timer, not a sleep, so the window keeps repainting.
3. Close and exit as usual.

When it is unset or empty, nothing changes. Keep this to a few lines at the end of the program,
with a comment that it exists only for screenshots.
