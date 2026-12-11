"""Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.

Uses the standard json module for both directions. Python strings are sequences of code points,
so len() of a decoded note is already its code-point count (surrogate pairs in the input are
combined by the decoder).
"""
import json
import sys
from collections import Counter


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    with open(src, "rb") as f:
        doc = json.load(f)
    records = doc["records"]

    active = sum(1 for r in records if r["active"])
    score_sum = sum(r["score"] for r in records)
    tags = {t for r in records for t in r["tags"]}
    note_cp = sum(len(r["notes"]) for r in records if r["notes"] is not None)
    cities = Counter(r["address"]["city"] for r in records)
    top = sorted(cities.items(), key=lambda kv: (-kv[1], kv[0]))[:5]

    picked = [r for r in records if r["active"] and r["score"] >= 90]
    picked.sort(key=lambda r: (-r["score"], r["id"]))
    out = [{"id": r["id"], "name": r["name"], "city": r["address"]["city"], "score": r["score"]} for r in picked]
    with open(dst, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False)

    lines = [
        f"records={len(records)}",
        f"active={active}",
        f"score_sum={score_sum:.2f}",
        f"unique_tags={len(tags)}",
        f"note_codepoints={note_cp}",
    ]
    lines += [f"city={name} {count}" for name, count in top]
    print("\n".join(lines))


if __name__ == "__main__":
    main()
