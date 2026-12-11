"""Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a Qt
window; one pixel read back from the displayed image; the result saved as PPM.

Third-party variant gui-pyside6: Qt 6 Widgets through PySide6 for the display only. The pixel
maths is the stdlib row's (src/photo-edit.py), unchanged:
* brightness and contrast are one 256-entry lookup table applied with bytes.translate;
* the blur is separable with exact intermediate sums, rounding only at the end.
The cropped PPM bytes are decoded by Qt's own PPM reader (QImage.fromData), shown as the QPixmap
of a QLabel, and the centre pixel is read back from that pixmap (QPixmap.toImage().pixel), not
from the screen. First paint: an event filter sees the label's first QEvent.Paint, then a
zero-time QTimer runs after the paint has been flushed.
"""
import os
import sys

from PySide6.QtCore import QEvent, QObject, QTimer
from PySide6.QtGui import QImage, QPixmap, qBlue, qGreen, qRed
from PySide6.QtWidgets import QApplication, QLabel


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


def read_ppm(path: str) -> tuple[int, int, bytes]:
    with open(path, "rb") as f:
        data = f.read()
    fields, pos = [], 0
    while len(fields) < 4:                       # magic, width, height, maxval
        while data[pos] in b" \t\r\n":
            pos += 1
        start = pos
        while data[pos] not in b" \t\r\n":
            pos += 1
        fields.append(data[start:pos])
    if fields[0] != b"P6" or fields[3] != b"255":
        raise ValueError("not a P6 PPM with maxval 255")
    w, h = int(fields[1]), int(fields[2])
    pos += 1                                     # exactly one whitespace byte
    return w, h, data[pos:pos + w * h * 3]


def build_lut() -> bytes:
    """Brightness +20 (clamped), then contrast x1.2 around 128, as one table."""
    lut = bytearray(256)
    for v in range(256):
        b = min(255, v + 20)
        t = 6 * b - 128
        lut[v] = 0 if t <= 0 else min(255, t // 5)
    return bytes(lut)


def blur(w: int, h: int, px: bytes) -> list[list[int]]:
    """5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping; returns rows."""
    stride = w * 3
    hsum = []
    for y in range(h):
        row = list(px[y * stride:(y + 1) * stride])
        r = row[:3] * 2 + row + row[-3:] * 2    # two copies of the edge pixel on each side
        hsum.append([a + 4 * (b + d) + 6 * c + e
                     for a, b, c, d, e in zip(r, r[3:], r[6:], r[9:], r[12:])])
    out = []
    last = h - 1
    for y in range(h):
        r0 = hsum[max(0, y - 2)]
        r1 = hsum[max(0, y - 1)]
        r2 = hsum[y]
        r3 = hsum[min(last, y + 1)]
        r4 = hsum[min(last, y + 2)]
        out.append([(a + 4 * (b + d) + 6 * c + e + 128) >> 8
                    for a, b, c, d, e in zip(r0, r1, r2, r3, r4)])
    return out


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    cx, cy, cw, ch = (int(a) for a in sys.argv[3:7])
    w, h, px = read_ppm(src)

    px = px.translate(build_lut())               # steps 2 and 3 on the whole image
    rows = blur(w, h, px)                        # step 4 on the whole image
    cropped = bytearray()                        # step 5
    for y in range(cy, cy + ch):
        cropped += bytes(rows[y][cx * 3:(cx + cw) * 3])
    header = f"P6\n{cw} {ch}\n255\n".encode("ascii")
    ppm = header + bytes(cropped)

    app = QApplication(sys.argv[:1])
    label = QLabel()
    label.setWindowTitle("Photo")
    label.setContentsMargins(0, 0, 0, 0)
    label.setPixmap(QPixmap.fromImage(QImage.fromData(ppm, "PPM")))
    label.resize(cw, ch)

    def painted() -> None:
        px_x, px_y = cw // 2, ch // 2
        rgb = label.pixmap().toImage().pixel(px_x, px_y)   # from the pixmap the window shows
        with open(dst, "wb") as f:
            f.write(ppm)
        sums = [sum(cropped[k::3]) for k in range(3)]
        sys.stdout.write(
            f"window={label.windowTitle()}\nwidth={cw}\nheight={ch}\n"
            f"sum_r={sums[0]}\nsum_g={sums[1]}\nsum_b={sums[2]}\n"
            f"center={px_x},{px_y}:{qRed(rgb)},{qGreen(rgb)},{qBlue(rgb)}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Qt's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        QTimer.singleShot(int(hold) if hold else 0, app.quit)

    FirstPaint(label, painted)
    label.show()
    app.exec()


if __name__ == "__main__":
    main()
