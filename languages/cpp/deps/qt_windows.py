"""Fetches Qt's qtbase archive for Windows (MSVC 2022, x64) from the official Qt repository and
unpacks it, as `aqt install-qt windows desktop <ver> win64_msvc2022_64 --archives qtbase` would.

aqtinstall 3.3.0 (the latest release) cannot read the per-arch repository layout Qt uses for
Windows since 6.8 (qt6_6121/qt6_6121_msvc2022_64/Updates.xml), so this does the same three steps
by hand: download the archive named in that Updates.xml, check it against the pinned SHA-256 (and
the repository's .sha1), extract it with py7zr (installed in the same venv as a dependency of
aqtinstall). Usage: python qt_windows.py <version> <outputdir> <sha256>
"""
import hashlib
import pathlib
import sys
import urllib.request

import py7zr

version, outdir, want_sha256 = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
tag = version.replace(".", "")
pkg = f"qt.qt6.{tag}.win64_msvc2022_64"
base = f"https://download.qt.io/online/qtsdkrepository/windows_x86/desktop/qt6_{tag}/qt6_{tag}_msvc2022_64"

import xml.etree.ElementTree as ET
updates = ET.fromstring(urllib.request.urlopen(f"{base}/Updates.xml").read())
for p in updates.findall("PackageUpdate"):
    if p.findtext("Name") == pkg:
        pkg_version = p.findtext("Version")
        archive = next(a.strip() for a in p.findtext("DownloadableArchives").split(",") if a.strip().startswith("qtbase-"))
        break
else:
    sys.exit(f"{pkg} not in Updates.xml")

dl = outdir / "dl"
dl.mkdir(parents=True, exist_ok=True)
file = dl / archive
url = f"{base}/{pkg}/{pkg_version}{archive}"
if not file.exists():
    print("downloading", url)
    urllib.request.urlretrieve(url, file.with_suffix(".part"))
    file.with_suffix(".part").rename(file)
data = file.read_bytes()
sha1 = urllib.request.urlopen(url + ".sha1").read().decode().split()[0]
if hashlib.sha1(data).hexdigest() != sha1:
    sys.exit(f"SHA-1 mismatch for {archive}")
if hashlib.sha256(data).hexdigest() != want_sha256:
    sys.exit(f"SHA-256 mismatch for {archive}: {hashlib.sha256(data).hexdigest()}")
target = outdir / version / "msvc2022_64"
target.mkdir(parents=True, exist_ok=True)
with py7zr.SevenZipFile(file) as z:
    z.extractall(target)
print("Qt", version, "qtbase unpacked into", target)
