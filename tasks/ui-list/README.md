# Task 14: `ui-list` (a GUI list with 100,000 items)

> **Screenshots:** honour `BENCH_HOLD_MS` as described in [`ui-window`](../ui-window/README.md#screenshot-hold-all-gui-tasks).

**Arguments:** `list-path`. The list is `data/list-small.txt` (1,000 lines) or `data/list-default.txt` (100,000 lines).
Each line looks like `Item 000001 bravo-kilo 4711` and is ASCII.

Long lists are where GUI toolkits differ most: insertion cost, memory per row, and whether the
control virtualises. Use the same toolkit and rules as [`ui-window`](../ui-window/README.md).

## What to do

1. Create a window titled `Bench List`, about 480×640, containing the toolkit's **standard list control**: Swing `JList`, tkinter `Listbox`, WinForms `ListBox`, Win32 `LISTBOX`, AppKit `NSTableView`, R tcltk `listbox`, …
2. Read the file and put **all** N lines into the control as items, in file order. Use the toolkit's normal way of adding items in bulk (`AddRange`, `ListModel`, `insert(END, *items)`, `LB_ADDSTRING` in a loop with redraw off, an `NSTableView` data source, …).
   - A data-source or virtual mode is allowed where it is **the toolkit's standard way** to show a long list (AppKit `NSTableView`, Win32 `LBS_NODATA`).
   - Don't write a custom virtualised widget.
3. Select the item at index `N / 2` (0-based, integer division) and scroll it into view.
4. Show the window and wait until it has been painted, as in `ui-window`.
5. Read back from the control: the item count, the text of item 0, the text of item N−1, and the text of the selected item.
6. Close the window and exit with status 0.

## Output

```
items=<item count reported by the control>
first=<text of item 0>
last=<text of item N-1>
selected=<text of the selected item>
```

## Note on Windows: the harness uses a private desktop

On Windows the harness runs this task on a desktop of its own
(`"windows_desktop": "private"` in `task.json`; `PrivateDesktop` in `tools/bench/lib/ProcessRun.cs`).
For each run it switches the screen to that desktop (`SwitchDesktop`), starts the program there, and switches
back as soon as the program exits. The screen goes blank for the length of each `ui-list` run; that is expected.
It only switches when the screen is on the `Default` desktop, it always switches back to `Default` and checks
that the screen is there, and harness copies on the same machine take turns (a machine-wide lock), so one
harness never returns the screen to another harness's desktop. If the harness is killed in the middle of a run
and the screen stays blank, press Ctrl+Alt+Del, then Cancel.

Why: every `LB_ADDSTRING` raises one `EVENT_OBJECT_CREATE` (`NotifyWinEvent`). On the reference machine,
Stardock Start11 (`Start10_64.dll`, injected into `explorer.exe`) registers an out-of-context hook for that
event in every process, so each item costs a cross-process notification. 100,000 native list items took
6–8 s on the interactive desktop and about 1 s on a private desktop. Quitting `Start11_64.exe` does not
help; the DLL and its hook stay in Explorer until Explorer restarts. A WinEvent hook only receives events
from the desktop it was registered on, so the private desktop removes Start11 and any other listener
(screen readers, automation tools) from the measurement. Toolkits that draw their own rows (Tk, Swing, WPF)
were never affected; the native `LISTBOX`, WinForms `ListBox`, MFC and AWT were.

Why the switch: a desktop that is not the input desktop is not composited, and there `GetDC(NULL)` +
`ReleaseDC` cost about twice as much (100,000 pairs: 2.9–3.2 s hidden, 1.4–1.7 s interactive, 0.8–1.0 s on
the switched-in private desktop). Tk calls them for every item it measures in `Tk_MeasureChars`, so a hidden
desktop made tkinter's insert about 2× slower (3.5–5.5 s against 1.2–1.3 s switched in). If the switch fails
(locked screen, UAC prompt), the run fails; it is never measured on a hidden desktop. Keep the screen
unlocked during a measured run.

- `bench shots` still uses the visible desktop, so the window can be captured.
- `BENCH_DESKTOP=interactive` measures on the interactive desktop on purpose, to see what the desktop adds.
- The run file lists the tasks that used a private desktop under `settings.private_desktop_tasks`.
- Windows `ui-list` results saved before this change (2026-12-10) were measured on the interactive desktop
  with Start11 loaded. Do not compare them with newer ones.

Do not "fix" a slow Windows list by changing the program: no virtual list in place of the standard control,
no Swing in place of AWT. See [METHODOLOGY.md](../../docs/METHODOLOGY.md#limitations).
