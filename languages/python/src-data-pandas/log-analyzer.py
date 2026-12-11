"""Task: log-analyzer - web access log analysis (combined log format + response time), with pandas.

Third-party variant data-pandas: the log is streamed with pandas.read_csv in chunks of 100,000
lines, one text column per line (a separator byte that never occurs, no quoting, no NA
detection). Series.str.extract applies the spec's anchored expression to a whole chunk (pandas
runs Python's re underneath); lines without a match or with an unknown month are malformed. Each
chunk adds to counters (status classes, hours, bytes), a set of client IPs, and (URL, response
time) columns kept for the exact nearest-rank p95, which is taken from one sort of all
(URL, time) pairs at the end.
"""
import csv
import sys

import numpy as np
import pandas as pd

PATTERN = (r"^(\d{1,3}(?:\.\d{1,3}){3}) - (?:\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(?:\d{2}):(?:\d{2}) (?:[+-]\d{4})\] "
           r'"(?:[A-Z]+) (\S+) (?:HTTP/\d\.\d)" ([1-5])\d\d (\d+|-) "(?:[^"]*)" "(?:[^"]*)" (\d+)$')
COLUMNS = ["ip", "dd", "mon", "yyyy", "hh", "target", "status", "size", "us"]
MONTHS = {m: f"{i + 1:02d}" for i, m in enumerate("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split())}
MIN_P95_REQUESTS = 20


def pct(count: int, total: int) -> str:
    """count/total as a percentage with two decimals, rounded half-up, in integer arithmetic."""
    h = (count * 20000 + total) // (2 * total) if total else 0
    return f"{h // 100}.{h % 100:02d}"


def main() -> None:
    lines = total_bytes = 0
    ips: set[str] = set()
    status_class = pd.Series(0, index=list("12345"), dtype="int64")
    hours = pd.Series(dtype="int64")
    urls, times = [], []
    reader = pd.read_csv(sys.argv[1], sep="\x01", header=None, names=["line"], dtype=str, quoting=csv.QUOTE_NONE,
                         keep_default_na=False, na_filter=False, skip_blank_lines=False, encoding="ascii",
                         chunksize=100_000)
    for chunk in reader:
        lines += len(chunk)
        m = chunk["line"].str.extract(PATTERN, flags=0, expand=True)
        m.columns = COLUMNS
        m = m[m["ip"].notna() & m["mon"].isin(MONTHS.keys())]
        ips.update(m["ip"].unique())
        status_class = status_class.add(m["status"].value_counts(), fill_value=0)
        total_bytes += int(m["size"].replace("-", "0").astype("int64").sum())
        key = m["yyyy"] + "-" + m["mon"].map(MONTHS) + "-" + m["dd"] + "T" + m["hh"]
        hours = hours.add(key.value_counts(), fill_value=0)
        urls.append(m["target"].str.partition("?")[0])
        times.append(m["us"].astype("int64"))

    requests = int(status_class.sum())
    out = [f"lines={lines}", f"requests={requests}", f"malformed={lines - requests}",
           f"unique_ips={len(ips)}", f"bytes={total_bytes}"]
    for c in "12345":
        n = int(status_class[c])
        out.append(f"status {c}xx {n} {pct(n, requests)}")
    for key, n in hours.sort_index().items():
        out.append(f"hour {key} {int(n)}")

    df = pd.DataFrame({"url": pd.concat(urls, ignore_index=True), "us": pd.concat(times, ignore_index=True)})
    counts = df["url"].value_counts()
    by_count = counts.reset_index().sort_values(["count", "url"], ascending=[False, True], kind="stable")
    for rank, (url, n) in enumerate(by_count.head(10).itertuples(index=False), 1):
        out.append(f"top_count {rank} {n} {url}")

    df = df.sort_values(["url", "us"], kind="stable", ignore_index=True)
    sizes = df.groupby("url", sort=True).size()
    starts = np.concatenate(([0], np.cumsum(sizes.to_numpy())[:-1]))
    p95 = pd.DataFrame({"url": sizes.index, "n": sizes.to_numpy(),
                        "p95": df["us"].to_numpy()[starts + (95 * sizes.to_numpy() + 99) // 100 - 1]})
    p95 = p95[p95["n"] >= MIN_P95_REQUESTS].sort_values(["p95", "url"], ascending=[False, True], kind="stable")
    for rank, (url, n, p) in enumerate(p95.head(10).itertuples(index=False), 1):
        out.append(f"top_p95 {rank} {p} {n} {url}")
    print("\n".join(out))


if __name__ == "__main__":
    main()
