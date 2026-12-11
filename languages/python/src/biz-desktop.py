"""Task: biz-desktop - customer records desktop client: load customers from the records server,
show them in a list and an edit form, validate and save two edits, read the widgets back.

GUI: tkinter (option 1, the toolkit in Python's standard distribution): Listbox, Entry,
Checkbutton, Text (multi-line notes), Button. HTTP: urllib.request (the standard HTTP client
API) for GET /customers and customer A's PUT; customer B is loaded and saved with hand-written
HTTP/1.1 requests over a plain socket. JSON: the json module; request bodies are written with
ensure_ascii=False, so non-ASCII text goes out as raw UTF-8. The opener has an empty
ProxyHandler, so system proxy settings never apply to the local records server.
"""
import json
import os
import socket
import sys
import tkinter as tk
import urllib.error
import urllib.request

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


class App:
    def __init__(self, port: int, customers: list[dict], edits: dict) -> None:
        self.port, self.customers, self.edits = port, customers, edits
        self.failed = ""
        self.root = tk.Tk()
        self.root.title("Customers")
        self.root.geometry("800x600")
        self.list = tk.Listbox(self.root, width=40, exportselection=False)
        self.list.pack(side="left", fill="both", expand=True)
        self.list.insert("end", *(f"{c['id']} {c['name']}" for c in customers))
        form = tk.Frame(self.root)
        form.pack(side="right", fill="both", expand=True, padx=8, pady=8)
        self.id_label = tk.Label(form, text="")
        self.id_label.grid(row=0, column=1, sticky="w")
        tk.Label(form, text="Id").grid(row=0, column=0, sticky="w")
        self.entries = {}
        for row, (field, title) in enumerate((("name", "Name"), ("email", "Email"), ("phone", "Phone"),
                                              ("credit_limit", "Credit limit")), start=1):
            tk.Label(form, text=title).grid(row=row, column=0, sticky="w")
            self.entries[field] = tk.Entry(form, width=40)
            self.entries[field].grid(row=row, column=1, sticky="we")
        self.active = tk.BooleanVar(self.root)
        self.check = tk.Checkbutton(form, text="Active", variable=self.active)
        self.check.grid(row=5, column=1, sticky="w")
        tk.Label(form, text="Notes").grid(row=6, column=0, sticky="nw")
        self.notes = tk.Text(form, width=40, height=8)
        self.notes.grid(row=6, column=1, sticky="we")
        tk.Button(form, text="Save").grid(row=7, column=1, sticky="e")

    def select(self, cid: int) -> None:
        self.list.selection_clear(0, "end")
        self.list.selection_set(cid - 1)
        self.list.see(cid - 1)

    def fill(self, c: dict) -> None:
        self.id_label.config(text=str(c["id"]))
        self.set_fields({"name": c["name"], "email": c["email"], "phone": c["phone"],
                         "credit_limit": str(c["credit_limit"]), "active": c["active"], "notes": c["notes"]})

    def set_fields(self, values: dict) -> None:
        for field, value in values.items():
            if field == "active":
                self.check.select() if value else self.check.deselect()
            elif field == "notes":
                self.notes.delete("1.0", "end")
                self.notes.insert("1.0", value)
            else:
                self.entries[field].delete(0, "end")
                self.entries[field].insert(0, value)

    def read_form(self) -> dict:
        v = {f: e.get() for f, e in self.entries.items()}
        v["active"] = bool(self.active.get())
        v["notes"] = self.notes.get("1.0", "end-1c")
        return v

    def relabel(self, cid: int, name: str) -> None:
        self.list.delete(cid - 1)
        self.list.insert(cid - 1, f"{cid} {name}")
        self.select(cid)

    def run(self) -> None:
        try:
            self.steps()
        except BaseException as e:            # Tk would swallow it and keep the window open
            self.failed = f"biz-desktop: {e!r}"
            self.root.destroy()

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
            f"window={self.root.title()}",
            f"customers={self.list.size()}",
            f"a.id={aid}",
            f"a.errors={','.join(a_errors)}",
            f"a.status={a_status}",
            f"b.id={bid}",
            f"b.status={b_status}",
            f"list.a={self.list.get(aid - 1)}",
            f"list.b={self.list.get(bid - 1)}",
            f"form.id={self.id_label.cget('text')}",
        ] + [f"form.{f}={'true' if v[f] is True else 'false' if v[f] is False else v[f]}" for f in FIELDS]
        sys.stdout.write("".join(esc(line) + "\n" for line in lines))
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Tk's loop running.
        hold = os.environ.get("BENCH_HOLD_MS")
        if hold:
            self.root.after(int(hold), self.root.destroy)
        else:
            self.root.destroy()


def main() -> None:
    port = int(sys.argv[1])
    with open(sys.argv[2], encoding="utf-8") as f:
        edits = json.load(f)
    with OPENER.open(f"http://127.0.0.1:{port}/customers") as resp:
        customers = json.load(resp)["customers"]
    app = App(port, customers, edits)
    app.root.update()                         # map the window and handle the first paint
    app.root.after_idle(app.run)
    app.root.mainloop()
    if app.failed:
        sys.exit(app.failed)


if __name__ == "__main__":
    main()
