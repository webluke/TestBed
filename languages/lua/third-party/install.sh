#!/bin/sh
# Installs LuaRocks 3.13.0 into build/lua/luarocks and the pinned rocks (rocks.sha256, checksums
# verified) into build/lua/rocks for the Lua third-party variants. Run from the repo root on
# Linux/macOS. Uses the same interpreter the Lua rows use (lua5.5, else lua5.4, else lua).
# Lua headers: the system ones if present, else the matching lua.org source tarball's src/ is
# unpacked into build/lua/deps (vendored headers; Ubuntu's liblua5.4-dev is not installed).
# PCRE2 and zlib: system packages (Ubuntu libpcre2-dev zlib1g-dev; macOS Homebrew pcre2 + SDK zlib).
# Windows: see the README (MinGW build of PCRE2/zlib into build/lua/deps, luarocks.exe).
set -e
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
LUA=$(command -v lua5.5 || command -v lua5.4 || command -v lua)
FULL=$($LUA -v 2>&1 | awk '{print $2}')          # e.g. 5.4.6
VER=${FULL%.*}                                     # e.g. 5.4
INC=""
for d in /usr/include/lua$VER /opt/homebrew/include/lua$VER /usr/local/include/lua$VER; do
  [ -f "$d/lua.h" ] && INC=$d && break
done
mkdir -p build/lua/deps build/lua/dl
if [ -z "$INC" ]; then
  curl -sSfL -o build/lua/deps/lua-$FULL.tar.gz https://www.lua.org/ftp/lua-$FULL.tar.gz
  tar -xzf build/lua/deps/lua-$FULL.tar.gz -C build/lua/deps
  INC=$ROOT/build/lua/deps/lua-$FULL/src
fi
if [ ! -x build/lua/luarocks/bin/luarocks ]; then
  curl -sSfL -o build/lua/deps/luarocks-3.13.0.tar.gz https://luarocks.github.io/luarocks/releases/luarocks-3.13.0.tar.gz
  tar -xzf build/lua/deps/luarocks-3.13.0.tar.gz -C build/lua/deps
  (cd build/lua/deps/luarocks-3.13.0 && ./configure --prefix="$ROOT/build/lua/luarocks" --lua-version=$VER \
     --with-lua-bin="$(dirname "$LUA")" --with-lua-interpreter="$(basename "$LUA")" --with-lua-include="$INC" \
     && make && make install)
fi
LR="build/lua/luarocks/bin/luarocks --tree $ROOT/build/lua/rocks"
EXTRA=""
[ -d /opt/homebrew/opt/pcre2 ] && EXTRA="PCRE2_DIR=/opt/homebrew/opt/pcre2"
cd build/lua/dl
for f in $(grep -v '^#' "$ROOT/languages/lua/third-party/rocks.sha256" | awk '{print $2}'); do
  name=$(echo "$f" | sed -E 's/-[0-9][0-9.]*-[0-9]+\.src\.rock$//')
  ver=$(echo "$f" | sed -E "s/^$name-//; s/\.src\.rock$//")
  [ -f "$f" ] || ../luarocks/bin/luarocks download --source "$name" "$ver"
done
grep -v '^#' "$ROOT/languages/lua/third-party/rocks.sha256" | (command -v sha256sum >/dev/null && sha256sum -c - || shasum -a 256 -c -)
cd "$ROOT"
for f in $(grep -v '^#' languages/lua/third-party/rocks.sha256 | awk '{print $2}'); do
  $LR install "build/lua/dl/$f" $EXTRA
done
$LR list
