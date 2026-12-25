# Build and release maintenance

The [local validation report](validation.md) records the initial checks and
their limits.

## Validation

The offline regression suite needs Python 3, PyYAML, GNU Make 4.3 or newer,
aria2, Git, CMake, host C/C++ compilers, file, and standard GNU utilities.
Install host ccache to exercise the real cache-hit regression (CI requires it);
`CCACHE_TEST_BINARY=/absolute/path/to/ccache make test` can select another binary:

```sh
make test
shellcheck prepare.sh scripts/*.sh
```

It exercises download success and failure, corrupted caches, atomic download
publication, dependency ordering, missing archives, flag invalidation, target
isolation, cleanup, CMake options, preparation, tag identity, and checksums.
GitHub's `checks` job runs these checks before starting compiler builds.

The `gcc-musl-build` job runs for pull requests, master pushes, and manual
dispatches. Every matrix target gets a clean compiler/library build, preparation,
and `make smoke` before its archive is uploaded. A failure does not cancel other
targets, so their results remain available. Build output and configure logs are
retained as artifacts for 90 days, including failed builds.

## Source archive caching

The shared source job resolves the compiler and library inventory for all four
targets before restoring its cache. The key hashes the pinned URLs and checksums
plus that resolved inventory. Recipe changes that leave the inventory and pins
intact reuse the same key. Changing the selected archives or pins creates a new
key. The source job verifies cached files against `sources.sha256`, and the
build jobs verify their selected archives again inside Alpine. If a cache entry
is unavailable, the build's fetch step uses the pinned URLs for missing archives.

## Compiler caching

CI keeps a separate compressed cache, capped at 2 GiB, for each target, Alpine
branch and build flavor. A PR can save one immutable snapshot per target after
the compiler and bootstrap cache probe pass. Later runs of that PR restore the
same snapshot without uploading another copy. This seed stays fixed through
later commits on the PR. Compiler identity and flags still determine which
objects can be reused. A PR without an exact snapshot can restore warm
`master` entries. Master release builds keep saving rolling snapshots, and
the former X11 snapshots remain available as a fallback.

`CCACHE_DIR=$GITHUB_WORKSPACE/.cache/ccache` names the same bind-mounted directory
on Ubuntu and inside Alpine. The chroot entry script explicitly preserves
`CCACHE_*`, including `CCACHE_COMPILERCHECK=content`, compression and size limits.
CI checks this configuration and resets the counters inside Alpine before the
build. It restores runner ownership before saving the root-written files.
Cache statistics and probes are retained with the build logs.

Host compiler/binutils builds use ccache through `COMMON_CONFIG`. musl uses the
in-tree xgcc through ccache; libgcc/libstdc++ use GCC's `STAGE_CC_WRAPPER` hook,
preserving generated sysroot and compiler flags. Library builds also use ccache.
`scripts/compiler-cache.sh` fingerprints the driver, C/C++ frontends and target assembler
once per build command and selects a cache namespace. This lets identical
compiler contents survive timestamp changes while preventing different
frontends or assemblers from sharing results. The initial host GCC build precedes this helper
because its xgcc/frontends do not exist yet. No unsafe timestamp sloppiness is set.

For a local build with a host ccache:

```sh
export CCACHE_DIR="$PWD/.cache/ccache"
export CCACHE_COMPILERCHECK=content
export CCACHE_MAXSIZE=2G
make prepare
bash scripts/check-ccache.sh "${ARCH:-x86_64-linux-musl}"
ccache --show-stats
```

The probe removes and recompiles tracked C and C++ objects twice with the
in-tree drivers and requires actual hits. It runs for every CI target. Set
`CCACHE_LAUNCHER=` on make to build without caching; use a host executable,
not a foreign-target packaged ccache. Cache hits depend on matching compiler
contents, source paths, flags and headers; an unchanged cache key does not
guarantee reuse. See [GitHub cache scope](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching#restrictions-for-accessing-a-cache)
and the [ccache manual](https://ccache.dev/manual/latest.html).

## Compiler optimisation and CPU compatibility

The default `static-small` build produces statically linked x86-64 host
tools for all four target tuples. Its host GCC, binutils, GMP, MPFR and MPC
use `-g0 -Os -march=x86-64 -mtune=generic`. GCC's host GMP build keeps
`--disable-assembly`. The opt-in `BUILD_FLAVOR=shared-optim` builds shared,
host-native tools with `-O3 -march=native`.

The x86-64 target uses the same base ISA and generic tuning. GCC configures
those defaults for its own runtime libraries and for downstream users of the
driver. musl adds the target CPU flags and `-fPIC` to its upstream build
policy. libgcc, libstdc++ and the other GCC runtimes keep GCC's optimisation
and bootstrap rules. ARM hard-float, AArch64 and RISC-V retain their existing
CPU and ABI defaults throughout. The default compiler is built with
`--disable-lto` and cannot compile or link LTO objects.

| Target inputs | Effective policy |
| --- | --- |
| LibreSSL, zlib-ng, curl, libssh2, ccache, ncurses, Readline, Kyoto Cabinet, SQLite, GMP, Nettle/Hogweed, GnuTLS and its bundled libtasn1/libunistring, libsodium, ZeroMQ | Ordinary `-O2`. Kyoto Cabinet retains `-fsigned-char` and suppresses upstream native tuning. Target GMP retains `-std=gnu17` and uses its fat build on x86-64 so assembly selection happens at runtime. |
| SDL3, SDL3_image, SDL3_ttf, FreeType, HarfBuzz, ImGui, libffi, PCRE2, GLib and bundled GVDB, util-linux libuuid, File libmagic, in-tree execinfo | Ordinary `-O2`. execinfo retains PIC and unwind tables. |
| Cairo, Pixman, libpng, Pango, Fontconfig, FriBidi, libxml2, LunaSVG, PlutoVG, ALSA, Brotli, Little CMS, libass, bzip2 and xz | Ordinary `-O2`, with package-specific SIMD and semantic options where upstream supplies them. |
| Wayland client, cursor, EGL window and server libraries | Ordinary `-O2`, static PIC. Target libffi supplies marshalling. The pinned host scanner uses static host Expat. |
| libXau, libxcb, libX11 (including X11-xcb), libXext, libXfixes, libXrender, libXcursor, libXi, libXrandr, libXScrnSaver and libXtst | Ordinary `-O2`. The SDK builds X11 clients. |
| Highway, zimg and libjxl | `-O2` and upstream dispatch. AArch64 libjxl uses `-Os` because GCC 16.2 crashes at `-O2` in the SVE2_128 implementation. |
| FFmpeg, libvpx and dav1d | Upstream optimised builds (normally `-O3` with GCC). Generic flags supply the CPU baseline and hardening. Upstream assembly, per-file flags and dispatch remain enabled where supported. The existing ARM hard-float dav1d assembly and media static-PIE/libatomic exceptions still apply. |
| Linux userspace headers, Boost headers, X.Org xorgproto, xcb-proto and xtrans, config.sub | Header, protocol, transport-source or build data inputs. Their own installation produces no target objects. Compiled copies of xtrans use the consuming X11 library's flags. |

Ordinary x86-64 target C and C++ compile with
`-g0 -O2 -march=x86-64 -mtune=generic -fstack-protector-all -D_FORTIFY_SOURCE=2 -fno-strict-overflow`
before package-specific flags. Package recipes retain their PIC, static link
and static-PIE settings. File's magic compiler, ncurses' table builders,
libX11's makekeys, and Nettle/GMP/SQLite build helpers use native compilers.
Host tools such as ccache, aria2, Python, Perl, Autotools, pkgconf, gperf and
NASM come from the build environment.

### Overrides

- `HOST_CFLAGS` and `HOST_CXXFLAGS` select the host flags; C++ defaults to
  the host C flags. `MUSL_CFLAGS` replaces the libc flags and should retain
  `-fPIC` for static-PIE consumers. `TARGET_CPU_FLAGS` sets the CPU flags
  added to the default musl and package compiler flags.
- `GCC_TARGET_CPU_CONFIG` sets the driver and runtime CPU defaults through
  GCC's target configure arguments. Explicit `GCC_CONFIG` arguments follow
  those defaults. `CFLAGS_FOR_TARGET` and `CXXFLAGS_FOR_TARGET` are GCC's
  separate runtime overrides. To intentionally raise the default x86-64
  ISA throughout, set the corresponding package/libc and GCC CPU settings.
- `TARGET_OPT_FLAGS` replaces the ordinary library optimisation level.
  Explicit `CFLAGS` and `CXXFLAGS` replace the respective library defaults;
  C++ inherits C flags if unset. Recipes still add package-specific flags.
  `BUILD_CC` and `BUILD_CFLAGS` control the explicitly configured native
  generators.
- AArch64 libjxl replaces any general optimisation level with
  `AARCH64_JXL_OPT_FLAGS`. libvpx accepts an explicit `CFLAGS` optimisation.
  `FFMPEG_OPTFLAGS` and `DAV1D_OPTFLAGS` select explicit codec optimisations.
  If unset, FFmpeg takes the last optimisation option from explicit C flags,
  then from explicit C++ flags. dav1d takes it from explicit C flags. With no
  explicit codec or language optimisation, both use their upstream release
  defaults.
- The shipped `settings.cmake` defaults to the ordinary target policy and
  `-static`. CMake cache flags take precedence over `CFLAGS` and `CXXFLAGS`
  from the environment, which replace the default compile flags and retain
  `-static`. C++ inherits the chosen C flags when unset. The default
  Release-specific flags add `-DNDEBUG` so they preserve the chosen
  optimisation. Select `FORCE_STATIC=ON` to request static executable and
  C++ runtime linking when replacing the flag cache entries.

ISA-raising overrides and the host-native flavour can require a newer CPU.
Compiler and library state track the resolved flags and rebuild the selected
target when those inputs change.

## Package validation

`make smoke ARCH=<tuple>` compiles C against curl, libssh2, LibreSSL, zlib and
wide ncurses, plus C++20/thread/atomic/Kyoto Cabinet code. Separate Readline and
History pkg-config consumers check line input, history expansion and static-PIE
linking, including History without Readline/ncurses. It checks ELF machine
identity and absence of dynamic dependencies, including packaged ccache.
The static PIE UUID consumer uses `uuid` pkg-config metadata to resolve
`<uuid.h>` and checks that a generated UUID survives a text round trip.
The libmagic smoke consumer finds the packaged database through pkg-config
and identifies a gzip-compressed GIF in memory. A native `file` binary from
the pinned release compiles the database during the SDK build.
The [headless media checks](ffmpeg.md) rasterise SVG shapes and text with a
generated font, emit PNG, collect a C++ backtrace, and open the ALSA null PCM
using only the static SDK. The FFmpeg checks link all seven installed
libraries using pkg-config, decode SVG bytes directly into an AVFrame, and
exercise `ffmpeg` and `ffprobe` through pipes. The FFmpeg dependency build
uses host NASM on x86_64 and Autoconf, Automake, and Libtool for zimg.
Fontconfig's build requires host gperf and Meson 1.11 or newer.
It also discovers installed Boost/SQLite/ZeroMQ packages through CMake, links
GnuTLS and libsodium statically, and exercises CURVE and certificate-verified
WSS on native x86_64. See [the dependency profile and update procedure](bitcoin.md). Native
x86_64 applications and ccache are also executed. Foreign execution needs target
hardware or an emulator; a cross-link/ELF pass alone is not a runtime test.

The [SDL3 consumers](sdl3.md) exercise offscreen software rendering,
PNG/JPEG images, FreeType rasterization and HarfBuzz Arabic shaping. CMake and
pure-C pkg-config consumers must link statically, including after moving the
SDK with its original prefix unavailable. Python 3 generates the test font;
no system font package or desktop session is required.
The [Dear ImGui consumer](imgui.md) additionally renders widgets and font-atlas
pixels through SDL3's software backend, checking both installed package interfaces.
The GLib/GIO smoke consumer uses relocatable `gio-unix-2.0` metadata and tests
PCRE2 matching, a libffi-backed GObject closure, a zlib gzip round trip and
a Unix input stream in the same static PIE executable. GLib requires host
Meson 1.4 or newer. Its Meson cross build uses the selected target libraries
and the GVDB sources bundled in the upstream GLib archive.

For a quick library-only reproduction with an existing verified compiler:

```sh
make -C libs ARCH=riscv64-linux-musl \
  TOOLCHAIN=/path/to/dyne/gcc-musl \
  PREFIX="$PWD/.cache/install/riscv64-linux-musl"
TOOLCHAIN=/path/to/dyne/gcc-musl \
TARGET_PREFIX="$PWD/.cache/install/riscv64-linux-musl" \
  make smoke ARCH=riscv64-linux-musl
```

This does not validate a fresh compiler bootstrap or the Alpine environment.
The `PREFIX` must be dedicated to this package set: configuration changes remove
and reconstruct it to avoid retaining obsolete headers and libraries.

### Relocation and the companion GitHub action

Preparation runs `scripts/relocate-metadata.py` to make target pkg-config and
CMake library metadata relative to its installed location. Keep this helper and
the C++20/libcurl consumers in `tests/curl/` in sync with dyne/musl-action.
`make smoke` checks both libcurl's pkg-config static flags and `CURL::libcurl`,
including its SSH2/zlib/LibreSSL dependency closure. Disable pkgconf's automatic
prefix repair in these tests so it cannot hide malformed package metadata.

The published v2.5.0 archives contain build-host paths in this metadata. The
repaired action normalizes verified extractions for compatibility. For a manual
installation of an affected archive, use this source checkout's helper:

```sh
python3 scripts/relocate-metadata.py /path/to/dyne/x86_64-linux-musl
TOOLCHAIN=/path/to/dyne/gcc-musl \
TARGET_PREFIX=/path/to/dyne/x86_64-linux-musl make smoke ARCH=x86_64-linux-musl
```

Then move the SDK again and repeat with a fresh `SMOKE_BUILD_DIR`. The original
build/install prefix must be unavailable. A plain compiler smoke test is
insufficient: v2.5.0's compiler worked while its curl package metadata failed.
Keep published release archives immutable; ship corrected packaging in a new
release. Manual repair changes extracted metadata, not the release archive.

Static-PIE consumers also need a correctly compiled CMake capability probe.
`tests/cmake/RequireStaticPIE.cmake` scopes `-fPIE` to the probe and stops
configuration if support is unavailable. Older CMake releases may otherwise
compile a non-PIE probe object, reject it on ARM/RISC-V, and silently build
ordinary static executables despite `POSITION_INDEPENDENT_CODE=ON`. The final
ELF DYN check must remain enabled. This caused consumer checks to fail against
v2.5.1 even though its static-PIE compilers and published archives were valid;
fix the consumer probe rather than replacing those assets.

After publication, the release workflow calls `action-consumer.yml` against the
exact tag. It installs through the companion action, checks warm cache behavior,
relocates the result and runs static consumers on all four targets. Only x86_64
programs execute. Run the same workflow manually to validate an existing public
release without republishing it. Set `static_x11` to select the separate X11
archive from v2.12.0. New releases are installed and tested through their
standard archives. If validation fails, fix the action or publish a new
toolchain release as appropriate, then rerun validation.

## Sources and package changes

`sources.urls` records a key, its canonical origin URL, and any additional
HTTPS mirrors. Add a mirror only after its archive matches the existing
SHA-256 pin in `sources.sha256`. aria2 receives the full list and uses it to
recover from unavailable endpoints.
Packages use official release archives; config.sub comes from
[GNU Gnulib's upstream mirror](https://github.com/coreutils/gnulib/blob/52b0cbbc7bc3be8137ea0a71be48f62d68aa98ff/build-aux/config.sub)
at immutable commit `52b0cbbc7bc3be8137ea0a71be48f62d68aa98ff` using its raw
repository URL. This is the same GNU config revision `3d5db9ebe860`: both copies
have Git blob ID `8d39c4ba39fe355d2282cc414828c01b762df133` and SHA-256
`75d5d255a2a273b6e651f82eecfabf6cbcd8eaeae70e86b417384c8f4a58d8d3`.
The original revision key and checksum remain unchanged. Savannah's cgit
frontend returned intermittent 404s, and its Git endpoint subsequently exhausted
all three fetch attempts with slow-transfer/time-limit failures on two master
CI targets. The default build therefore does not depend on either endpoint.
Do not replace the immutable commit with a branch such as master.

For deliberately selected Git inputs, the downloader also supports
`git+https://REPOSITORY.git#FULL_40_HEX_COMMIT:relative/path`.
The downloader shallow-fetches that exact commit into a private temporary bare
repository and reads the blob. Git and `timeout` are required for fresh
Git inputs. Fetches have a 120-second limit and at most three attempts; revision,
file type and SHA-256 are checked before publishing. Temporary state is removed
on failure. Use a full commit, not a branch/tag or abbreviated revision.
The config.sub routing uses the same pinned bytes as before. Each published SDK
release includes `SOURCE-ARCHIVES.tsv` with the filename, canonical origin URL,
and SHA-256 of every source input selected for the four release builds. The URL
identifies the pinned upstream source even when CI fetched the bytes from a
mirror or restored them from its verified cache.

The old `SOURCES_URL` mirror override has been removed; setting it no longer
changes build downloads. For a test fixture or deliberately managed source
location, supply a complete `SOURCE_URLS=/absolute/path/to/urls` manifest instead;
the committed checksums still apply. Local caches are retained and reverified,
so repeat builds do not redownload intact inputs. These cache directories are
local build state, separate from the GitHub Actions source cache.

`scripts/download.sh` accepts URL, destination, SHA-256 manifest, optionally
a manifest key and URL manifest. An empty URL selects the key from the URL
manifest. An explicit URL takes precedence. Existing files are verified on each build; corrupt caches fail
closed. Remove only the identified corrupt cache entry before retrying. New
downloads use aria2 with bounded retries in a private directory beside the
destination. A file is moved into place only after SHA-256 verification.

Compiler downloads use `gcc-musl/sources/`; library downloads use
`.cache/sources/`. `gcc-musl/sources/GNUmakefile` delegates to the compiler's
`fetch-sources` target, using the selected configuration. It is no longer a
second manually maintained archive list. An external `SOURCES` directory is
read-only input and must already contain the selected archives and config.sub.

For a new compiler version, update the base version and selected configurations,
add the filename's legacy `gcc-musl/hashes/*.sha1` catalog entry and its stronger
`sources.sha256` entry, and port the version-specific patches. The SHA-1 files
still identify supported archive names; SHA-256 enforces build-time integrity.
For config.sub, the manifest key includes `CONFIG_SUB_REV` even though the cached
filename is `config.sub`. A changed revision requires replacing the old cached
config.sub with the verified new one. Update the full repository commit in the
URL and the original GNU config revision key/configuration together; hash the
exact blob bytes, not an archive of the repository. When using Gnulib's copy,
record its commit separately and verify that its blob matches GNU config.

For libraries, update the version/archive variables in `libs/GNUmakefile`,
`sources.urls` and the SHA-256 manifest. Use the upstream release archive URL;
no Dyne source-cache publication is needed.
Adapt extraction or build options if upstream packaging changed. Add a new
library's installed-file target and its prerequisite edges to the build graph;
ensure the smoke test actually links its API. Update the public component list.

Digest provenance for the initial SHA-256 manifest: compiler archives and
config.sub were checked against this repository's existing committed SHA-1 pins
before recording SHA-256. All seven library archive digests were also compared
against exact upstream HTTPS downloads (ncurses via ftp.gnu.org; the others via
the upstream URLs recorded in the component list below). This is integrity
pinning, not a claim that upstream release signatures were independently audited.
Future updates should verify upstream signatures or published digests where
available before accepting new pins.

| Component | Upstream source |
| --- | --- |
| LibreSSL | https://ftp.openbsd.org/pub/OpenBSD/LibreSSL/ |
| zlib-ng | https://github.com/zlib-ng/zlib-ng/releases |
| curl | https://curl.se/download/ |
| libssh2 | https://libssh2.org/download/ |
| ccache | https://github.com/ccache/ccache/releases |
| ncurses | https://ftp.gnu.org/gnu/ncurses/ |
| Readline / History | https://ftpmirror.gnu.org/readline/ |
| libuuid | https://www.kernel.org/pub/linux/utils/util-linux/ |
| libmagic | https://www.astron.com/pub/file/ |
| GLib / GIO | https://download.gnome.org/sources/glib/ |
| PCRE2 | https://github.com/PCRE2Project/pcre2/releases |
| libffi | https://github.com/libffi/libffi/releases |
| Kyoto Cabinet | https://dbmx.net/kyotocabinet/pkg/ |
| Boost headers | https://www.boost.org/releases/latest/ |
| SQLite | https://sqlite.org/download.html |
| ZeroMQ | https://github.com/zeromq/libzmq/releases |
| libsodium | https://github.com/jedisct1/libsodium/releases |
| GnuTLS | https://www.gnutls.org/download.html |
| Nettle (compatible 3.x) | https://ftp.gnu.org/gnu/nettle/ |

Readline uses GNU's official mirror redirect. The direct GNU FTP host stalled
while serving the archive to GitHub Actions runners. The mirror serves the
same release archive, which the downloader checks against the pinned SHA-256.

LunaSVG builds as C++17 against the separately pinned static PlutoVG library.
Update both pins in `libs/media.mk` and the source manifests. The FFmpeg
registration patch and `libs/ffmpeg-lunasvg/` adapter enable SVG decoding
in the bundled FFmpeg. The SDK allows embedded raster images in SVG and
disables image references to local files.

### Repeatable upstream update procedure

1. Record the date and check **stable releases** on each project's official
   website, release listing or API. Do not guess version numbers, use snapshots
   or assume GitHub tags are releases. Check unchanged packages too. For GitHub
   releases, for example:

   ```sh
   gh api repos/zlib-ng/zlib-ng/releases/latest --jq '{tag: .tag_name, prerelease, url: .html_url}'
   gh api repos/ccache/ccache/releases/latest --jq '{tag: .tag_name, prerelease, url: .html_url}'
   gh api repos/libssh2/libssh2/releases/latest --jq '{tag: .tag_name, prerelease, url: .html_url}'
   ```

2. Follow the actual release download links. Download into an ignored staging
   directory using `aria2c --dir=<staging-dir> --out=<filename> <exact-url>`.
   Compare published hashes or verify release signatures against upstream key
   fingerprints where available, then compute `sha256sum` of those exact bytes.
   Record the verification method and any signature-verification limitation.
   Renaming an archive is safe; repacking it changes the digest. In particular,
   zlib-ng's GitHub tag archive has a numeric URL but a `zlib-ng-VERSION` root;
   ccache's release asset is different from its GitHub-generated tag archive.
3. Update `sources.urls` and `sources.sha256` together. Update the compiler base
   pins and **both** `config.*.mak` variants, or the library variables. Add one
   supported `hashes/<archive>.sha1` entry for each selected compiler input.
   Choose an archive format upstream actually provides (MPC 1.4.1 uses xz).
   For a new Linux major version, use the corresponding upstream `vN.x` URL.
4. Compare pristine sources with every old version-specific patch. Preserve
   needed changes, drop already-integrated fixes, and record why in
   `gcc-musl/patches/README.md`. Check upstream musl-cross-make for post-release
   libc fixes. Keep patch provenance at an exact commit. Verify the full patch
   sequence without fuzz, then exercise the real cowpatch/extraction build.
   Do not run a whole-project `clean` while another target is building.
5. Run `make test` and ShellCheck, then `make -C libs fetch` and compiler
   `fetch-sources`. These verify caches; they never bless changed bytes by
   recomputing the committed hashes. A corrupt entry must be removed explicitly.
   Run clean compiler/library builds for all four targets, `make prepare`,
   `make smoke`, and archive checks. A library-only build with an old compiler
   does not validate a toolchain update. Native execution and foreign linking
   are different evidence; record which actually ran.
6. Update the component lists in `AGENTS.md` and `docs/readme.md`, and record
   build evidence and limitations. The offline source inventory check catches
   missing URLs/checksums/compiler catalog entries in either build flavor.
   PR CI runs the complete Alpine matrix; publish only after it passes.

### Stable releases checked on 2026-10-31

| Component / official release listing | Previous | Selected |
| --- | --- | --- |
| [GCC](https://gcc.gnu.org/) | 15.1.0 | 16.2.0 |
| [binutils](https://sourceware.org/binutils/) | 2.44 | 2.47 |
| [musl](https://musl.libc.org/releases.html) | 1.2.5 | 1.2.6 + upstream fixes |
| [Linux headers](https://www.kernel.org/) | 5.8.5 | 7.3.1 |
| [GMP](https://gmplib.org/) | 6.1.2 | 6.3.0 |
| [MPC](https://www.multiprecision.org/mpc/) | 1.1.0 | 1.4.1 |
| [MPFR](https://www.mpfr.org/mpfr-current/) | 4.0.2 | 4.2.2 |
| [LibreSSL](https://www.libressl.org/) | 4.1.0 | 4.4.0 |
| [zlib-ng](https://github.com/zlib-ng/zlib-ng/releases/latest) | 2.2.4 | 2.3.3 |
| [curl](https://curl.se/download.html) | 8.15.0 | 8.23.0 |
| [ccache](https://ccache.dev/) | 4.11.3 | 4.14.2 |
| [libssh2](https://github.com/libssh2/libssh2/releases/latest) | 1.11.1 | 1.11.1 (unchanged) |
| [ncurses](https://invisible-island.net/ncurses/announce.html) | 6.6 | 6.6 (unchanged) |
| [Kyoto Cabinet](https://dbmx.net/kyotocabinet/pkg/) | 1.2.80 | 1.2.80 (unchanged) |

For this update, new archives were downloaded from their exact upstream HTTPS
URLs. LibreSSL was compared with OpenBSD's published `SHA256`, Linux with
kernel.org's `sha256sums.asc`, and ccache with the release asset's SHA-256 in
GitHub's API. GnuPG is unavailable locally, so detached release signatures were
not verified. The other new digests pin the upstream HTTPS bytes; they are not
an independent signature-verification claim. The unchanged inputs retain
their previously verified digests. Linux's version selects API headers, not a
kernel image or a blanket minimum runtime kernel requirement.

The update's static-PIE smoke check exposed a pre-existing gap: the patched GCC
link specs alone cannot link non-PIC objects in `libc.a` into a PIE. Both Dyne
flavors now configure musl with `CFLAGS=-fPIC`. Applications must also compile
PIE objects with `-fPIE`; smoke checks link and inspect both `-static-pie` and
`-static -pie`, and execute them on the native target.

ccache's optional third-party source downloads are version/hash-pinned by the
upstream build scripts inside its verified release archive. They are separate
from this repository's top-level source mirror.

## Added target dependencies (2026-11-01)

Boost 1.92.0 and libsodium 1.0.22 archive SHA-256 values were compared with the
GitHub release asset digests. SQLite 3.54.1 was compared with the download page's
SHA3-256, then recorded as SHA-256. ZeroMQ 4.3.5 matches Bitcoin Core 32.1's
pinned SHA-256. GnuTLS 3.8.13's detached release signatures were verified with
the official GnuTLS release keyring (signing fingerprints
`5D46CB0F763405A7053556F47A75A648B3F9220C` and
`A6AB53A01D237A94F9EEC4D0412748A40AFCC2FB`). Nettle 3.10.2's SHA-256 was
computed from the official GNU HTTPS archive; its signature has not been
independently verified. GMP reuses the existing 6.3.0 compiler source pin.
These describe the checks performed for this update, not an automatic trust or
signature check on every build. Normal builds verify all selected SHA-256 pins.

GnuTLS needs Nettle >= 3.10; Nettle 4 is an API change, so use the maintained
3.x line until a clean build proves compatibility. GMP's old configure probes
need `-std=gnu17` with GCC 16's default C23, and its assembly build needs host
`m4`. The Alpine package list includes it. CMake launcher discovery uses the
host PATH, excluding packaged foreign-target `bin/ccache` executables. New static package metadata and
ZeroMQ patches are covered by file targets and fingerprint tests; missing
metadata triggers reinstallation. Read [bitcoin.md](bitcoin.md) before changing
this graph or enabling more optional crypto libraries.

## Release ordering and recovery

The release job consumes four archives from the same validated workflow run.
It requires one SDK per target and writes one SHA-256 entry per archive.
Only then does semantic-release select and
tag a version on master. The canonical tag format is `vX.Y.Z`; all publication
steps use the action's actual Git-tag output and verify that it points to the
workflow's checked-out commit.

The workflow stages a draft GitHub release and uploads all assets, updates the
file mirror, then publishes the GitHub release. The changelog plugin was removed
because it generated an uncommitted file in an ephemeral job; generated release
notes are used directly instead. There is no npm publication.

Tags are retained on failure. To recover an incomplete publication, inspect the
existing tag, draft/public GitHub release, and file mirror first. Then dispatch
the workflow at the retained tag with the matching `release_tag` input:

```sh
gh workflow run main.yml --repo dyne/musl --ref vX.Y.Z -f release_tag=vX.Y.Z
```

This rebuilds and validates that exact commit, checks the existing tag identity,
and retries asset upload with replacement. It does not run semantic-release or
create a new version. An already-public release is refused to protect published
assets; repair its mirror using the existing published archives, rather than
silently substituting another build. A manual dispatch without `release_tag` validates only.
This retry facility applies to tags containing this workflow version. Legacy
bare tags and old workflows need deliberate recovery; do not manufacture or
delete tags to work around the identity check.

Required CI credentials remain `GITHUB_TOKEN` with contents-write permission in
the release job and `FILES_SSH_HOST`, `FILES_SSH_USER`, `FILES_SSH_KEY`, and
`FILES_SSH_PORT`. Pull-request build jobs have read-only repository permissions
and receive no mirror credentials.

The mirror still uses the established unversioned archive names in
`/srv/ftp/musl`. SCP updates across multiple files are not transactional; a failed
upload may leave a mixed set until retried. Verify the checksum file against all
four downloaded archives after publication. GitHub publication happens only
after SCP succeeds, and retrying the retained tag repairs partial uploads.

The build baseline pins Ubuntu 24.04 and Alpine v3.24, and pins semantic-release
to 24.2.7. Alpine package revisions, action major-version tags, and other host
packages can still evolve: this is not a bit-for-bit reproducible build claim.
