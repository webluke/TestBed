"""Task: ui-list - fill a Qt list control with every line of a file, select and show the middle
item, wait for the paint, read the control back and exit.

Third-party variant gui-pyside6: QListWidget (Qt's standard item-based list control) filled with
one addItems call, Qt's bulk insert. setUniformItemSizes(True) is the documented setting for long
lists of same-height rows: the view then measures one row instead of every item. First paint as
in ui-window.py.
"""
import os
import sys

from PySide6.QtCore import QEvent, QObject, QTimer
from PySide6.QtWidgets import QAbstractItemView, QApplication, QListWidget


class FirstPaint(QObject):
    """Calls `then` once, on the event loop's next turn after the watched widget's first paint."""

    def __init__(self, widget, then) -> None:
        super().__init__(widget)
        self.then = then
        widget.installEventFilter(self)

    def eventFilter(self, obj, event) -> bool:
        if event.type() == QEvent.Type.Paint:
            obj.removeEventFilter(self)
            QTimer.singleShot(0, self.then)
        return False


def main() -> None:
    with open(sys.argv[1], encoding="ascii") as f:
        items = f.read().splitlines()

    app = QApplication(sys.argv[:1])
    box = QListWidget()
    box.setWindowTitle("Bench List")
    box.resize(480, 640)
    box.setUniformItemSizes(True)
    box.addItems(items)
    mid = len(items) // 2
    box.setCurrentRow(mid)
    box.scrollToItem(box.item(mid), QAbstractItemView.ScrollHint.PositionAtCenter)

    def painted() -> None:
        n = box.count()
        sel = box.selectedItems()[0].text()
        sys.stdout.write(f"items={n}\nfirst={box.item(0).text()}\nlast={box.item(n - 1).text()}\nselected={sel}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Qt's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        QTimer.singleShot(int(hold) if hold else 0, app.quit)

    FirstPaint(box.viewport(), painted)
    box.show()
    app.exec()


if __name__ == "__main__":
    main()
