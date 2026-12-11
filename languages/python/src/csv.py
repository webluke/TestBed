"""Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.

The standard csv module handles quoting, doubled quotes and line breaks inside fields; the file
must be opened with newline="" for that. Money is kept in integer cents.
"""
import csv
import sys


def cents(price: str) -> int:
    whole, frac = price.split(".")
    return int(whole) * 100 + int(frac)


def money(c: int) -> str:
    return f"{c // 100}.{c % 100:02d}"


def main() -> None:
    rows = multiline = 0
    by_cat: dict[str, list[int]] = {}      # category -> [rows, quantity, revenue]
    by_customer: dict[str, int] = {}
    with open(sys.argv[1], newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader)
        col = {name: i for i, name in enumerate(header)}
        ci, qi, pi, ui, mi = col["category"], col["quantity"], col["unit_price"], col["customer"], col["comment"]
        for rec in reader:
            rows += 1
            if "\n" in rec[mi] or "\r" in rec[mi]:
                multiline += 1
            qty = int(rec[qi])
            revenue = qty * cents(rec[pi])
            agg = by_cat.setdefault(rec[ci], [0, 0, 0])
            agg[0] += 1
            agg[1] += qty
            agg[2] += revenue
            by_customer[rec[ui]] = by_customer.get(rec[ui], 0) + revenue

    out = [f"rows={rows}", f"multiline={multiline}"]
    for cat in sorted(by_cat, key=lambda s: s.encode("utf-8")):
        n, q, r = by_cat[cat]
        out.append(f"{cat}|{n}|{q}|{money(r)}")
    best = min(by_customer.items(), key=lambda kv: (-kv[1], kv[0].encode("utf-8")))
    out.append(f"top_customer={best[0]}|{money(best[1])}")
    print("\n".join(out))


if __name__ == "__main__":
    main()
