"""Task: ui-window - open a window with a label and a button, wait for the first paint, read the
widgets back and exit.

tkinter (Tk) ships with the standard Python installers on Windows and macOS; on Debian/Ubuntu it
is the separate python3-tk package. update() processes all pending events including the first
Expose/WM_PAINT; after_idle then runs once Tk has finished drawing.
"""
import os
import sys
import tkinter as tk


def main() -> None:
    root = tk.Tk()
    root.title("Bench")
    root.geometry("480x320")
    label = tk.Label(root, text="Hello, World!")
    label.pack(pady=40)
    button = tk.Button(root, text="Quit", command=root.destroy)
    button.pack()

    def painted() -> None:
        sys.stdout.write(f"window={root.title()}\nlabel={label.cget('text')}\nbutton={button.cget('text')}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Tk's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        if hold:
            root.after(int(hold), root.destroy)
        else:
            root.destroy()

    root.update()                 # map the window and handle the first paint
    root.after_idle(painted)
    root.mainloop()


if __name__ == "__main__":
    main()
