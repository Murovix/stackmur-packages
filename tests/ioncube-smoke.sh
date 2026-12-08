#!/bin/bash
# Smoke test of the ionCube package: every loader in STAGE/lib must load into
# the matching php-X.Y package Stackmur publishes (CLI and FPM, next to the
# shared OPcache of 7.x, in the order Stackmur writes php.ini: ionCube first)
# and report its version. The PHP packages come from the published manifest
# and are checked against its sha256.
# Usage: tests/ioncube-smoke.sh STAGE_DIR
set -euo pipefail
STAGE="$(cd "$1" && pwd)"
VERSION="$(cat "$STAGE.version")"
W="${WORK_DIR:-$PWD/work}/ioncube-smoke"
rm -rf "$W"; mkdir -p "$W"
MANIFEST_URL="https://github.com/Murovix/stackmur-packages/releases/latest/download/manifest.json"
curl -fsSL --retry 3 --proto '=https' -o "$W/manifest.json" "$MANIFEST_URL"

fail=0
for so in "$STAGE"/lib/ioncube_loader_mac_*.so; do
    v="${so##*_mac_}"; v="${v%.so}"
    read -r url sha < <(python3 -I -c '
import json,sys
ps=[p for p in json.load(open(sys.argv[1]))["packages"] if p["name"]=="php-"+sys.argv[2]]
p=max(ps,key=lambda p:[int(x) for x in p["version"].split(".")])
print(p["url"],p["sha256"])' "$W/manifest.json" "$v")
    P="$W/php-$v"; mkdir -p "$P"
    curl -fsSL --retry 3 --proto '=https' -o "$P.tar.zst" "$url"
    [ "$(shasum -a 256 "$P.tar.zst" | cut -d' ' -f1)" = "$sha" ] || { echo "sha256 mismatch for php-$v" >&2; exit 1; }
    zstd -dc "$P.tar.zst" | tar -xf - -C "$P"
    php="$(find "$P" -type f -path '*/bin/php' | head -1)"; fpm="${php%/php}/php-fpm"
    args=(-n -d "zend_extension=$so")
    opcache="${php%/bin/php}/lib/extensions/opcache.so"
    [ -f "$opcache" ] && args+=(-d "zend_extension=$opcache")
    echo "== PHP $v: ${url##*/}"
    set +e
    cli="$("$php" "${args[@]}" -v 2>&1)"; c1=$?
    fpmv="$("$fpm" "${args[@]}" -v 2>&1)"; c2=$?
    ver="$("$php" "${args[@]}" -r 'echo function_exists("ioncube_loader_version") ? ioncube_loader_version() : "none";' 2>&1)"
    set -e
    echo "$cli"; echo "$fpmv"; echo "ioncube_loader_version(): $ver"
    if [ $c1 -eq 0 ] && [ $c2 -eq 0 ] \
        && grep -q "ionCube PHP Loader v$VERSION" <<<"$cli" \
        && grep -q "ionCube PHP Loader v$VERSION" <<<"$fpmv" \
        && [[ "$VERSION" == "$ver"* ]]; then
        echo "OK PHP $v"
    else
        echo "FAILED PHP $v" >&2; fail=1
    fi
done
exit $fail
