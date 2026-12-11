#!/bin/sh
# Builds OpenCV 5.1.0 (core, imgproc, imgcodecs only; static) for the C++ image variant into
# build/opencv/<os>, with the same compiler as the stdlib C++ default row (winlibs g++ on Windows,
# g++ on Linux, Apple clang++ on macOS). Run from anywhere:
#
#   sh languages/cpp/deps/opencv.sh          # Windows: Git Bash
#
# Every image codec except the built-in PNM one (PXM) is off, and so are IPP, OpenCL, ITT, Eigen,
# LAPACK and the parallel back-ends (the image tasks are single-threaded). core needs zlib, so
# OpenCV's bundled copy (3rdparty/zlib) is built in. CMake: winlibs' cmake on Windows; on Linux and
# macOS, where there is no system CMake, the pinned PyPI wheel cmake==4.5.1 installed into
# build/deps/cpp/cmake-<os> (project-local).
set -eu

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) HOST_OS=windows ;;
  Darwin) HOST_OS=darwin ;;
  *) HOST_OS=linux ;;
esac
PREFIX="$ROOT/build/opencv/$HOST_OS"
DL="$ROOT/build/deps/dl"
WORK="$ROOT/build/opencv/work-$HOST_OS"
mkdir -p "$DL"

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fetch() {
  if [ ! -f "$DL/$1" ]; then curl -sSfL -o "$DL/$1.part" "$2" && mv "$DL/$1.part" "$DL/$1"; fi
  got=$(sha256 "$DL/$1")
  if [ "$got" != "$3" ]; then echo "checksum mismatch for $1: $got" >&2; exit 1; fi
}

if [ -f "$PREFIX/.done-5.1.0" ]; then echo "OpenCV 5.1.0 already built in $PREFIX"; exit 0; fi
fetch opencv-5.1.0.tar.gz https://github.com/opencv/opencv/archive/refs/tags/5.1.0.tar.gz \
  638c1dae7e37e45afea21aa217dc667ad7cf57acc66cdf652c074f1e0e5ad6d2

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

rm -rf "$WORK"
mkdir -p "$WORK"
tar -xzf "$DL/opencv-5.1.0.tar.gz" -C "$WORK"
"$CMAKE" -S "$WORK/opencv-5.1.0" -B "$WORK/b" -G "$GEN" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF -DBUILD_LIST=core,imgproc,imgcodecs \
  -DBUILD_ZLIB=ON -DWITH_PNG=OFF -DWITH_JPEG=OFF -DWITH_TIFF=OFF -DWITH_WEBP=OFF -DWITH_OPENJPEG=OFF \
  -DWITH_JASPER=OFF -DWITH_OPENEXR=OFF -DWITH_AVIF=OFF -DWITH_SPNG=OFF -DWITH_JPEGXL=OFF \
  -DWITH_IMGCODEC_HDR=OFF -DWITH_IMGCODEC_SUNRASTER=OFF -DWITH_IMGCODEC_PFM=OFF -DWITH_IMGCODEC_PXM=ON \
  -DWITH_IPP=OFF -DWITH_ITT=OFF -DWITH_OPENCL=OFF -DWITH_EIGEN=OFF -DWITH_LAPACK=OFF -DWITH_OPENMP=OFF \
  -DWITH_TBB=OFF -DWITH_PTHREADS_PF=OFF -DWITH_GCD=OFF -DWITH_VA=OFF -DWITH_PROTOBUF=OFF -DWITH_FLATBUFFERS=OFF \
  -DWITH_ADE=OFF -DWITH_KLEIDICV=OFF -DWITH_CAROTENE=OFF -DWITH_NDSRVP=OFF -DWITH_HAL_RVV=OFF \
  -DBUILD_TESTS=OFF -DBUILD_PERF_TESTS=OFF -DBUILD_EXAMPLES=OFF -DBUILD_opencv_apps=OFF \
  -DBUILD_JAVA=OFF -DBUILD_opencv_python3=OFF -DBUILD_opencv_python_bindings_generator=OFF \
  -DBUILD_DOCS=OFF -DOPENCV_GENERATE_PKGCONFIG=OFF -DINSTALL_CREATE_DISTRIB=OFF
"$CMAKE" --build "$WORK/b" --parallel 8
"$CMAKE" --install "$WORK/b"
rm -rf "$WORK"
touch "$PREFIX/.done-5.1.0"
find "$PREFIX" -name '*.a' | sed "s|$PREFIX/||"
echo "OpenCV 5.1.0 installed in $PREFIX"
