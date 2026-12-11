"""Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer, with pandas.

Third-party variant data-pandas: pandas.read_csv (its C parser handles quoting, doubled quotes and
line breaks inside quoted fields) reads every column as text, with NA detection off, so an empty
field or a literal "NA" stays the string it is. Money stays exact: unit_price always has two
decimals, so dropping the point gives integer cents (int64); never a float. The aggregation is
two groupby sums. Category names sort by code point, which is UTF-8 byte order.
"""
import sys

import pandas as pd


def money(c: int) -> str:
    return f"{c // 100}.{c % 100:02d}"


def main() -> None:
    df = pd.read_csv(sys.argv[1], dtype=str, keep_default_na=False, na_filter=False, encoding="utf-8")
    qty = df["quantity"].astype("int64")
    cents = df["unit_price"].str.replace(".", "", regex=False).astype("int64")
    df = pd.DataFrame({"category": df["category"], "customer": df["customer"], "qty": qty,
                       "revenue": qty * cents, "multiline": df["comment"].str.contains("[\r\n]", regex=True)})

    out = [f"rows={len(df)}", f"multiline={int(df['multiline'].sum())}"]
    cats = df.groupby("category", sort=True).agg(rows=("qty", "size"), qty=("qty", "sum"), revenue=("revenue", "sum"))
    for cat, n, q, r in cats.itertuples():
        out.append(f"{cat}|{n}|{q}|{money(int(r))}")
    by_customer = df.groupby("customer", sort=True)["revenue"].sum()
    best = by_customer.idxmax()                     # first maximum in sorted order: ties go to the smaller name
    out.append(f"top_customer={best}|{money(int(by_customer[best]))}")
    print("\n".join(out))


if __name__ == "__main__":
    main()
