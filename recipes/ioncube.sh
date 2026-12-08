#!/bin/bash
# Repacks ionCube's free PHP Loader for macOS arm64 into STAGE/. The loader
# licence allows redistribution, also inside a commercial product, as long as
# its LICENSE.txt goes with it and the loader is not rebranded or modified
# (https://www.ioncube.com/legal/loaders/eula, clauses 2.1-2.3, 3.1). So the
# .so files are copied byte for byte: no re-signing, unlike our own builds.
# ionCube replaces the archive behind the same URL on every release, so the
# pin in sources.lock fails loudly when a new version appears.
# Usage: recipes/ioncube.sh STAGE_DIR
source "$(dirname "$0")/lib.sh"

VERSION=15.5.1
# PHP series Stackmur publishes that ionCube has an arm64 loader for. There
# is none for 7.3 (ionCube's arm64 builds start at 7.4).
SERIES="7.4 8.1 8.2 8.3 8.4 8.5"

STAGE="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="${WORK_DIR:-$REPO_ROOT/work}/ioncube"
mkdir -p "$WORK/src"

fetch "https://downloads.ioncube.com/loader_downloads/ioncube_loaders_mac_arm64.tar.gz" \
    "$WORK/src" "ioncube_loaders_mac_arm64-$VERSION.tar.gz"
rm -rf "$WORK/x" && mkdir -p "$WORK/x"
tar -xzf "$WORK/src/ioncube_loaders_mac_arm64-$VERSION.tar.gz" -C "$WORK/x"
X="$WORK/x/ioncube"
ls -la "$X"

grep -q 'LICENCE AGREEMENT FOR THE IONCUBE PHP LOADER' "$X/LICENSE.txt" || die "ionCube LICENSE.txt missing or changed"
mkdir -p "$STAGE/lib" "$STAGE/share/licenses"
cp "$X/LICENSE.txt" "$STAGE/share/licenses/ioncube-loader.txt"
cp "$X/README.txt" "$STAGE/share/licenses/ioncube-loader-README.txt"

for v in $SERIES; do
    so="$X/ioncube_loader_mac_$v.so"
    [ -f "$so" ] || die "no loader for PHP $v in ionCube $VERSION"
    file "$so"
    lipo -archs "$so" | grep -qx arm64 || die "$so is not arm64-only"
    deps="$(otool -L "$so" | tail -n +2 | awk '{print $1}' | grep -vE '^/usr/lib/|^/System/Library/' || true)"
    [ -z "$deps" ] || die "$so links outside the OS: $deps"
    minos="$(otool -l "$so" | awk '/LC_BUILD_VERSION/ {f=1} f && $1 == "minos" {print $2; exit}')"
    [ "$(printf '%s\n13.0\n' "$minos" | sort -V | tail -n1)" = 13.0 ] || die "$so needs macOS $minos"
    strings "$so" | grep -F "$VERSION" >/dev/null || die "$so is not ionCube $VERSION"
    cp -p "$so" "$STAGE/lib/"
    codesign -v "$STAGE/lib/${so##*/}" 2>/dev/null && echo "${so##*/}: signature valid" || echo "${so##*/}: unsigned (linker ad-hoc only)"
done
echo "$VERSION" > "$STAGE.version"
