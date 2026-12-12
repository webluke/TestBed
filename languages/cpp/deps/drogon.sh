#!/bin/sh
# Builds Drogon 1.9.14 (with trantor 1.5.29 and jsoncpp 1.9.8; static) for the C++ web-drogon
# variant into build/drogon/<os>, with the same compiler as the stdlib C++ default row (winlibs
# g++ on Windows, g++ on Linux, Apple clang++ on macOS). Run from anywhere:
#
#   sh languages/cpp/deps/drogon.sh          # Windows: Git Bash
#
# Drogon's release archive leaves its trantor submodule empty, so trantor's own release archive is
# unpacked into it and built with Drogon (USE_SUBMODULE). Only the HTTP server is built: no ORM,
# no drogon_ctl, no examples, no Brotli, no YAML config, no c-ares, no TLS (trantor
# TRANTOR_USE_TLS=none). Drogon needs jsoncpp and zlib, both built here as static libraries
# (USE_STATIC_LIBS_ONLY; the macOS SDK has no static libz). It also needs a UUID library: the
# system uuid-dev on Linux (already on the WSL machine; not on the approved list yet), libSystem
# on macOS, Rpcrt4 on Windows.
# CMake: winlibs' cmake and ninja on Windows; on Linux and macOS the pinned PyPI wheel
# cmake==4.5.1 in build/deps/cpp/cmake-<os> (installed by opencv.sh, or here if it is missing).
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) HOST_OS=windows ;;
  Darwin) HOST_OS=darwin ;;
  *) HOST_OS=linux ;;
esac
PREFIX="$ROOT/build/drogon/$HOST_OS"
DL="$ROOT/build/deps/dl"
WORK="$ROOT/build/drogon/work-$HOST_OS"
mkdir -p "$DL"

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fetch() {
  if [ ! -f "$DL/$1" ]; then curl -sSfL -o "$DL/$1.part" "$2" && mv "$DL/$1.part" "$DL/$1"; fi
  got=$(sha256 "$DL/$1")
  if [ "$got" != "$3" ]; then echo "checksum mismatch for $1: $got" >&2; exit 1; fi
}

if [ -f "$PREFIX/.done-1.9.14" ]; then echo "Drogon 1.9.14 already built in $PREFIX"; exit 0; fi
fetch drogon-1.9.14.tar.gz https://github.com/drogonframework/drogon/archive/refs/tags/v1.9.14.tar.gz \
  3831bfae74eb6b47965a424e5c9d593d5efa31e9f7e6a5e02d4754039facff5e
fetch trantor-1.5.29.tar.gz https://github.com/an-tao/trantor/archive/refs/tags/v1.5.29.tar.gz \
  0e6b9cc32720cbca61ac2e04d4d9b8e1afac3f4007b5978a91461d3eb21d653b
fetch jsoncpp-1.9.8.tar.gz https://github.com/open-source-parsers/jsoncpp/archive/refs/tags/1.9.8.tar.gz \
  51828cf3574281d2b79ec2a1c56a9e4c20cc1103711321ea96384cffb8d2d904
fetch zlib-1.4.tar.gz https://github.com/madler/zlib/releases/download/v1.4/zlib-1.4.tar.gz \
  02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584

case "$HOST_OS" in
  windows)
    W="$HOME/scoop/apps/mingw-winlibs/current/bin"
    PATH="$W:$PATH"; export PATH
    CMAKE="$W/cmake.exe"; GEN="Ninja"
    CC="$W/gcc.exe"; CXX="$W/g++.exe" ;;
  *)
    CM="$ROOT/build/deps/cpp/cmake-$HOST_OS"
    if [ ! -x "$CM/bin/cmake" ]; then
      rm -rf "$CM"
      python3 -m pip install -q --target "$CM/site" cmake==4.5.1
      mkdir -p "$CM/bin"
      printf '#!/bin/sh\nPYTHONPATH="%s" exec python3 -c "import sys, cmake; sys.argv[0] = \\"cmake\\"; sys.exit(cmake.cmake())" "$@"\n' "$CM/site" > "$CM/bin/cmake"
      chmod +x "$CM/bin/cmake"
    fi
    CMAKE="$CM/bin/cmake"; GEN="Unix Makefiles"
    if [ "$HOST_OS" = darwin ]; then CC=clang; CXX=clang++; else CC=gcc; CXX=g++; fi ;;
esac
COMMON="-DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=$CC -DCMAKE_CXX_COMPILER=$CXX -DCMAKE_INSTALL_PREFIX=$PREFIX -DCMAKE_PREFIX_PATH=$PREFIX -DBUILD_SHARED_LIBS=OFF"
# trantor builds with -Werror; Apple clang 21 warns about an ignored [[nodiscard]] result in
# trantor/utils/TaskQueue.h, so on macOS that one warning stays a warning.
if [ "$HOST_OS" = darwin ]; then COMMON="$COMMON -DCMAKE_CXX_FLAGS=-Wno-error=unused-result"; fi

rm -rf "$WORK"
mkdir -p "$WORK"
cd "$WORK"
for a in drogon-1.9.14 trantor-1.5.29 jsoncpp-1.9.8; do tar -xzf "$DL/$a.tar.gz"; done
rmdir drogon-1.9.14/trantor && mv trantor-1.5.29 drogon-1.9.14/trantor

# shellcheck disable=SC2086
tar -xzf "$DL/zlib-1.4.tar.gz"
"$CMAKE" -G "$GEN" -S zlib-1.4 -B b-zlib $COMMON -DZLIB_BUILD_SHARED=OFF -DZLIB_BUILD_TESTING=OFF
"$CMAKE" --build b-zlib --parallel 8
"$CMAKE" --install b-zlib
ZLIB_A=$(ls "$PREFIX"/lib/libz*.a)            # libzs.a on Windows, libz.a elsewhere
ZLIB_ARGS="-DZLIB_LIBRARY=$ZLIB_A -DZLIB_INCLUDE_DIR=$PREFIX/include"
"$CMAKE" -G "$GEN" -S jsoncpp-1.9.8 -B b-jsoncpp $COMMON -DJSONCPP_WITH_TESTS=OFF -DJSONCPP_WITH_POST_BUILD_UNITTEST=OFF \
  -DJSONCPP_WITH_PKGCONFIG_SUPPORT=OFF -DBUILD_OBJECT_LIBS=OFF -DBUILD_STATIC_LIBS=ON
"$CMAKE" --build b-jsoncpp --parallel 8
"$CMAKE" --install b-jsoncpp
"$CMAKE" -G "$GEN" -S drogon-1.9.14 -B b-drogon $COMMON $ZLIB_ARGS -DCMAKE_CXX_STANDARD=20 -DUSE_SUBMODULE=ON \
  -DBUILD_CTL=OFF -DBUILD_EXAMPLES=OFF -DBUILD_ORM=OFF -DBUILD_BROTLI=OFF -DBUILD_YAML_CONFIG=OFF \
  -DBUILD_TESTING=OFF -DBUILD_DOC=OFF -DBUILD_C-ARES=OFF -DTRANTOR_USE_TLS=none -DUSE_STATIC_LIBS_ONLY=ON
"$CMAKE" --build b-drogon --parallel 8
"$CMAKE" --install b-drogon
cd "$ROOT"
rm -rf "$WORK"
touch "$PREFIX/.done-1.9.14"
find "$PREFIX" -name '*.a' | sed "s|$PREFIX/||"
echo "Drogon 1.9.14 installed in $PREFIX"
