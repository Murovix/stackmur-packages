#!/bin/bash
# Builds PHP 7.3 (EOL, legacy projects) CLI + FPM for macOS 13+ arm64 into
# STAGE/. Same pipeline as recipes/php74.sh (static-php-cli does not build
# 7.x): a static private OpenSSL 1.1.1 and the libraries the MVP extension set
# needs; libxml2, curl, zlib and iconv come from macOS. 7.3 differs from 7.4:
# it bundles SQLite and Oniguruma, and finds libraries by directory
# (--with-*-dir, xml2-config, freetype-config) rather than pkg-config alone.
# Needs autoconf, cmake, pkg-config on PATH (CI runner only).
# Usage: recipes/php73.sh STAGE_DIR
source "$(dirname "$0")/lib.sh"

PHP=7.3.33
OPENSSL=1.1.1w
ICU=72.1
LIBZIP=1.10.1
LIBPNG=1.6.44
JPEG=3.0.4
FREETYPE=2.13.3
SODIUM=1.0.20
REDIS=5.3.7

STAGE="$(mkdir -p "$1" && cd "$1" && pwd)"
WORK="${WORK_DIR:-$REPO_ROOT/work}/php-7.3"
SRC="$WORK/src"
P="$WORK/prefix"
mkdir -p "$SRC" "$P/bin" "$P/lib/pkgconfig"
JOBS="$(sysctl -n hw.ncpu)"
SDK="$(xcrun --show-sdk-path)"
export CFLAGS="-O2 -mmacosx-version-min=13.0 -arch arm64"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-mmacosx-version-min=13.0 -arch arm64"
export PKG_CONFIG_PATH="$P/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$P/lib/pkgconfig:$SDK/usr/lib/pkgconfig"

fetch "https://www.php.net/distributions/php-$PHP.tar.xz" "$SRC"
fetch "https://github.com/openssl/openssl/releases/download/OpenSSL_${OPENSSL//./_}/openssl-$OPENSSL.tar.gz" "$SRC"
fetch "https://github.com/unicode-org/icu/releases/download/release-${ICU//./-}/icu4c-${ICU//./_}-src.tgz" "$SRC"
fetch "https://github.com/nih-at/libzip/releases/download/v$LIBZIP/libzip-$LIBZIP.tar.gz" "$SRC"
fetch "https://github.com/pnggroup/libpng/archive/refs/tags/v$LIBPNG.tar.gz" "$SRC"
fetch "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/$JPEG/libjpeg-turbo-$JPEG.tar.gz" "$SRC"
fetch "https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE.tar.xz" "$SRC"
fetch "https://github.com/jedisct1/libsodium/releases/download/$SODIUM-RELEASE/libsodium-$SODIUM.tar.gz" "$SRC"
fetch "https://pecl.php.net/get/redis-$REDIS.tgz" "$SRC"
cd "$SRC"
for t in *.tar.gz *.tgz *.tar.xz; do
    d="$SRC/x-$t"; [ -d "$d" ] || { mkdir -p "$d"; tar -xf "$t" -C "$d"; }
done
dir() { find "$SRC/x-$1" -mindepth 1 -maxdepth 1 -type d | head -1; }

step() { echo "::group::$1"; }
endstep() { echo "::endgroup::"; }

if [ ! -f "$P/lib/libssl.a" ]; then
    step "OpenSSL $OPENSSL"
    (cd "$(dir "openssl-$OPENSSL.tar.gz")" \
        && ./Configure darwin64-arm64-cc no-shared no-tests --prefix="$P" --openssldir=/var/empty/stackmur-openssl -mmacosx-version-min=13.0 \
        && make -j"$JOBS" >/dev/null && make install_sw >/dev/null)
    endstep
fi
if [ ! -f "$P/lib/libicuuc.a" ]; then
    step "ICU $ICU"
    (cd "$(dir "icu4c-${ICU//./_}-src.tgz")/source" \
        && ./configure --prefix="$P" --enable-static --disable-shared --disable-tests --disable-samples --disable-extras --with-data-packaging=static \
        && make -j"$JOBS" >/dev/null && make install >/dev/null)
    endstep
fi
autotools_lib() { # tarball, check file, extra configure args...
    local t="$1" check="$2"; shift 2
    [ -f "$P/lib/$check" ] && return
    step "$t"
    (cd "$(dir "$t")" && ./configure --prefix="$P" --enable-static --disable-shared "$@" \
        && make -j"$JOBS" >/dev/null && make install >/dev/null)
    endstep
}
cmake_lib() { # tarball, check file, extra cmake args...
    local t="$1" check="$2"; shift 2
    [ -f "$P/lib/$check" ] && return
    step "$t"
    cmake -S "$(dir "$t")" -B "$WORK/build-$t" -DCMAKE_INSTALL_PREFIX="$P" -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DBUILD_SHARED_LIBS=OFF "$@" >/dev/null
    cmake --build "$WORK/build-$t" -j"$JOBS" >/dev/null && cmake --install "$WORK/build-$t" >/dev/null
    endstep
}
# libpng's and libzip's .pc files require zlib; macOS's has no .pc file.
cat > "$P/lib/pkgconfig/zlib.pc" <<PC
Name: zlib
Description: zlib from macOS
Version: 1.2.12
Cflags:
Libs: -lz
PC
autotools_lib "libsodium-$SODIUM.tar.gz" libsodium.a
cmake_lib "v$LIBPNG.tar.gz" libpng16.a -DPNG_SHARED=OFF -DPNG_TESTS=OFF -DPNG_TOOLS=OFF -DPNG_FRAMEWORK=OFF
cmake_lib "libjpeg-turbo-$JPEG.tar.gz" libjpeg.a -DENABLE_SHARED=OFF -DWITH_TURBOJPEG=OFF
# PHP 7.3's GD finds FreeType only through freetype-config.
autotools_lib "freetype-$FREETYPE.tar.xz" libfreetype.a --enable-freetype-config \
    --without-harfbuzz --without-brotli --without-bzip2 --with-png=no --with-zlib=yes
cmake_lib "libzip-$LIBZIP.tar.gz" libzip.a -DENABLE_COMMONCRYPTO=OFF -DENABLE_GNUTLS=OFF -DENABLE_MBEDTLS=OFF \
    -DENABLE_OPENSSL=OFF -DENABLE_BZIP2=OFF -DENABLE_LZMA=OFF -DENABLE_ZSTD=OFF -DBUILD_TOOLS=OFF \
    -DBUILD_REGRESS=OFF -DBUILD_EXAMPLES=OFF -DBUILD_DOC=OFF -DBUILD_OSSFUZZ=OFF
# Only static archives in the prefix: the PHP link must not pick a dylib.
find "$P/lib" -name '*.dylib' -delete
[ -f "$P/lib/libpng.a" ] || ln -s libpng16.a "$P/lib/libpng.a"

# macOS's libxml2 and curl have no xml2-config or .pc file in the SDK; these
# describe them so configure never picks a foreign copy (/usr/local, Homebrew).
XML_VERSION="$(sed -n 's/^#define LIBXML_DOTTED_VERSION "\(.*\)"/\1/p' "$SDK/usr/include/libxml2/libxml/xmlversion.h")"
CURL_VERSION="$(sed -n 's/^#define LIBCURL_VERSION "\([0-9.]*\).*"/\1/p' "$SDK/usr/include/curl/curlver.h")"
[ -n "$XML_VERSION" ] && [ -n "$CURL_VERSION" ] || die "cannot read libxml2/curl versions from the SDK"
cat > "$P/bin/xml2-config" <<SH
#!/bin/sh
case "\$1" in
--version) echo "$XML_VERSION" ;;
--cflags) echo "-I$SDK/usr/include/libxml2" ;;
--libs) echo "-lxml2" ;;
*) exit 1 ;;
esac
SH
chmod +x "$P/bin/xml2-config"
cat > "$P/lib/pkgconfig/libcurl.pc" <<PC
Name: libcurl
Description: libcurl from macOS
Version: $CURL_VERSION
supported_features=SSL
Cflags:
Libs: -lcurl
PC

PHPSRC="$(dir "php-$PHP.tar.xz")"
if [ ! -d "$PHPSRC/ext/redis" ]; then
    cp -R "$(dir "redis-$REDIS.tgz")" "$PHPSRC/ext/redis"
    # The same GD configure-time run test as in recipes/php74.sh dies with
    # SIGILL on the runner; tests/smoke.sh exercises the real binary instead.
    perl -0pi -e 's/PHP_TEST_BUILD\(foobar, \[\], \[\n.*?\n\s*\], \[ \$GD_SHARED_LIBADD \], \[char foobar \(\) \{\}\]\)//s' "$PHPSRC/ext/gd/config.m4"
    ! grep -q 'PHP_TEST_BUILD(foobar' "$PHPSRC/ext/gd/config.m4" || die "GD config.m4 patch did not apply"
    # macOS has libiconv only as a .tbd stub in the SDK; 7.3 looks for .a or
    # .dylib (7.4 also accepts .tbd).
    perl -0pi -e 's/(test -f \$ICONV_DIR\/\$PHP_LIBDIR\/lib\$iconv_lib_name\.\$SHLIB_SUFFIX_NAME)/$1 ||\n       test -f \$ICONV_DIR\/\$PHP_LIBDIR\/lib\$iconv_lib_name.tbd/' "$PHPSRC/acinclude.m4"
    grep -qF 'lib$iconv_lib_name.tbd' "$PHPSRC/acinclude.m4" || die "iconv .tbd patch did not apply"
    # ICU 70+ declares BreakIterator::operator== as returning bool; PHP 7.4.27
    # and 8.0.14 carry the same change, 7.3 (EOL) never got it.
    sed -i '' 's/UBool operator==(const BreakIterator/bool operator==(const BreakIterator/; s/^UBool CodePointBreakIterator::operator==/bool CodePointBreakIterator::operator==/' \
        "$PHPSRC/ext/intl/breakiterator/codepointiterator_internal.h" "$PHPSRC/ext/intl/breakiterator/codepointiterator_internal.cpp"
    [ "$(grep -cE '^bool CodePointBreakIterator::operator==|virtual bool operator==' \
        "$PHPSRC/ext/intl/breakiterator/codepointiterator_internal.h" "$PHPSRC/ext/intl/breakiterator/codepointiterator_internal.cpp" \
        | awk -F: '{ n += $2 } END { print n }')" = 2 ] || die "intl operator== patch did not apply"
    # Static ICU 72 defines MessageFormatAdapter::getArgTypeList itself, so
    # PHP's own definition is a duplicate symbol at link time; 7.4 prefixes
    # its backdoor methods with php for this reason. Same rename here.
    sed -i '' 's/MessageFormatAdapter::getArgTypeList/MessageFormatAdapter::phpGetArgTypeList/g; s/MessageFormatAdapter::getMessagePattern/MessageFormatAdapter::phpGetMessagePattern/g; s/static const Formattable::Type\* getArgTypeList(/static const Formattable::Type* phpGetArgTypeList(/; s/static const MessagePattern getMessagePattern(/static const MessagePattern phpGetMessagePattern(/' \
        "$PHPSRC/ext/intl/msgformat/msgformat_helpers.cpp"
    ! grep -qE 'MessageFormatAdapter::getArgTypeList|Formattable::Type\* getArgTypeList\(' "$PHPSRC/ext/intl/msgformat/msgformat_helpers.cpp" \
        || die "intl MessageFormatAdapter patch did not apply"
    # 7.3's libtool knows macOS deployment targets only up to 10.x; for 13.0 it
    # links shared modules (opcache.so) without -undefined dynamic_lookup.
    perl -pi -e 's/^(\s*)10\.\*\)$/${1}10.*|1[[1-9]]*|2[[0-9]]*)/' "$PHPSRC/build/libtool.m4"
    [ "$(grep -cF '10.*|1[[1-9]]*|2[[0-9]]*)' "$PHPSRC/build/libtool.m4")" = 2 ] || die "libtool.m4 patch did not apply"
    (cd "$PHPSRC" && ./buildconf --force)
fi

step "PHP $PHP"
cd "$PHPSRC"
# PHP 7.3 predates clang 16, which made these warnings errors by default.
# -fno-strict-return: configure tests have non-void functions without return,
# which Apple clang turns into a trap at -O2 (as for 7.4).
OLD="-fno-strict-return -Wno-error=incompatible-function-pointer-types -Wno-error=incompatible-pointer-types -Wno-error=implicit-function-declaration -Wno-error=int-conversion -Wno-error=implicit-int"
# Compiled-in ini paths point at /var/empty (root-owned, always empty), as for
# 8.x: a foreign php.ini is never read; Stackmur passes -c.
CFLAGS="$CFLAGS $OLD -I$P/include" CXXFLAGS="$CXXFLAGS -std=c++11 -I$P/include" \
LDFLAGS="$LDFLAGS -L$P/lib" \
LIBS="-lc++" \
ac_cv_prog_cc_c23=no \
./configure \
    --prefix=/var/empty/stackmur-php73 \
    --with-config-file-path=/var/empty \
    --with-config-file-scan-dir=/var/empty \
    --disable-all --disable-cgi --disable-phpdbg \
    --enable-cli --enable-fpm \
    --with-openssl \
    --with-zlib="$SDK/usr" --with-curl="$P" --with-iconv="$SDK/usr" \
    --enable-libxml --with-libxml-dir="$P" \
    --with-sqlite3 --with-pdo-sqlite --enable-pdo --with-pdo-mysql=mysqlnd --with-mysqli=mysqlnd --enable-mysqlnd \
    --enable-mbstring --enable-mbregex --enable-intl --with-sodium="$P" --enable-zip --with-libzip="$P" \
    --with-gd --with-jpeg-dir="$P" --with-png-dir="$P" --with-zlib-dir="$SDK/usr" --with-freetype-dir="$P" \
    --enable-bcmath --enable-ctype --enable-dom --enable-exif --enable-fileinfo --enable-filter --enable-hash \
    --enable-json --enable-pcntl --enable-phar --enable-posix --enable-session --enable-simplexml \
    --enable-tokenizer --enable-xml --enable-xmlreader --enable-xmlwriter \
    --enable-opcache --without-pcre-jit \
    --enable-redis --disable-redis-igbinary --disable-redis-lzf --disable-redis-zstd \
    --without-pear \
    || { grep -n -B2 -A40 'configure: error\|conftest' config.log | tail -n 150; exit 1; }
make -j"$JOBS" >/dev/null
endstep

VERSION="$(sapi/cli/php -n -r 'echo PHP_VERSION;')"
[ "$VERSION" = "$PHP" ] || die "built PHP $VERSION, expected $PHP"
mkdir -p "$STAGE/bin" "$STAGE/lib/extensions" "$STAGE/share/licenses"
cp sapi/cli/php "$STAGE/bin/php"
cp sapi/fpm/php-fpm "$STAGE/bin/php-fpm"
# OPcache is always a shared zend_extension in PHP 7.3.
cp modules/opcache.so "$STAGE/lib/extensions/opcache.so"
cp LICENSE "$STAGE/share/licenses/php.txt"
cp "$(dir "openssl-$OPENSSL.tar.gz")/LICENSE" "$STAGE/share/licenses/openssl.txt"
cp "$(dir "icu4c-${ICU//./_}-src.tgz")/LICENSE" "$STAGE/share/licenses/icu.txt"
# 7.3's libtool records each -L dir (the SDK, the build prefix) as an
# LC_RPATH. Every dependency is static or an absolute /usr/lib path, so the
# search paths are dropped (check_binary signs again afterwards).
for b in "$STAGE/bin/php" "$STAGE/bin/php-fpm" "$STAGE/lib/extensions/opcache.so"; do
    for r in $(otool -l "$b" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }'); do
        echo "dropping LC_RPATH $r from ${b##*/}"
        install_name_tool -delete_rpath "$r" "$b"
    done
done
for b in "$STAGE/bin/php" "$STAGE/bin/php-fpm" "$STAGE/lib/extensions/opcache.so"; do check_binary "$b"; done
for b in "$STAGE/bin/php" "$STAGE/bin/php-fpm"; do
    vtool -show-build "$b" | grep -q 'minos 13.0' || die "$b does not target macOS 13.0"
    # No search path into the SDK or the build prefix may stay in the binary.
    ! otool -l "$b" | grep -q LC_RPATH || die "$b still has an LC_RPATH"
done
"$STAGE/bin/php" -n -m
"$STAGE/bin/php" -n -r 'echo OPENSSL_VERSION_TEXT, PHP_EOL;'
echo "$VERSION" > "$STAGE.version"
