"""Task: biz-desktop - customer records desktop client: load customers from the records server,
show them in a list and an edit form, validate and save two edits, read the widgets back.

Third-party variant gui-pyside6: the GUI is Qt 6 Widgets through PySide6: QListWidget (list),
QLineEdit (single-line fields), QCheckBox, QPlainTextEdit (multi-line notes), QPushButton, QLabel
(the id). Everything else is the stdlib row's code (src/biz-desktop.py): urllib.request for
GET /customers and customer A's PUT (empty ProxyHandler), hand-written HTTP/1.1 over a socket for
customer B, json with ensure_ascii=False. The steps run once the window has been painted: an
event filter sees its first QEvent.Paint, then a zero-time QTimer starts them.
"""
import json
import os
import socket
import sys
import urllib.error
import urllib.request

from PySide6.QtCore import QEvent, QObject, QTimer
from PySide6.QtWidgets import (QApplication, QCheckBox, QFormLayout, QHBoxLayout, QLabel, QLineEdit,
                               QListWidget, QPlainTextEdit, QPushButton, QWidget)

OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FIELDS = ("name", "email", "phone", "credit_limit", "active", "notes")


def validate(v: dict) -> list[str]:
    """The shared rules of biz-desktop and biz-web; returns failing fields in order."""
    errors = []
    if not 1 <= len(v["name"]) <= 100:            # len() counts code points
        errors.append("name")
    email = v["email"]
    at = email.find("@")
    if email.count("@") != 1 or at < 1 or "." not in email[at + 1:][1:-1]:
        errors.append("email")
    c = v["credit_limit"]
    if not (1 <= len(c) <= 7 and all("0" <= ch <= "9" for ch in c) and int(c) <= 1_000_000):
        errors.append("credit_limit")
    return errors


def body_for(cid: int, v: dict) -> bytes:
    record = {"id": cid, "name": v["name"], "email": v["email"], "phone": v["phone"],
              "credit_limit": int(v["credit_limit"]), "active": v["active"], "notes": v["notes"]}
    return json.dumps(record, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def raw_request(port: int, method: str, path: str, body: bytes | None = None) -> tuple[int, bytes]:
    """One hand-written HTTP/1.1 exchange on a new TCP connection."""
    head = f"{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n"
    if body is not None:
        head += f"Content-Type: application/json\r\nContent-Length: {len(body)}\r\n"
    head += "Connection: close\r\n\r\n"
    with socket.create_connection(("127.0.0.1", port)) as s:
        s.sendall(head.encode("ascii") + (body or b""))
        data = b""
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
            end = data.find(b"\r\n\r\n")
            if end >= 0:
                lines = data[:end].decode("latin-1").split("\r\n")
                headers = {k.strip().lower(): val.strip() for k, _, val in (l.partition(":") for l in lines[1:])}
                length = int(headers.get("content-length", "-1"))
                if 0 <= length <= len(data) - end - 4:
                    break
    end = data.index(b"\r\n\r\n")
    status = int(data[:end].split(b" ", 2)[1])
    lines = data[:end].decode("latin-1").split("\r\n")
    headers = {k.strip().lower(): val.strip() for k, _, val in (l.partition(":") for l in lines[1:])}
    length = int(headers.get("content-length", str(len(data) - end - 4)))
    return status, data[end + 4:end + 4 + length]


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")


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


class App:
    def __init__(self, port: int, customers: list[dict], edits: dict) -> None:
        self.port, self.customers, self.edits = port, customers, edits
        self.failed = ""
        self.qt = QApplication(sys.argv[:1])
        self.window = QWidget()
        self.window.setWindowTitle("Customers")
        self.window.resize(800, 600)
        self.list = QListWidget()
        self.list.addItems([f"{c['id']} {c['name']}" for c in customers])
        self.id_label = QLabel("")
        self.entries = {f: QLineEdit() for f in ("name", "email", "phone", "credit_limit")}
        self.check = QCheckBox("Active")
        self.notes = QPlainTextEdit()
        form = QFormLayout()
        # macOS's default keeps fields at their size hint; let them fill the form as elsewhere.
        form.setFieldGrowthPolicy(QFormLayout.FieldGrowthPolicy.AllNonFixedFieldsGrow)
        form.addRow("Id", self.id_label)
        for field, title in (("name", "Name"), ("email", "Email"), ("phone", "Phone"), ("credit_limit", "Credit limit")):
            form.addRow(title, self.entries[field])
        form.addRow("", self.check)
        form.addRow("Notes", self.notes)
        form.addRow("", QPushButton("Save"))
        layout = QHBoxLayout(self.window)
        layout.addWidget(self.list, 1)
        layout.addLayout(form, 1)

    def select(self, cid: int) -> None:
        self.list.setCurrentRow(cid - 1)
        self.list.scrollToItem(self.list.item(cid - 1))

    def fill(self, c: dict) -> None:
        self.id_label.setText(str(c["id"]))
        self.set_fields({"name": c["name"], "email": c["email"], "phone": c["phone"],
                         "credit_limit": str(c["credit_limit"]), "active": c["active"], "notes": c["notes"]})

    def set_fields(self, values: dict) -> None:
        for field, value in values.items():
            if field == "active":
                self.check.setChecked(value)
            elif field == "notes":
                self.notes.setPlainText(value)
            else:
                self.entries[field].setText(value)

    def read_form(self) -> dict:
        v = {f: e.text() for f, e in self.entries.items()}
        v["active"] = self.check.isChecked()
        v["notes"] = self.notes.toPlainText()
        return v

    def relabel(self, cid: int, name: str) -> None:
        self.list.item(cid - 1).setText(f"{cid} {name}")
        self.select(cid)

    def run(self) -> None:
        try:
            self.steps()
        except BaseException as e:            # Qt would print it and keep the window open
            self.failed = f"biz-desktop: {e!r}"
            self.qt.quit()

    def steps(self) -> None:
        a, b = self.edits["a"], self.edits["b"]
        # Customer A: HTTP client API.
        aid = a["id"]
        self.select(aid)
        self.fill(self.customers[aid - 1])
        self.set_fields(a["invalid"])
        a_errors = validate(self.read_form())
        self.set_fields(a["valid"])
        v = self.read_form()
        if validate(v):
            raise SystemExit(f"customer {aid}: valid edit failed validation")
        req = urllib.request.Request(f"http://127.0.0.1:{self.port}/customers/{aid}", data=body_for(aid, v),
                                     method="PUT", headers={"Content-Type": "application/json"})
        try:
            with OPENER.open(req) as resp:
                resp.read()
                a_status = resp.status
        except urllib.error.HTTPError as e:
            a_status = e.code
        self.relabel(aid, v["name"])

        # Customer B: hand-written HTTP/1.1 over a socket.
        bid = b["id"]
        self.select(bid)
        status, body = raw_request(self.port, "GET", f"/customers/{bid}")
        if status != 200:
            raise SystemExit(f"GET /customers/{bid}: status {status}")
        self.fill(json.loads(body))
        self.set_fields(b["valid"])
        v = self.read_form()
        if validate(v):
            raise SystemExit(f"customer {bid}: valid edit failed validation")
        b_status, _ = raw_request(self.port, "PUT", f"/customers/{bid}", body_for(bid, v))
        self.relabel(bid, v["name"])

        # Read everything back from the widgets.
        v = self.read_form()
        lines = [
            f"window={self.window.windowTitle()}",
            f"customers={self.list.count()}",
            f"a.id={aid}",
            f"a.errors={','.join(a_errors)}",
            f"a.status={a_status}",
            f"b.id={bid}",
            f"b.status={b_status}",
            f"list.a={self.list.item(aid - 1).text()}",
            f"list.b={self.list.item(bid - 1).text()}",
            f"form.id={self.id_label.text()}",
        ] + [f"form.{f}={'true' if v[f] is True else 'false' if v[f] is False else v[f]}" for f in FIELDS]
        sys.stdout.write("".join(esc(line) + "\n" for line in lines))
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Qt's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        QTimer.singleShot(int(hold) if hold else 0, self.qt.quit)


def main() -> None:
    port = int(sys.argv[1])
    with open(sys.argv[2], encoding="utf-8") as f:
        edits = json.load(f)
    with OPENER.open(f"http://127.0.0.1:{port}/customers") as resp:
        customers = json.load(resp)["customers"]
    app = App(port, customers, edits)
    FirstPaint(app.window, app.run)
    app.window.show()
    app.qt.exec()
    if app.failed:
        sys.exit(app.failed)


if __name__ == "__main__":
    main()
