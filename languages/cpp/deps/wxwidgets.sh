#!/bin/sh
# Installs wxWidgets 3.3.4 for the C++ gui-wx variant into build/wx/3.3.4/<os>. Run from anywhere:
#
#   sh languages/cpp/deps/wxwidgets.sh          # Windows: Git Bash
#
# Windows: the wxWidgets project's own prebuilt MSVC binaries (vc14x_x64: headers, the Dev archive
# with the import libraries and setup.h, the ReleaseDLL archive), unpacked with 7-Zip. The build
# links the DLLs dynamically and copies base, net and core next to each program.
# macOS and Linux: the source release built with CMake as static libraries (Release; the bundled
# copies of libpng, libjpeg, libtiff, libwebp, zlib, expat, PCRE2 and NanoSVG, no samples, tests or demos), installed
# with its wx-config script, which the build lines call for the flags. macOS builds wxOSX/Cocoa
# with the SDK alone. Linux builds wxGTK, which needs the GTK 3 development package (libgtk-3-dev)
# and, for wxWebRequest, libcurl's (libcurl4-openssl-dev); both are on the approved list (2026-12-12)
# and the script stops on Linux if either is missing.
# CMake on macOS and Linux: the pinned PyPI wheel cmake==4.5.1 in build/deps/cpp/cmake-<os> (shared
# with opencv.sh and drogon.sh).
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) HOST_OS=windows ;;
  Darwin) HOST_OS=darwin ;;
  *) HOST_OS=linux ;;
esac
V=3.3.4
PREFIX="$ROOT/build/wx/$V/$HOST_OS"
DL="$ROOT/build/deps/dl"
WORK="$ROOT/build/wx/work-$HOST_OS"
URL="https://github.com/wxWidgets/wxWidgets/releases/download/v$V"
mkdir -p "$DL"

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fetch() {
  if [ ! -f "$DL/$1" ]; then curl -sSfL -o "$DL/$1.part" "$URL/$1" && mv "$DL/$1.part" "$DL/$1"; fi
  got=$(sha256 "$DL/$1")
  if [ "$got" != "$2" ]; then echo "checksum mismatch for $1: $got" >&2; exit 1; fi
}

if [ -f "$PREFIX/.done-$V" ]; then echo "wxWidgets $V already installed in $PREFIX"; exit 0; fi

if [ "$HOST_OS" = windows ]; then
  fetch wxWidgets-$V-headers.7z 8fd1cf657c3e8999a2e305604383bccb43bd8b766c86c379b411d2174b1402ef
  fetch wxMSW-${V}_vc14x_x64_Dev.7z 11cf9e49ec867063ab9011239d76be2c4c736124e61171c5ce4c983aaa0b549e
  fetch wxMSW-${V}_vc14x_x64_ReleaseDLL.7z d9bf482cded63f2f5b02603cfe5218cff413e1ff36876c1e9ea5a94286439936
  rm -rf "$PREFIX"
  mkdir -p "$PREFIX"
  for a in wxWidgets-$V-headers.7z wxMSW-${V}_vc14x_x64_Dev.7z wxMSW-${V}_vc14x_x64_ReleaseDLL.7z; do
    7z x -y -o"$PREFIX" "$DL/$a" >/dev/null
  done
  touch "$PREFIX/.done-$V"
  echo "wxWidgets $V installed in $PREFIX"
  exit 0
fi

if [ "$HOST_OS" = linux ] && ! pkg-config --exists gtk+-3.0 libcurl; then
  echo "wxGTK needs libgtk-3-dev and libcurl4-openssl-dev: sudo apt install libgtk-3-dev libcurl4-openssl-dev" >&2
  exit 1
fi

fetch wxWidgets-$V.tar.bz2 815c16cafa4fcbfcf25c5c0a3418309c62257b8a3b6f91d85a1367a134f98c98
CM="$ROOT/build/deps/cpp/cmake-$HOST_OS"
if [ ! -x "$CM/bin/cmake" ]; then
  rm -rf "$CM"
  python3 -m pip install -q --target "$CM/site" cmake==4.5.1
  mkdir -p "$CM/bin"
  printf '#!/bin/sh\nPYTHONPATH="%s" exec python3 -c "import sys, cmake; sys.argv[0] = \\"cmake\\"; sys.exit(cmake.cmake())" "$@"\n' "$CM/site" > "$CM/bin/cmake"
  chmod +x "$CM/bin/cmake"
fi
CMAKE="$CM/bin/cmake"
if [ "$HOST_OS" = darwin ]; then CC=clang; CXX=clang++; else CC=gcc; CXX=g++; fi

rm -rf "$WORK" "$PREFIX"
mkdir -p "$WORK"
cd "$WORK"
tar -xjf "$DL/wxWidgets-$V.tar.bz2"
"$CMAKE" -G "Unix Makefiles" -S wxWidgets-$V -B b \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=$CC -DCMAKE_CXX_COMPILER=$CXX -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DwxBUILD_SHARED=OFF -DwxBUILD_SAMPLES=OFF -DwxBUILD_TESTS=OFF -DwxBUILD_DEMOS=OFF -DwxBUILD_BENCHMARKS=OFF \
  -DwxUSE_LIBPNG=builtin -DwxUSE_LIBJPEG=builtin -DwxUSE_LIBTIFF=builtin -DwxUSE_ZLIB=builtin \
  -DwxUSE_EXPAT=builtin -DwxUSE_REGEX=builtin -DwxUSE_LIBWEBP=builtin -DwxUSE_NANOSVG=builtin \
  -DwxUSE_WEBVIEW=OFF -DwxUSE_MEDIACTRL=OFF -DwxUSE_OPENGL=OFF -DwxUSE_STC=OFF -DwxUSE_WEBREQUEST=ON
"$CMAKE" --build b --parallel 8
"$CMAKE" --install b
cd "$ROOT"
rm -rf "$WORK"
touch "$PREFIX/.done-$V"
echo "wxWidgets $V installed in $PREFIX"
