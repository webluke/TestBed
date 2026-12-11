"""Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.

os.walk lists both trees; hashlib.sha256 hashes every file in 64 KiB chunks. Paths are compared
with "/" separators and sorted by their UTF-8 bytes. Files to copy are copied with shutil.copyfile
(content only), creating directories under the output folder as needed.
"""
import hashlib
import os
import shutil
import sys

CHUNK = 64 * 1024


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(CHUNK):
            h.update(chunk)
    return h.hexdigest()


def scan(root: str) -> dict[str, str]:
    """Relative path ("/"-separated) -> SHA-256 hex of every regular file under root."""
    out = {}
    for dirpath, _dirs, files in os.walk(root):
        rel_dir = os.path.relpath(dirpath, root).replace(os.sep, "/")
        for name in files:
            rel = name if rel_dir == "." else f"{rel_dir}/{name}"
            out[rel] = sha256_file(os.path.join(dirpath, name))
    return out


def main() -> None:
    src_root, dst_root, out_root = sys.argv[1:4]
    src = scan(src_root)
    dst = scan(dst_root)

    copy = delete = same = 0
    copied_bytes = 0
    plan = []
    for rel in sorted(src.keys() | dst.keys(), key=lambda p: p.encode("utf-8")):
        if rel not in src:
            plan.append(f"DELETE\t{rel}\t{dst[rel]}")
            delete += 1
        elif rel in dst and dst[rel] == src[rel]:
            plan.append(f"SAME\t{rel}\t{src[rel]}")
            same += 1
        else:
            plan.append(f"COPY\t{rel}\t{src[rel]}")
            copy += 1
            target = os.path.join(out_root, *rel.split("/"))
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copyfile(os.path.join(src_root, *rel.split("/")), target)
            copied_bytes += os.path.getsize(target)
    os.makedirs(out_root, exist_ok=True)       # exists even if nothing was copied
    summary = [f"src_files={len(src)}", f"dst_files={len(dst)}", f"copy={copy}", f"delete={delete}",
               f"same={same}", f"copied_bytes={copied_bytes}"]
    sys.stdout.write("\n".join(summary + plan) + "\n")


if __name__ == "__main__":
    main()
