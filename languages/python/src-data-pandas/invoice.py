"""Task: invoice - an invoice run with exact money arithmetic, with pandas.

Third-party variant data-pandas: the five files are read with pandas.read_csv as text (NA
detection off), prices become int64 ten-thousandths by dropping the decimal point (always four
decimals), and every line is priced in vectorised int64 arithmetic: the discount tier with
numpy.searchsorted over the sorted thresholds, then the spec's half-up steps with floor division.
No float is ever involved and every value stays below 2**53. A stable sort by customer id keeps
each invoice's lines in file order; the per-invoice taxable sums are one groupby. The text is
built per column and written one invoice at a time.
"""
import sys

import numpy as np
import pandas as pd


def read(path: str) -> pd.DataFrame:
    return pd.read_csv(path, dtype=str, keep_default_na=False, na_filter=False, encoding="utf-8")


def cents_text(c: pd.Series) -> pd.Series:
    return (c // 100).astype(str) + "." + (c % 100).astype(str).str.zfill(2)


def cents(c: int) -> str:
    return f"{c // 100}.{c % 100:02d}"


def main() -> None:
    customers_path, products_path, orders_path, tax_path, discounts_path, out_path = sys.argv[1:7]
    customers = read(customers_path).set_index("customer_id")
    products = read(products_path).set_index("sku")
    products["price4"] = products["unit_price"].str.replace(".", "", regex=False).astype("int64")
    rates = read(tax_path)
    rates = rates.set_index(["region", "class"])["rate_bp"].astype("int64")
    tiers = read(discounts_path).astype("int64").sort_values("min_qty")
    orders = read(orders_path)

    qty = orders["qty"].astype("int64")
    ok = orders["customer_id"].isin(customers.index) & orders["sku"].isin(products.index) & qty.between(1, 999)
    lines = orders[ok].copy()
    lines["qty"] = qty[ok]
    product = products.loc[lines["sku"]]
    lines["price4"] = product["price4"].to_numpy()
    lines["cls"] = product["tax_class"].to_numpy()
    tier = np.searchsorted(tiers["min_qty"].to_numpy(), lines["qty"].to_numpy(), side="right") - 1
    lines["bp"] = np.where(tier >= 0, tiers["discount_bp"].to_numpy()[np.maximum(tier, 0)], 0)
    gross4 = lines["qty"] * lines["price4"]
    discount4 = (gross4 * lines["bp"] + 5000) // 10000
    lines["amount"] = (gross4 - discount4 + 50) // 100
    lines = lines.sort_values("customer_id", kind="stable")   # ids are ASCII: str order == byte order

    lines["text"] = ("LINE|" + lines["order_id"] + "|" + lines["sku"] + "|" + lines["qty"].astype(str) + "|"
                     + (lines["price4"] // 10000).astype(str) + "." + (lines["price4"] % 10000).astype(str).str.zfill(4)
                     + "|" + lines["bp"].astype(str) + "|" + cents_text(lines["amount"]))

    taxable = lines.pivot_table(index="customer_id", columns="cls", values="amount", aggfunc="sum", fill_value=0)
    taxable = taxable.reindex(columns=["S", "R"], fill_value=0)
    inv = customers.loc[taxable.index, ["name", "region"]].copy()
    inv["taxable_S"] = taxable["S"].to_numpy()
    inv["taxable_R"] = taxable["R"].to_numpy()
    inv["rate_S"] = rates.loc[list(zip(inv["region"], ["S"] * len(inv)))].to_numpy()
    inv["rate_R"] = rates.loc[list(zip(inv["region"], ["R"] * len(inv)))].to_numpy()
    inv["subtotal"] = inv["taxable_S"] + inv["taxable_R"]
    inv["tax_S"] = (inv["taxable_S"] * inv["rate_S"] + 5000) // 10000
    inv["tax_R"] = (inv["taxable_R"] * inv["rate_R"] + 5000) // 10000
    inv["tax"] = inv["tax_S"] + inv["tax_R"]
    inv["total"] = inv["subtotal"] + inv["tax"]
    inv["no"] = np.arange(1, len(inv) + 1)

    head = ("INVOICE|" + inv["no"].astype(str) + "|" + inv.index + "|" + inv["name"] + "|" + inv["region"]).tolist()
    tail = ("SUBTOTAL|" + cents_text(inv["subtotal"])
            + "\nTAX|S|" + inv["rate_S"].astype(str) + "|" + cents_text(inv["taxable_S"]) + "|" + cents_text(inv["tax_S"])
            + "\nTAX|R|" + inv["rate_R"].astype(str) + "|" + cents_text(inv["taxable_R"]) + "|" + cents_text(inv["tax_R"])
            + "\nTOTAL|" + cents_text(inv["total"]) + "\nEND\n").tolist()
    text = lines["text"].tolist()
    ends = np.cumsum(lines.groupby("customer_id", sort=True).size().to_numpy())
    g_sub, g_tax = int(inv["subtotal"].sum()), int(inv["tax"].sum())
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        start = 0
        for i, end in enumerate(ends):
            f.write("\n".join([head[i], *text[start:end], tail[i]]))   # one write per invoice
            start = end
        f.write(f"GRAND|{len(inv)}|{len(lines)}|{cents(g_sub)}|{cents(g_tax)}|{cents(g_sub + g_tax)}\n")

    largest = inv["total"].idxmax()                           # first maximum: lowest customer id
    print(f"customers={len(customers)}")
    print(f"invoices={len(inv)}")
    print(f"lines={len(lines)}")
    print(f"rejected={len(orders) - len(lines)}")
    print(f"subtotal={cents(g_sub)}")
    print(f"tax={cents(g_tax)}")
    print(f"total={cents(g_sub + g_tax)}")
    print(f"largest={largest}|{cents(int(inv.loc[largest, 'total']))}")


if __name__ == "__main__":
    main()
