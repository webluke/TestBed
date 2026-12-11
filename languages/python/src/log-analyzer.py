"""Task: log-analyzer - web access log analysis (combined log format + response time).

Streams the log line by line and matches every line against one anchored regular expression from
the standard re module; lines that don't match are counted as malformed. Per-URL response times
are kept in lists (needed for the exact nearest-rank p95), everything else is counters.
"""
import re
import sys

LINE = re.compile(
    r"(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "
    r'"([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)',
    re.ASCII,
)
MONTHS = {m: i + 1 for i, m in enumerate("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split())}
MIN_P95_REQUESTS = 20


def pct(count: int, total: int) -> str:
    """count/total as a percentage with two decimals, rounded half-up, in integer arithmetic."""
    h = (count * 20000 + total) // (2 * total) if total else 0
    return f"{h // 100}.{h % 100:02d}"


def main() -> None:
    lines = malformed = total_bytes = 0
    ips: set[str] = set()
    status_class = [0] * 6
    hours: dict[str, int] = {}
    times: dict[str, list[int]] = {}
    with open(sys.argv[1], encoding="ascii", newline="\n") as f:
        for line in f:
            lines += 1
            m = LINE.fullmatch(line, 0, len(line) - 1 if line.endswith("\n") else len(line))
            if m is None or m.group(4) not in MONTHS:
                malformed += 1
                continue
            ip, _user, dd, mon, yyyy, hh, _mi, _ss, _zone, _method, target, _proto, status, size, _ref, _ua, us = m.groups()
            ips.add(ip)
            status_class[ord(status[0]) - 48] += 1
            if size != "-":
                total_bytes += int(size)
            key = f"{yyyy}-{MONTHS[mon]:02d}-{dd}T{hh}"
            hours[key] = hours.get(key, 0) + 1
            q = target.find("?")
            url = target if q < 0 else target[:q]
            bucket = times.get(url)
            if bucket is None:
                times[url] = bucket = []
            bucket.append(int(us))

    requests = lines - malformed
    out = [f"lines={lines}", f"requests={requests}", f"malformed={malformed}",
           f"unique_ips={len(ips)}", f"bytes={total_bytes}"]
    for c in range(1, 6):
        out.append(f"status {c}xx {status_class[c]} {pct(status_class[c], requests)}")
    for key in sorted(hours):
        out.append(f"hour {key} {hours[key]}")
    by_count = sorted(times.items(), key=lambda kv: (-len(kv[1]), kv[0]))
    for rank, (url, ts) in enumerate(by_count[:10], 1):
        out.append(f"top_count {rank} {len(ts)} {url}")
    p95 = []
    for url, ts in times.items():
        if len(ts) >= MIN_P95_REQUESTS:
            ts.sort()
            p95.append((ts[(95 * len(ts) + 99) // 100 - 1], len(ts), url))   # nearest rank: ceil(0.95 n)
    p95.sort(key=lambda t: (-t[0], t[2]))
    for rank, (p, n, url) in enumerate(p95[:10], 1):
        out.append(f"top_p95 {rank} {p} {n} {url}")
    print("\n".join(out))


if __name__ == "__main__":
    main()
