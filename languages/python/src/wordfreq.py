"""Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.

Approach: read the file as bytes, lower-case it in one call, find words with a compiled regular
expression, and count them with collections.Counter (a dict subclass). Sorting by the key
(-count, word) gives "count descending, then word ascending".
"""
import re
import sys
from collections import Counter


def main() -> None:
    with open(sys.argv[1], "rb") as f:
        data = f.read().lower()
    words = re.findall(rb"[a-z]+", data)
    counts = Counter(words)

    top = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:10]
    out = [f"total={len(words)}", f"unique={len(counts)}"]
    out += [f"{w.decode('ascii')} {c}" for w, c in top]
    sys.stdout.write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
