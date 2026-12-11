"""Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.

os.scandir returns each entry's type (and on Windows its size) without an extra system call;
entry.stat() falls back to one where needed. Recursion uses an explicit stack.
"""
import os
import sys


def extension(name: str) -> str:
    dot = name.rfind(".")
    if dot <= 0 or dot == len(name) - 1:
        return "(none)"
    return name[dot + 1:].lower()


def main() -> None:
    root = sys.argv[1]
    dirs = files = total = empty = non_ascii = max_depth = 0
    largest = ("", -1)
    by_ext: dict[str, list[int]] = {}
    stack = [(root, "", 0)]
    while stack:
        path, rel, depth = stack.pop()
        has_entries = False
        with os.scandir(path) as it:
            for entry in it:
                has_entries = True
                name = entry.name
                child_rel = f"{rel}/{name}" if rel else name
                d = depth + 1
                max_depth = max(max_depth, d)
                if not name.isascii():
                    non_ascii += 1
                if entry.is_dir(follow_symlinks=False):
                    dirs += 1
                    stack.append((entry.path, child_rel, d))
                else:
                    files += 1
                    size = entry.stat(follow_symlinks=False).st_size
                    total += size
                    agg = by_ext.setdefault(extension(name), [0, 0])
                    agg[0] += 1
                    agg[1] += size
                    if size > largest[1]:
                        largest = (child_rel, size)
        if not has_entries and rel:
            empty += 1

    out = [f"dirs={dirs}", f"files={files}", f"bytes={total}", f"empty_dirs={empty}",
           f"non_ascii={non_ascii}", f"max_depth={max_depth}", f"largest={largest[0]} {largest[1]}"]
    for ext, (n, b) in sorted(by_ext.items(), key=lambda kv: (-kv[1][1], kv[0]))[:10]:
        out.append(f"ext={ext} {n} {b}")
    print("\n".join(out))


if __name__ == "__main__":
    main()
