# stackmur-packages

Build recipes and the signed package manifest for [Stackmur](https://github.com/Murovix/Stackmur),
a native macOS local web environment. Stackmur installs only packages listed in a
`manifest.json` whose minisign signature verifies against the public key built into
Stackmur, and only archives whose SHA-256 and size match that manifest.

| Package | Source | Recipe |
| --- | --- | --- |
| `php-8.1` … `php-8.5` | [static-php-cli](https://github.com/crazywhalecc/static-php-cli) from a pinned tag, CLI + FPM | `recipes/php.sh` |
| `nginx` | nginx stable, PCRE2 and OpenSSL 3 linked statically | `recipes/nginx.sh` |
| `php-7.4` | own pipeline (static-php-cli has no 7.4): PHP 7.4.33 with a static private OpenSSL 1.1.1w, ICU 72 and the MVP extension set; OPcache as a shared zend_extension. EOL: legacy projects only | `recipes/php74.sh` |
| `php-7.3` | the same own pipeline as 7.4: PHP 7.3.33 (bundled SQLite and Oniguruma) with a static private OpenSSL 1.1.1w, ICU 72 and the MVP extension set; OPcache as a shared zend_extension. EOL since 2021-12: legacy projects only | `recipes/php73.sh` |
| `mysql-8.0`, `mysql-8.4` | MySQL Community Server built from Oracle's source for macOS 13 (Oracle's macOS tarballs need 14+); private OpenSSL 3; no X Protocol, Router, NDB or Group Replication. 8.0 is EOL | `recipes/mysql.sh` |
| `composer` | official `composer.phar`, checked against getcomposer.org's SHA-256 | `recipes/composer.sh` |
| `valkey` | Valkey (BSD-3-Clause, Redis-compatible) built from the release tag; hash from valkey-io/valkey-hashes; no TLS, no `redis-*` names | `recipes/valkey.sh` |
| `mailpit` | official Mailpit release binary for darwin-arm64 (MIT), pinned, checked for arm64, OS-only libraries and macOS 13, re-signed ad hoc | `recipes/mailpit.sh` |

Targets: macOS 13+, Apple Silicon (arm64) only.

## How a release is made

1. `build` workflow (pull requests, or by hand): builds every package on `macos-15`,
   then `tests/smoke.sh` starts each PHP-FPM build behind the built nginx (IPv4 and
   IPv6), checks the required extensions, opcache, intl, sodium, PDO SQLite and that
   no foreign `php.ini` is read, and runs Composer with the built PHP.
2. `tools/pkgtool pack` writes a reproducible `tar.zst` (sorted entries, owner and
   times zeroed, modes 0755/0644, only files, directories and relative symlinks).
3. Run by hand on `main` with **publish**. The **only** field limits the build to the
   packages that changed (for example `valkey,mailpit`); empty builds everything.
   nginx and Composer are always built for the PHP smoke tests but published only
   when selected. Then the job refuses sources not pinned in
   `sources.lock`, merges the previous manifest (older builds stay installable),
   signs a new manifest with a higher serial and creates release `r<serial>`.

Stackmur reads `https://github.com/Murovix/stackmur-packages/releases/latest/download/manifest.json`.

## Building on the owner's Mac

Run workflow → **runner: mac** builds nginx, Composer, MySQL, Valkey and Mailpit on the
owner's Mac (self-hosted runner, label `stackmur-packages`); PHP stays on GitHub. Only
manual runs go there: pull requests always use GitHub's runners, so code from a fork
never runs on the Mac. Signing and publishing run on GitHub, so the signing key never
reaches the Mac. CMake, Ninja and Bison go to the runner's own tool cache
(`tools/build-tools.sh`), never into Homebrew; deleting the runner folder removes them.
Their archives are checked against `sources.lock` like every source.

Setting up the runner (once, separate from Stackmur's `~/actions-runner`):

1. GitHub → Murovix/stackmur-packages → Settings → Actions → Runners → New self-hosted
   runner → macOS, ARM64. Follow its download step in a new folder,
   `~/actions-runner-packages`.
2. `./config.sh --url https://github.com/Murovix/stackmur-packages --token <token> --labels stackmur-packages --unattended`
   (no `svc.sh install`: the runner runs only when started).
3. Before a Mac build: `cd ~/actions-runner-packages && ./run.sh`; stop it with Ctrl-C.

Needs Xcode Command Line Tools and cargo on the Mac.

## Signing key

- Secret key: repository secret `STACKMUR_SIGNING_KEY`. It never appears in the repository,
  logs or chat. An offline backup is kept by the owner.
- Public key: repository variable `STACKMUR_PUBLIC_KEY`, and compiled into Stackmur:
  `RWRA9Q6il1uPbLwNIUEAUvX2vzEYzA88Tui8jAIHsgr4pFS06n1O9aia`
  Check a downloaded manifest with `pkgtool verify --public-key <that key> …`.
- Create one (once, on the owner's Mac):
  `cargo run --release --manifest-path tools/pkgtool/Cargo.toml -- keygen --secret-key ~/stackmur-signing.key`

## Not yet

Developer ID signing and notarization of the binaries (ad-hoc signatures for now),
shared extensions such as xdebug.
