#!/bin/sh
# Builds the pinned third-party libraries of the Fortran third-party variant (project-local;
# nothing system-wide). Run from anywhere:
#
#   sh languages/fortran/deps/install.sh          # Windows: Git Bash
#
# Downloads (versions and SHA-256 below) into build/deps/dl:
#   fpm 0.14.0 (Fortran Package Manager, a single prebuilt binary)
#   json-fortran 9.3.1, csv-fortran 4.0.1 (source tarballs of the release tags)
# fpm compiles each library with the same gfortran the stdlib rows use (winlibs on Windows) and
# -O2, and the static library and its .mod files are copied into build/deps/fortran/<os>/lib and
# build/deps/fortran/<os>/include, which the variant's build command uses.
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) HOST_OS=windows ;;
  Darwin) HOST_OS=darwin ;;
  *) HOST_OS=linux ;;
esac
PREFIX="$ROOT/build/deps/fortran/$HOST_OS"
DL="$ROOT/build/deps/dl"
WORK="$ROOT/build/deps/fortran/work-$HOST_OS"
mkdir -p "$PREFIX/bin" "$PREFIX/lib" "$PREFIX/include" "$DL"
rm -rf "$WORK"
mkdir -p "$WORK"

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# fetch <file> <url> <sha256>
fetch() {
  if [ ! -f "$DL/$1" ]; then curl -sSfL -o "$DL/$1.part" "$2" && mv "$DL/$1.part" "$DL/$1"; fi
  got=$(sha256 "$DL/$1")
  if [ "$got" != "$3" ]; then echo "checksum mismatch for $1: $got" >&2; exit 1; fi
}

FPM_URL=https://github.com/fortran-lang/fpm/releases/download/v0.14.0
case "$HOST_OS-$(uname -m)" in
  windows-*)
    W="$HOME/scoop/apps/mingw-winlibs/current/bin"
    PATH="$W:$PATH"; export PATH
    FC="$W/gfortran.exe"
    FPM_BIN=fpm-0.14.0-windows-x86_64-gcc-14.exe
    FPM_SHA=d6028f732093e64fc8d16939ed5d9ec71adf25ea89a74dfe2540238366f3769e
    FPM="$PREFIX/bin/fpm.exe" ;;
  darwin-arm64)
    FC=$(command -v gfortran || echo /opt/homebrew/bin/gfortran)
    FPM_BIN=fpm-0.14.0-macos-arm64-gcc-14
    FPM_SHA=e5abc557c79f166fbb8329b17c0f59ac2d347be94e1cdb0bd46056885c26a902
    FPM="$PREFIX/bin/fpm" ;;
  darwin-*)
    FC=$(command -v gfortran || echo /usr/local/bin/gfortran)
    FPM_BIN=fpm-0.14.0-macos-x86_64-gcc-14
    FPM_SHA=88a346b7bf49e8b0d0e2aa43fe42ad8d8d28e31a23d4d43a8b53d9131a4848b1
    FPM="$PREFIX/bin/fpm" ;;
  *)
    FC=$(command -v gfortran)
    FPM_BIN=fpm-0.14.0-linux-x86_64-gcc-14
    FPM_SHA=8dbc48ce5491cb862cfc1ec8740dcb2da0ec1555db079ace31a01b3a6e6f3437
    FPM="$PREFIX/bin/fpm" ;;
esac
fetch "$FPM_BIN" "$FPM_URL/$FPM_BIN" "$FPM_SHA"
cp "$DL/$FPM_BIN" "$FPM"
chmod +x "$FPM"

fetch json-fortran-9.3.1.tar.gz https://github.com/jacobwilliams/json-fortran/archive/refs/tags/9.3.1.tar.gz \
  301a8d205bc7510b21c731130c30babd552c33e3f20568ce732b5e165b1f7a86
fetch csv-fortran-4.0.1.tar.gz https://github.com/jacobwilliams/csv-fortran/archive/refs/tags/4.0.1.tar.gz \
  2ff55ab0bf40e69050b6553d807e4e1107bbba63507451f5c273e2d12991b07b

# build <tarball> <dir>: the library target only (no apps, examples or tests), with -O2.
build() {
  tar -xzf "$DL/$1" -C "$WORK"
  (cd "$WORK/$2" &&
    rm -rf app example test &&
    "$FPM" build --compiler "$FC" --flag "-O2" &&
    find build -path '*dependencies*' -prune -o -name '*.a' -print | while read -r a; do cp "$a" "$PREFIX/lib/"; done &&
    find build -path '*dependencies*' -prune -o -name '*.mod' -print | while read -r m; do cp "$m" "$PREFIX/include/"; done)
}
build json-fortran-9.3.1.tar.gz json-fortran-9.3.1
build csv-fortran-4.0.1.tar.gz csv-fortran-4.0.1
rm -rf "$WORK"
ls "$PREFIX/lib"
echo "Fortran third-party libraries installed in $PREFIX"
