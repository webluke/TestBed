"""Task: ui-list - fill a tkinter Listbox with every line of a file, select and show the middle
item, wait for the paint, read the control back and exit.

Listbox.insert accepts many items in one call, which is Tk's bulk-insert path.
"""
import os
import sys
import tkinter as tk


def main() -> None:
    with open(sys.argv[1], encoding="ascii") as f:
        items = f.read().splitlines()

    root = tk.Tk()
    root.title("Bench List")
    root.geometry("480x640")
    box = tk.Listbox(root)
    box.pack(fill=tk.BOTH, expand=True)
    box.insert(tk.END, *items)
    mid = len(items) // 2
    box.selection_set(mid)
    box.see(mid)

    def painted() -> None:
        n = box.size()
        sel = box.curselection()
        sys.stdout.write(f"items={n}\nfirst={box.get(0)}\nlast={box.get(n - 1)}\nselected={box.get(sel[0])}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Tk's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        if hold:
            root.after(int(hold), root.destroy)
        else:
            root.destroy()

    root.update()
    root.after_idle(painted)
    root.mainloop()


if __name__ == "__main__":
    main()
