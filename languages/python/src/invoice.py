"""Task: invoice - an invoice run with exact money arithmetic.

Reads customers, products, tax rates, discount tiers and order lines (simple CSV files without
quoting), prices every accepted order line, groups the lines into one invoice per customer and
writes the invoices file. Money is kept in integers: unit prices in ten-thousandths, everything
after the line discount in cents. Python's ints are arbitrary precision, but every value here also
fits in an int64 (and below 2**53), as the spec requires.
"""
import sys


def read_rows(path: str):
    """Yields the fields of every data row (the header line is skipped)."""
    with open(path, encoding="utf-8", newline="") as f:
        next(f)
        for line in f:
            yield line.rstrip("\n").split(",")


def parse_price4(text: str) -> int:
    whole, frac = text.split(".")
    return int(whole) * 10000 + int(frac)


def cents(c: int) -> str:
    return f"{c // 100}.{c % 100:02d}"


def main() -> None:
    customers_path, products_path, orders_path, tax_path, discounts_path, out_path = sys.argv[1:7]

    customers = {cid: (name, region) for cid, name, region in read_rows(customers_path)}
    products = {sku: (parse_price4(price), cls) for sku, _desc, price, cls in read_rows(products_path)}
    rates = {(region, cls): int(bp) for region, cls, bp in read_rows(tax_path)}
    tiers = sorted(((int(q), int(bp)) for q, bp in read_rows(discounts_path)), reverse=True)

    def discount_bp(qty: int) -> int:
        for min_qty, bp in tiers:          # largest threshold first
            if qty >= min_qty:
                return bp
        return 0

    # customer id -> list of (order_id, sku, qty, price4, bp, amount_cents, tax class)
    lines: dict[str, list] = {}
    rejected = 0
    for order_id, _date, cid, sku, qty_text in read_rows(orders_path):
        qty = int(qty_text)
        product = products.get(sku)
        if cid not in customers or product is None or not 1 <= qty <= 999:
            rejected += 1
            continue
        price4, cls = product
        bp = discount_bp(qty)
        gross4 = qty * price4
        net4 = gross4 - (gross4 * bp + 5000) // 10000      # discount rounded half-up to 1/10000
        amount = (net4 + 50) // 100                        # line amount rounded half-up to cents
        lines.setdefault(cid, []).append((order_id, sku, qty, price4, bp, amount, cls))

    out_file = open(out_path, "w", encoding="utf-8", newline="\n")
    n_invoices = n_lines = g_sub = g_tax = 0
    largest = ("", -1)
    for cid in sorted(lines):                              # ids are ASCII: str order == byte order
        name, region = customers[cid]
        n_invoices += 1
        out = []
        out.append(f"INVOICE|{n_invoices}|{cid}|{name}|{region}")
        taxable = {"S": 0, "R": 0}
        for order_id, sku, qty, price4, bp, amount, cls in lines[cid]:
            out.append(f"LINE|{order_id}|{sku}|{qty}|{price4 // 10000}.{price4 % 10000:04d}|{bp}|{cents(amount)}")
            taxable[cls] += amount
        n_lines += len(lines[cid])
        subtotal = taxable["S"] + taxable["R"]
        out.append(f"SUBTOTAL|{cents(subtotal)}")
        tax = 0
        for cls in ("S", "R"):
            rate = rates[(region, cls)]
            t = (taxable[cls] * rate + 5000) // 10000        # tax per class rounded half-up to cents
            tax += t
            out.append(f"TAX|{cls}|{rate}|{cents(taxable[cls])}|{cents(t)}")
        total = subtotal + tax
        out.append(f"TOTAL|{cents(total)}")
        out.append("END\n")
        out_file.write("\n".join(out))                    # one write per invoice
        g_sub += subtotal
        g_tax += tax
        if total > largest[1]:                             # first (lowest id) wins ties
            largest = (cid, total)
    out_file.write(f"GRAND|{n_invoices}|{n_lines}|{cents(g_sub)}|{cents(g_tax)}|{cents(g_sub + g_tax)}\n")
    out_file.close()

    print(f"customers={len(customers)}")
    print(f"invoices={n_invoices}")
    print(f"lines={n_lines}")
    print(f"rejected={rejected}")
    print(f"subtotal={cents(g_sub)}")
    print(f"tax={cents(g_tax)}")
    print(f"total={cents(g_sub + g_tax)}")
    print(f"largest={largest[0]}|{cents(largest[1])}")


if __name__ == "__main__":
    main()
