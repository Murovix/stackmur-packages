#!/bin/bash
# Build tools for the owner's Mac runner, in a private directory instead of
# Homebrew (the owner's Homebrew is never touched): CMake and Ninja (official
# macOS releases), Bison (GNU source; macOS ships 2.3, MySQL needs 3), and
# for PHP 7.x: Autoconf and GNU M4 (GNU source; buildconf after patching;
# macOS's m4 is not GNU) and pkgconf.
# Prints the directory to put on BUILD_TOOLS_PATH. Removing DIR removes them.
# Usage: tools/build-tools.sh DIR
source "$(dirname "$0")/../recipes/lib.sh"

CMAKE=4.5.0
NINJA=1.13.2
BISON=3.8.2
M4=1.4.19
AUTOCONF=2.72
PKGCONF=2.3.0

DIR="$(mkdir -p "$1" && cd "$1" && pwd)"
SRC="$DIR/src"
BIN="$DIR/bin"
mkdir -p "$SRC" "$BIN"

# fetch runs every time: a cached archive is checked against sources.lock
# again (and reported as UNPINNED until it is pinned), so publishing stays
# blocked while a tool on the Mac is not pinned.
fetch "https://github.com/Kitware/CMake/releases/download/v$CMAKE/cmake-$CMAKE-macos-universal.tar.gz" "$SRC"
fetch "https://github.com/ninja-build/ninja/releases/download/v$NINJA/ninja-mac.zip" "$SRC" "ninja-$NINJA-mac.zip"
fetch "https://ftpmirror.gnu.org/gnu/bison/bison-$BISON.tar.xz" "$SRC"
fetch "https://ftpmirror.gnu.org/gnu/m4/m4-$M4.tar.xz" "$SRC"
fetch "https://ftpmirror.gnu.org/gnu/autoconf/autoconf-$AUTOCONF.tar.xz" "$SRC"
fetch "https://distfiles.ariadne.space/pkgconf/pkgconf-$PKGCONF.tar.xz" "$SRC"

if [ "$("$BIN/cmake" --version 2>/dev/null | head -1)" != "cmake version $CMAKE" ]; then
    rm -rf "$DIR/cmake" && mkdir -p "$DIR/cmake"
    tar -xzf "$SRC/cmake-$CMAKE-macos-universal.tar.gz" -C "$DIR/cmake" --strip-components 1
    for t in cmake ctest cpack; do ln -sf "$DIR/cmake/CMake.app/Contents/bin/$t" "$BIN/$t"; done
fi

if [ "$("$BIN/ninja" --version 2>/dev/null)" != "$NINJA" ]; then
    rm -f "$BIN/ninja"
    unzip -q -o "$SRC/ninja-$NINJA-mac.zip" -d "$BIN"
    chmod 0755 "$BIN/ninja"
fi

if ! "$BIN/bison" --version 2>/dev/null | head -1 | grep -q " $BISON\$"; then
    rm -rf "$SRC/bison-$BISON"
    tar -xJf "$SRC/bison-$BISON.tar.xz" -C "$SRC"
    (cd "$SRC/bison-$BISON" \
        && ./configure --prefix="$DIR/bison" --disable-nls >/dev/null \
        && make -j"$(sysctl -n hw.ncpu)" >/dev/null \
        && make install >/dev/null)
    ln -sf "$DIR/bison/bin/bison" "$BIN/bison"
fi

if ! "$BIN/m4" --version 2>/dev/null | head -1 | grep -q " $M4\$"; then
    rm -rf "$SRC/m4-$M4"
    tar -xJf "$SRC/m4-$M4.tar.xz" -C "$SRC"
    (cd "$SRC/m4-$M4" \
        && ./configure --prefix="$DIR/m4" --disable-nls >/dev/null \
        && make -j"$(sysctl -n hw.ncpu)" >/dev/null \
        && make install >/dev/null)
    ln -sf "$DIR/m4/bin/m4" "$BIN/m4"
    rm -f "$BIN/autoconf" # built against the previous m4
fi

if ! "$BIN/autoconf" --version 2>/dev/null | head -1 | grep -q " $AUTOCONF\$"; then
    rm -rf "$SRC/autoconf-$AUTOCONF"
    tar -xJf "$SRC/autoconf-$AUTOCONF.tar.xz" -C "$SRC"
    (cd "$SRC/autoconf-$AUTOCONF" \
        && M4="$BIN/m4" ./configure --prefix="$DIR/autoconf" >/dev/null \
        && make >/dev/null \
        && make install >/dev/null)
    for t in autoconf autoheader autom4te autoreconf autoscan autoupdate ifnames; do
        ln -sf "$DIR/autoconf/bin/$t" "$BIN/$t"
    done
fi

if ! "$BIN/pkg-config" --version 2>/dev/null | grep -qx "$PKGCONF"; then
    rm -rf "$SRC/pkgconf-$PKGCONF"
    tar -xJf "$SRC/pkgconf-$PKGCONF.tar.xz" -C "$SRC"
    (cd "$SRC/pkgconf-$PKGCONF" \
        && ./configure --prefix="$DIR/pkgconf" --with-pkg-config-dir=/var/empty \
            --with-system-libdir=/usr/lib --with-system-includedir=/usr/include >/dev/null \
        && make -j"$(sysctl -n hw.ncpu)" >/dev/null \
        && make install >/dev/null)
    ln -sf "$DIR/pkgconf/bin/pkgconf" "$BIN/pkg-config"
fi

"$BIN/cmake" --version | head -1 >&2
echo "ninja $("$BIN/ninja" --version)" >&2
"$BIN/bison" --version | head -1 >&2
"$BIN/m4" --version | head -1 >&2
"$BIN/autoconf" --version | head -1 >&2
echo "pkgconf $("$BIN/pkg-config" --version)" >&2
echo "$BIN"
