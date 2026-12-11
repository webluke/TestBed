#!/bin/sh
# Installs the pinned third-party libraries of the C++ third-party variants (project-local;
# nothing system-wide). Run from anywhere:
#
#   sh languages/cpp/deps/install.sh          # Windows: Git Bash
#
# Header-only libraries, vendored into build/deps/cpp/include (versions and SHA-256 below):
#   cpp-httplib 0.70.0          httplib.h               (web-cpp-httplib, net-cpp-httplib)
#   nlohmann/json 3.12.0        nlohmann/json.hpp       (data-nlohmann-csvparser)
#   vincentlaucsb/csv-parser 5.9.1  csv.hpp             (data-nlohmann-csvparser)
# Qt 6.12.1 (gui-qt), qtbase only (Core, Gui, Widgets, Network), into build/qt/6.12.1/<arch>:
#   aqtinstall 3.3.0 in a venv under build/deps/cpp/ on Linux (linux_gcc_64, + its ICU archive)
#   and macOS (clang_64). On Windows aqtinstall 3.3.0 cannot read Qt's per-arch repository
#   layout, so qt_windows.py fetches the same qtbase archive (msvc2022_64) and checks it.
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) HOST_OS=windows ;;
  Darwin) HOST_OS=darwin ;;
  *) HOST_OS=linux ;;
esac
INC="$ROOT/build/deps/cpp/include"
DL="$ROOT/build/deps/dl"
mkdir -p "$INC/nlohmann" "$DL"

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# fetch <file> <url> <sha256>
fetch() {
  if [ ! -f "$DL/$1" ]; then curl -sSfL -o "$DL/$1.part" "$2" && mv "$DL/$1.part" "$DL/$1"; fi
  got=$(sha256 "$DL/$1")
  if [ "$got" != "$3" ]; then echo "checksum mismatch for $1: $got" >&2; exit 1; fi
}

fetch httplib-0.70.0.h https://raw.githubusercontent.com/yhirose/cpp-httplib/v0.70.0/httplib.h \
  afeedaf2711c84793bfd09c9a20abf1b67747163f9b0be72f860e93de8ddba55
fetch nlohmann-json-3.12.0.hpp https://github.com/nlohmann/json/releases/download/v3.12.0/json.hpp \
  aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63
fetch csv-parser-5.9.1.hpp https://github.com/vincentlaucsb/csv-parser/releases/download/v5.9.1/csv.hpp \
  8e9ecc9407246c82facf98a73fcd8f3194b7b8caef74287789cfa67a53028ca7
cp "$DL/httplib-0.70.0.h" "$INC/httplib.h"
cp "$DL/nlohmann-json-3.12.0.hpp" "$INC/nlohmann/json.hpp"
cp "$DL/csv-parser-5.9.1.hpp" "$INC/csv.hpp"

# ---- Qt 6.12.1 ---------------------------------------------------------------------------
QT="$ROOT/build/qt"
VENV="$ROOT/build/deps/cpp/venv-aqt-$HOST_OS"
if [ "$HOST_OS" = windows ]; then PY="$VENV/Scripts/python"; else PY="$VENV/bin/python"; fi
if ! "$PY" -c "import aqt" 2>/dev/null; then
  rm -rf "$VENV"
  if [ "$HOST_OS" = windows ]; then python -m venv "$VENV"; else python3 -m venv "$VENV" >/dev/null 2>&1 || true; fi
  if "$PY" -m pip --version >/dev/null 2>&1; then
    "$PY" -m pip install -q aqtinstall==3.3.0
  else
    # No venv module (Ubuntu without python3-venv): install aqtinstall into a project-local
    # folder with the system pip instead and run it from there.
    rm -rf "$VENV"
    python3 -m pip install -q --target "$VENV/site" aqtinstall==3.3.0
    mkdir -p "$VENV/bin"
    printf '#!/bin/sh\nPYTHONPATH="%s" exec python3 "$@"\n' "$VENV/site" > "$PY"
    chmod +x "$PY"
  fi
fi
case "$HOST_OS" in
  windows)
    [ -f "$QT/6.12.1/msvc2022_64/bin/Qt6Core.dll" ] ||
      "$PY" "$HERE/qt_windows.py" 6.12.1 "$QT" 7e96dac9569f350c4e328be9f4a53ed18175ebfeec3e997cdd16832582ceb71e ;;
  darwin)
    [ -d "$QT/6.12.1/macos/lib/QtCore.framework" ] ||
      "$PY" -m aqt install-qt mac desktop 6.12.1 clang_64 --outputdir "$QT" --archives qtbase ;;
  *)
    [ -f "$QT/6.12.1/gcc_64/lib/libQt6Core.so.6" ] ||
      "$PY" -m aqt install-qt linux desktop 6.12.1 linux_gcc_64 --outputdir "$QT" --archives qtbase icu ;;
esac
echo "C++ third-party libraries installed in $INC and $QT"
