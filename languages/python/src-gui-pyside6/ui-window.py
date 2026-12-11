"""Task: ui-window - open a window with a label and a button, wait for the first paint, read the
widgets back and exit.

Third-party variant gui-pyside6: Qt 6 Widgets through PySide6 (QWidget, QLabel, QPushButton in a
QVBoxLayout). The first paint is Qt's own signal: an event filter sees the window's first
QEvent.Paint, and a zero-time QTimer then runs after that paint has been flushed to the screen.
"""
import os
import sys

from PySide6.QtCore import QEvent, QObject, QTimer
from PySide6.QtWidgets import QApplication, QLabel, QPushButton, QVBoxLayout, QWidget


class FirstPaint(QObject):
    """Calls `then` once, on the event loop's next turn after the watched widget's first paint."""

    def __init__(self, widget: QWidget, then) -> None:
        super().__init__(widget)
        self.then = then
        widget.installEventFilter(self)

    def eventFilter(self, obj, event) -> bool:
        if event.type() == QEvent.Type.Paint:
            obj.removeEventFilter(self)
            QTimer.singleShot(0, self.then)
        return False


def main() -> None:
    app = QApplication(sys.argv[:1])
    window = QWidget()
    window.setWindowTitle("Bench")
    window.resize(480, 320)
    label = QLabel("Hello, World!")
    button = QPushButton("Quit")
    button.clicked.connect(app.quit)
    layout = QVBoxLayout(window)
    layout.addWidget(label)
    layout.addWidget(button)

    def painted() -> None:
        sys.stdout.write(f"window={window.windowTitle()}\nlabel={label.text()}\nbutton={button.text()}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Qt's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        QTimer.singleShot(int(hold) if hold else 0, app.quit)

    FirstPaint(window, painted)
    window.show()
    app.exec()


if __name__ == "__main__":
    main()
