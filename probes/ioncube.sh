#!/bin/bash
# Probe, not a recipe: answers whether ionCube's macOS loaders work with the
# PHP packages Stackmur publishes (CLAUDE.md rule 2: verify first).
# Downloads ionCube's macOS arm64 (and, for reference, x86-64) loader archive,
# reports its hash, licence file and which PHP versions it covers, then loads
# each matching loader into every published php-X.Y package (CLI and FPM) and
# checks that PHP reports the ionCube Loader. Publishes nothing.
# Usage: probes/ioncube.sh
set -euo pipefail
W="${WORK_DIR:-$PWD/work}/ioncube"
rm -rf "$W"; mkdir -p "$W/arm64" "$W/x86_64" "$W/php"
MANIFEST_URL="https://github.com/Murovix/stackmur-packages/releases/latest/download/manifest.json"

fetch() { curl -fsSL --retry 3 --proto '=https' -o "$2" "$1"; }

for arch in arm64 x86-64; do
    dir="$W/${arch/-/_}"
    url="https://downloads.ioncube.com/loader_downloads/ioncube_loaders_mac_$arch.tar.gz"
    echo "== $url"
    fetch "$url" "$dir/loaders.tar.gz"
    echo "   sha256 $(shasum -a 256 "$dir/loaders.tar.gz" | cut -d' ' -f1)  size $(stat -f %z "$dir/loaders.tar.gz")"
    tar -xzf "$dir/loaders.tar.gz" -C "$dir"
    ls -la "$dir/ioncube"
done

A="$W/arm64/ioncube"
echo "== licence files"; ls "$A" | grep -i -E 'licen|readme' || true
head -40 "$A/LICENSE.txt" 2>/dev/null || true
echo "== arm64 loaders"
for so in "$A"/*.so; do
    echo "-- $(basename "$so"): $(lipo -archs "$so" 2>/dev/null)"
    vtool -show-build "$so" 2>/dev/null | grep -E 'platform|minos' || true
    otool -L "$so" | tail -n +2
    strings "$so" | grep -m1 -E 'ionCube Loader v?[0-9]+\.[0-9]+' || true
done

fetch "$MANIFEST_URL" "$W/manifest.json"
versions=$(python3 -I -c 'import json,sys; print(" ".join(sorted({p["name"][4:] for p in json.load(open(sys.argv[1]))["packages"] if p["name"].startswith("php-")})))' "$W/manifest.json")
echo "== published PHP series: $versions"


for v in $versions; do
    read -r url sha < <(python3 -I -c '
import json,sys
ps=[p for p in json.load(open(sys.argv[1]))["packages"] if p["name"]=="php-"+sys.argv[2]]
p=max(ps,key=lambda p:[int(x) for x in p["version"].split(".")])
print(p["url"],p["sha256"])' "$W/manifest.json" "$v")
    P="$W/php/$v"; mkdir -p "$P"
    fetch "$url" "$P.tar.zst"
    [ "$(shasum -a 256 "$P.tar.zst" | cut -d' ' -f1)" = "$sha" ] || { echo "sha256 mismatch for php-$v" >&2; exit 1; }
    zstd -dc "$P.tar.zst" | tar -xf - -C "$P"
    php="$(find "$P" -type f -path '*/bin/php' | head -1)"; fpm="${php%/php}/php-fpm"
    so="$A/ioncube_loader_mac_$v.so"
    echo; echo "=========== PHP $v ($(basename "$url"))"
    "$php" -n -v | head -1
    echo "   exported zend symbols in php: $(nm -gU "$php" 2>/dev/null | grep -c ' _zend_' || true)"
    if [ ! -f "$so" ]; then
        echo "RESULT $v: NO arm64 loader in ionCube's package"
        ls "$W/x86_64/ioncube" | grep -q "_$v.so" && echo "   (x86-64 package has one: Rosetta only)"
        continue
    fi
    opc=()
    ext="$(dirname "$php")/../lib/extensions/opcache.so"
    [ -f "$ext" ] && opc=(-d "zend_extension=$ext")
    set +e
    cli=$("$php" -n -d "zend_extension=$so" ${opc[@]+"${opc[@]}"} -v 2>&1); c1=$?
    mods=$("$php" -n -d "zend_extension=$so" ${opc[@]+"${opc[@]}"} -m 2>&1)
    fpmv=$("$fpm" -n -d "zend_extension=$so" ${opc[@]+"${opc[@]}"} -v 2>&1); c2=$?
    run=$("$php" -n -d "zend_extension=$so" ${opc[@]+"${opc[@]}"} -r 'var_dump(function_exists("ioncube_loader_version") ? ioncube_loader_version() : null);' 2>&1)
    set -e
    echo "$cli"; echo "-- fpm"; echo "$fpmv"; echo "-- ioncube_loader_version(): $run"
    echo "-- zend modules:"; echo "$mods" | sed -n '/Zend Modules/,$p'
    if [ $c1 -eq 0 ] && [ $c2 -eq 0 ] && grep -q 'ionCube' <<<"$cli" && grep -q 'ionCube' <<<"$fpmv" && grep -q 'string' <<<"$run"; then
        echo "RESULT $v: OK"
    else
        echo "RESULT $v: FAILED"
    fi
done
exit 0
