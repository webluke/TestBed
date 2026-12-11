"""Installs one third-party variant's pinned packages into a project-local folder.

    python install.py <requirements.txt> <target folder>

This is the build step of the Python third-party variants (lang.json). It runs
`pip install --no-deps --only-binary=:all: --target` with the exact versions in the requirements
file, which lists every package including the transitive ones, so nothing is resolved at install
time. A stamp file records what was installed (requirements text, interpreter version, platform);
when it matches, the step returns at once, so only the first task of a variant pays for the
install. The folder is put on sys.path by the variant's run line; the stdlib rows never see it.
Standard library only.
"""
import hashlib
import os
import platform
import shutil
import subprocess
import sys


def main() -> int:
    req, target = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    with open(req, "rb") as f:
        text = f.read()
    stamp = hashlib.sha256(text + sys.version.encode() + sys.platform.encode()
                           + platform.machine().encode()).hexdigest()
    stamp_file = os.path.join(target, ".installed")
    try:
        with open(stamp_file, encoding="ascii") as f:
            if f.read().strip() == stamp:
                return 0
    except OSError:
        pass
    tmp = target + ".tmp"
    shutil.rmtree(tmp, ignore_errors=True)
    cmd = [sys.executable, "-m", "pip", "install", "--disable-pip-version-check", "--no-input",
           "--no-deps", "--only-binary=:all:", "--target", tmp, "-r", req]
    if subprocess.run(cmd).returncode != 0:
        return 1
    shutil.rmtree(target, ignore_errors=True)
    os.replace(tmp, target)
    with open(stamp_file, "w", encoding="ascii") as f:
        f.write(stamp + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
