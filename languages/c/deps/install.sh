#!/bin/sh
# Installs the pinned third-party libraries of the C third-party variants into
# build/deps/c/<os>/ (project-local; nothing system-wide). Run from anywhere:
#
#   sh languages/c/deps/install.sh            # Windows: Git Bash, with winlibs gcc on PATH
#
# What it installs (versions and SHA-256 are pinned below):
#   cJSON 1.7.19        the two source files, compiled into each json build      (data-cjson-pcre2)
#   PCRE2 10.49         static libpcre2-8 with JIT (CMake on Windows, configure elsewhere)
#   libmicrohttpd 1.0.11 shared library (LGPL: linked dynamically), no TLS       (web-libmicrohttpd)
#   libcurl 8.24.0      Windows only: the official curl-for-win build (DLL)      (net-libcurl)
#                       Linux uses the system libcurl4-openssl-dev, macOS the SDK's libcurl.
#   libvips 8.19.0      Windows only: vips-dev-x64-all-8.19.0.zip (build-win64-mxe; the "web" builds
#                       have no PPM loader), and the 48 DLLs libvips-42.dll loads are copied into
#                       vips/runtime, which the build deploys next to the .exe            (image-libvips)
#                       Linux uses the system libvips-dev, macOS Homebrew vips.
# GTK 4 (gui-gtk4) is a system install: MSYS2 UCRT64 on Windows, Homebrew on macOS, apt on Linux.
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) HOST_OS=windows ;;
  Darwin) HOST_OS=darwin ;;
  *) HOST_OS=linux ;;
esac
PREFIX="$ROOT/build/deps/c/$HOST_OS"
DL="$ROOT/build/deps/dl"
WORK="$ROOT/build/deps/c/work-$HOST_OS"
mkdir -p "$PREFIX" "$DL" "$WORK"

if [ "$HOST_OS" = windows ]; then
  # The variants build with the winlibs MinGW-w64 gcc (UCRT) that config/local.json puts first.
  W="$HOME/scoop/apps/mingw-winlibs/current/bin"
  [ -x "$W/gcc.exe" ] && PATH="$W:$PATH"
  CC=gcc
  # Strawberry Perl's pkg-config script may come first on PATH and does not run under Git Bash.
  PKG_CONFIG="$W/pkgconf.exe"; export PKG_CONFIG
  CMAKE_GEN="MinGW Makefiles"
  MAKE=mingw32-make
  JOBS=8
else
  CC=${CC:-cc}
  CMAKE_GEN="Unix Makefiles"
  MAKE=make
  JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
fi

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# fetch <file> <url> <sha256>
fetch() {
  if [ ! -f "$DL/$1" ]; then curl -sSfL -o "$DL/$1.part" "$2" && mv "$DL/$1.part" "$DL/$1"; fi
  got=$(sha256 "$DL/$1")
  if [ "$got" != "$3" ]; then echo "checksum mismatch for $1: $got" >&2; exit 1; fi
}

fetch cJSON-1.7.19.tar.gz https://github.com/DaveGamble/cJSON/archive/refs/tags/v1.7.19.tar.gz \
  7fa616e3046edfa7a28a32d5f9eacfd23f92900fe1f8ccd988c1662f30454562
fetch pcre2-10.49.tar.gz https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.49/pcre2-10.49.tar.gz \
  929f0b20e62879252a15886b06c89f1edef61a363cbd5826fb041080a5e557ae
fetch libmicrohttpd-1.0.11.tar.gz https://ftp.gnu.org/gnu/libmicrohttpd/libmicrohttpd-1.0.11.tar.gz \
  f227a044b75688e449b58ddedf0582255cc562899ff69f173a8ef76439744b4e

# ---- cJSON: vendored source --------------------------------------------------------------
if [ ! -f "$PREFIX/cjson/cJSON.c" ]; then
  rm -rf "$WORK/cJSON-1.7.19" && tar -xzf "$DL/cJSON-1.7.19.tar.gz" -C "$WORK"
  mkdir -p "$PREFIX/cjson"
  cp "$WORK/cJSON-1.7.19/cJSON.c" "$WORK/cJSON-1.7.19/cJSON.h" "$WORK/cJSON-1.7.19/LICENSE" "$PREFIX/cjson/"
fi

# ---- PCRE2: static library, 8-bit, JIT ---------------------------------------------------
if [ ! -f "$PREFIX/lib/libpcre2-8.a" ]; then
  rm -rf "$WORK/pcre2-10.49" "$WORK/pcre2-build" && tar -xzf "$DL/pcre2-10.49.tar.gz" -C "$WORK"
  if [ "$HOST_OS" = windows ]; then
    cmake -S "$WORK/pcre2-10.49" -B "$WORK/pcre2-build" -G "$CMAKE_GEN" \
      -DCMAKE_C_COMPILER="$CC" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON -DPCRE2_BUILD_PCRE2_8=ON \
      -DPCRE2_BUILD_PCRE2_16=OFF -DPCRE2_BUILD_PCRE2_32=OFF -DPCRE2_SUPPORT_JIT=ON \
      -DPCRE2_BUILD_PCRE2GREP=OFF -DPCRE2_BUILD_TESTS=OFF -DPCRE2_SUPPORT_LIBBZ2=OFF \
      -DPCRE2_SUPPORT_LIBZ=OFF -DPCRE2_SUPPORT_LIBEDIT=OFF -DPCRE2_SUPPORT_LIBREADLINE=OFF
    cmake --build "$WORK/pcre2-build" -j "$JOBS"
    cmake --install "$WORK/pcre2-build"
  else
    # Linux/macOS: the release tarball's own configure script (no CMake needed).
    (
      cd "$WORK/pcre2-10.49"
      CC="$CC" CFLAGS="-O2 -fPIC" ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" --disable-shared \
        --enable-static --enable-pcre2-8 --disable-pcre2-16 --disable-pcre2-32 --enable-jit \
        --disable-pcre2grep-libz --disable-pcre2grep-libbz2 >configure.log 2>&1 || { tail -30 configure.log; exit 1; }
      $MAKE -j "$JOBS" >make.log 2>&1 || { tail -40 make.log; exit 1; }
      $MAKE install >install.log 2>&1 || { tail -40 install.log; exit 1; }
    )
  fi
  [ -f "$PREFIX/lib/libpcre2-8.a" ] || { echo "PCRE2: libpcre2-8.a not installed" >&2; exit 1; }
fi

# ---- libmicrohttpd: shared library, no HTTPS ---------------------------------------------
case "$HOST_OS" in windows) MHD_LIB="$PREFIX/bin/libmicrohttpd-12.dll" ;; darwin) MHD_LIB="$PREFIX/lib/libmicrohttpd.dylib" ;; *) MHD_LIB="$PREFIX/lib/libmicrohttpd.so" ;; esac
if [ ! -f "$MHD_LIB" ]; then
  rm -rf "$WORK/libmicrohttpd-1.0.11" && tar -xzf "$DL/libmicrohttpd-1.0.11.tar.gz" -C "$WORK"
  (
    cd "$WORK/libmicrohttpd-1.0.11"
    HOSTARG=
    [ "$HOST_OS" = windows ] && HOSTARG="--build=x86_64-w64-mingw32 --host=x86_64-w64-mingw32"
    # shellcheck disable=SC2086
    # -std=gnu17: GCC 15+ defaults to C23, which this release's configure checks get wrong.
    # ac_cv_use_ms_lib_tool=no: do not also make an MSVC import library with a "lib" found on PATH.
    CC="$CC" CFLAGS="-O2 -std=gnu17" ac_cv_use_ms_lib_tool=no ./configure $HOSTARG --prefix="$PREFIX" --libdir="$PREFIX/lib" --enable-shared --disable-static \
      --disable-https --disable-doc --disable-examples --disable-tools --disable-curl \
      --disable-nls --without-gnutls >configure.log 2>&1 || { tail -30 configure.log; exit 1; }
    # Native mingw32-make expands $(SHELL) to "C:/Program Files/Git/...", which breaks the libtool
    # call; run libtool through plain "sh" instead (harmless elsewhere).
    $MAKE -j "$JOBS" 'LIBTOOL=sh $(top_builddir)/libtool' >make.log 2>&1 || { tail -40 make.log; exit 1; }
    $MAKE 'LIBTOOL=sh $(top_builddir)/libtool' install >install.log 2>&1 || { tail -40 install.log; exit 1; }
  )
fi

# ---- libcurl (Windows only): curl-for-win ------------------------------------------------
if [ "$HOST_OS" = windows ] && [ ! -f "$PREFIX/curl/bin/libcurl-x64.dll" ]; then
  fetch curl-8.24.0_1-win64-mingw.zip https://curl.se/windows/dl-8.24.0_1/curl-8.24.0_1-win64-mingw.zip \
    12ebcfb9d525207a0857bebbaa06e7d5864cce0c862ea8b26aaa58ee70698d4a
  rm -rf "$WORK/curl-8.24.0_1-win64-mingw" && unzip -q -o "$DL/curl-8.24.0_1-win64-mingw.zip" -d "$WORK"
  rm -rf "$PREFIX/curl" && cp -r "$WORK/curl-8.24.0_1-win64-mingw" "$PREFIX/curl"
fi

# ---- libvips 8.19.0 (Windows only): the libvips project's own MinGW build -----------------
# The "all" flavour: the "web" builds (incl. -static) are configured without the PPM loader and
# saver, which the image variant uses. Its versions.json lists the bundled libraries. Only the
# DLLs libvips-42.dll loads (directly or indirectly: 48 of them) are copied into vips/runtime, which
# the variant's build copies next to the .exe. macOS uses Homebrew's vips, Linux the distro's.
if [ "$HOST_OS" = windows ] && [ ! -f "$PREFIX/vips/runtime/libvips-42.dll" ]; then
  fetch vips-dev-x64-all-8.19.0.zip \
    https://github.com/libvips/build-win64-mxe/releases/download/v8.19.0/vips-dev-x64-all-8.19.0.zip \
    93ec360ed025340fc50772a1cf708713c2b2f0031f79aaa56887073ec9ca49e9
  rm -rf "$WORK/vips-dev-8.19" && unzip -q -o "$DL/vips-dev-x64-all-8.19.0.zip" -d "$WORK"
  rm -rf "$PREFIX/vips" && cp -r "$WORK/vips-dev-8.19" "$PREFIX/vips"
  mkdir -p "$PREFIX/vips/runtime"
  todo=libvips-42.dll
  while [ -n "$todo" ]; do
    set -- $todo; d=$1; shift; todo="$*"
    [ -f "$PREFIX/vips/runtime/$d" ] && continue
    cp "$PREFIX/vips/bin/$d" "$PREFIX/vips/runtime/$d"
    for n in $("$W/objdump.exe" -p "$PREFIX/vips/bin/$d" | sed -n 's/.*DLL Name: //p' | tr -d '\r'); do
      [ -f "$PREFIX/vips/bin/$n" ] && todo="$todo $n"
    done
  done
  ls "$PREFIX/vips/runtime" | wc -l
fi

rm -rf "$WORK"
echo "C third-party libraries installed in $PREFIX"
