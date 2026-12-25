# Working on dyne/musl

## Identity and startup

This is **dyne/musl**, a GCC/musl cross-toolchain and bundled-library project,
not the upstream musl libc source repository or an Alpine package repository.
musl supplies the C/POSIX runtime on Linux; GCC, binutils, libgcc and libstdc++
compile and link C/C++ applications against it. Static applications avoid a
dependency on the destination distribution's shared libc. Architecture, ABI,
CPU features, kernel interfaces and runtime data still matter.

The Git root is this directory; its parent is a workspace with a pointer here.
Start with `git status --short`, `git log -5 --oneline` and `git remote -v`.
The origin is `git@github.com:dyne/musl`. Treat the current files as authoritative
when they differ from historical notes or external musl-cross-make documentation.

Historical research baseline (2026-10-31): master was at `5840222`; the latest
published binaries were [2.2.0](https://github.com/dyne/musl/releases/tag/2.2.0)
from `5a5f419`. Both bare and v-prefixed tags existed. HEAD's
[release run](https://github.com/dyne/musl/actions/runs/25759592719) failed during
library builds, but detailed logs expired (HTTP 410). The original Kyoto Cabinet
recipe subsequently compiled for all four targets with the published compilers;
that does not establish the historical failure's cause. Recheck remote state
before making claims about what is currently published.

## Source map

| Path | Purpose |
| --- | --- |
| `GNUmakefile` | Build ordering, Alpine setup, compiler state, libraries, preparation, smoke/tests/clean |
| `gcc-musl/Makefile` | Source verification, extraction/patching, litecross orchestration |
| `gcc-musl/litecross/Makefile` | Binutils, GCC, musl bootstrap and userspace kernel headers |
| `gcc-musl/config.static-small.mak` | Default static host tools, size optimization |
| `gcc-musl/config.shared-optim.mak` | Alternate dynamically linked, host-native optimization |
| `gcc-musl/config.mak.dist`, `presets/` | Upstream examples; presets are inside gcc-musl |
| `gcc-musl/hashes/`, `gcc-musl/patches/` | Supported archive names and version-specific patches |
| `gcc-musl/sources/GNUmakefile` | Delegates fetching to the selected compiler configuration |
| `sources.urls`, `sources.sha256`, `scripts/download.sh` | Exact upstream URLs and integrity checks for new and cached inputs |
| `scripts/toolchain-state.sh` | Invalidates selected compiler build/install state when inputs change |
| `scripts/compiler-cache.sh`, `scripts/check-ccache.sh` | GCC/frontend cache identity and real bootstrap C/C++ hit probes |
| `libs/GNUmakefile`, `libs/media.mk`, `libs/ffmpeg.mk` | Library versions, dependency graph, per-target sources and installation |
| `settings.cmake` | Consumer/internal cross-compilation settings |
| `prepare.sh`, `scripts/smoke.sh`, `tests/` | Package preparation, real C/C++ checks, offline regression suite |
| `scripts/relocate-metadata.py`, `tests/curl/` | Relocatable pkg-config/CMake metadata and static C++20/libcurl consumers |
| `.github/workflows/main.yml`, `.releaserc` | Validation before tagging; publication and retry |
| `docs/maintenance.md` | Detailed package-update, validation and recovery runbook |
| `docs/`, `.github/workflows/website.yml` | VitePress site and independent Pages deployment |

`README.md` is a symlink to `docs/readme.md`; edit its destination and preserve
the link. Preserve Make recipe tabs. This is a Make/shell/CMake build repository,
with no root npm application or CMake project. Never commit caches, extracted
sources or staged toolchains. They are ignored; inspect Git status and stage
deliberately.

## Host, targets and layout

Every shipped compiler runs on **x86_64 Linux**. Its target is one of:

| ARCH / GCC TARGET | Release suffix |
| --- | --- |
| `x86_64-linux-musl` (default) | `x86_64` |
| `arm-linux-musleabihf` | `arm_hf` |
| `riscv64-linux-musl` | `riscv_64` |
| `aarch64-linux-musl` | `arm_64` |

Staging is `dyne/gcc-musl/` for compiler tools and their internal
`<tuple>/` libc sysroot, and `dyne/<tuple>/` for extra libraries, headers,
pkg-config files and target utilities. Archives contain `dyne/` and are intended
for extraction under `/opt`. Multiple target directories can coexist.
The portable host tools and x86_64 target each use
`-march=x86-64 -mtune=generic`. The alternate shared-optim flavor uses
`-march=native` for host tools and has stronger host/environment dependencies.

## Build mechanics and commands

The wrapper selects a configuration and checks compiler state. musl-cross-make
verifies sources, makes pristine `*.orig` trees and patched trees using
`cowpatch.sh`, then creates `gcc-musl/build/local/<tuple>/`. Litecross builds
binutils and the GCC compiler first. Its in-tree xgcc configures musl; musl
headers permit building libgcc, then libc is staged, then GCC's remaining target
libraries are built. Linux's headers_install supplies API headers, not a kernel.
The intermediate stages use `.lc_*` stamps.

From the Git root, on a host allowing privileged chroots:

```sh
export ARCH=x86_64-linux-musl
sudo make chroot
/alpine/enter-chroot make prepare
/alpine/enter-chroot make smoke
/alpine/destroy --remove
```

`prepare` depends on `libs`, which depends on `gcc`; root stages always enter
their sub-builds rather than skipping all libraries when SSL already exists.
`BUILD_FLAVOR=static-small` is the default. Pass other make options explicitly
through enter-chroot, e.g. `make prepare BUILD_FLAVOR=shared-optim`.
The legacy root MUSL_CONFIG flavor alias is accepted but cleared before entering
musl-cross-make, where MUSL_CONFIG means musl configure arguments.

Alpine is pinned to branch `v3.24` on x86_64, with required tools explicitly
installed. The bind mount exposes `./dyne` at the same working-directory path
inside and outside the chroot. The generated entry script preserves ARCH, CI and CCACHE_*
and handles sudo. Host mount privileges are required for `/alpine`; a restricted
workspace alone cannot reproduce this environment.

Library sources/build directories are under `build/libs/<tuple>/<package>/`.
Their configuration fingerprint includes recipes, flags, package versions,
toolchain identity and checksums. Changes recreate the dedicated target library
prefix to remove obsolete files. Do not point PREFIX at a shared installation
directory. `make clean` removes staged outputs and build state; verified download
caches remain. The compiler's distclean preserves the tracked sources GNUmakefile.

For isolated library work with an existing compiler, use the explicit
TOOLCHAIN/PREFIX commands in [maintenance](docs/maintenance.md). This does not
validate a fresh compiler bootstrap. Avoid concurrent independent compiler
builds in the same checkout; they share the selected config symlink and sources.

## Pinned inputs and updates

Current default compiler inputs: GCC **16.2.0**, binutils **2.47**, musl **1.2.6**,
Linux headers **7.3.1**, GMP **6.3.0**, MPC **1.4.1**, MPFR **4.2.2** and
config.sub revision **3d5db9ebe860**. Check both configuration variants and base
Makefile when updating; ISL is unselected. C/C++ are enabled. The default host
tools use static linking, `-Os` and the base x86-64 ISA. NLS, sanitizer, mudflap and LTO are
disabled. Host ccache is used when available, including musl's in-tree xgcc and
GCC target runtimes through STAGE_CC_WRAPPER. The frontend-content namespace
helper also hashes the target assembler and wraps library configure/build/install commands; do not replace
generated target compiler flags or add unsafe ccache timestamp sloppiness.
Both flavors build musl's static archive with `-fPIC` for static-PIE linkage;
PIE applications must compile their own objects with `-fPIE` too.
See [the compiler policy and package exceptions](docs/maintenance.md#compiler-optimisation-and-cpu-compatibility).
The smoke projects use `tests/cmake/RequireStaticPIE.cmake` to compile CMake's
PIE capability probes with `-fPIE` as well. Older CMake otherwise rejects
non-PIE ARM/RISC-V probe objects and silently omits PIE linker flags. Keep a
failed capability probe fatal and retain the ELF DYN assertions.

Bundled versions in `libs/GNUmakefile`: LibreSSL **4.4.0**, zlib-ng **2.3.3**,
curl **8.23.0**, libssh2 **1.11.1**, ccache **4.14.2**, ncurses **6.6**, Kyoto
Cabinet **1.2.80**, Boost headers **1.92.0**, SQLite **3.54.1**, ZeroMQ **4.3.5**,
libsodium **1.0.22**, GnuTLS **3.8.13**, target GMP **6.3.0** and Nettle/hogweed
**3.10.2**. See [Bitcoin dependencies](docs/bitcoin.md) for update instructions.
ZeroMQ enables CURVE/libsodium and WSS/GnuTLS with the required draft API;
applications still configure keys, authorization and TLS certificate trust.
GnuTLS statically reuses zlib-ng, bundles libtasn1/libunistring and uses target
Nettle 3/GMP (distinct from GCC's host GMP). Nettle 4 changes the API. GMP's
configure uses GNU C17 for compatibility with GCC 16. Crypto `.pc` files are
relocatable, ZeroMQ exports its static dependency closure, and settings.cmake
isolates pkg-config from host libraries. `libs/patches/README.md` records the
GCC/CMake/musl/crypto export patches; patch hashes invalidate library state.
Boost installs all headers with CMake metadata for Bitcoin's header-only
multi_index/test closure; compiled Boost libraries are absent.
Avena's C++17/thread/atomic and OpenSSL-compatible TLS dependencies are already
bundled; see `docs/avena.md`. Its tests need host OpenSSL (set
AVENA_OPENSSL_EXECUTABLE explicitly), not the target LibreSSL CLI.
SDL 3.4.20, SDL_image 3.4.8, SDL_ttf 3.2.2, FreeType 2.15.0 and HarfBuzz 15.0.0
provide the SDK's software-rendering features in `docs/sdl3.md`. The standard
archive supports offscreen rendering, explicit `SDL_VIDEO_DRIVER=fbdev` for
`/dev/fb0`, and X11 windows and input through bundled static X.Org libraries.
X11 locale data lives in `share/X11/locale`. Local builds can use
`SDL_PROFILE=headless` to omit X11.
The standard profile also builds Wayland client, cursor, EGL window and server
archives against target libffi. `libs/wayland.mk` installs the protocol data and
the separately compiled x86-64 host scanner. SDL's graphical window driver
uses X11 and can connect to XLibre. See `docs/sdl3.md` for the display test
and relocated Wayland consumer checks.
Image codecs are built in;
FreeType uses target zlib but disables its reverse HarfBuzz dependency.
HarfBuzz's FreeType/zlib CMake closure is patched and restored by
`libs/cmake/harfbuzzConfig.cmake`; patch/helper hashes invalidate library state.
SDL smoke tests use an original generated test font, including an Arabic GSUB
ligature, and validate both CMake and pure-C pkg-config static-PIE consumers.
Dear ImGui 1.93.0 bundles SDL3 platform/SDL_Renderer3 backends in libimgui.a,
with CMake target `imgui::imgui` and pkg-config name `imgui`. Its bundled stb
font rasterizer needs no SDL_ttf/FreeType/HarfBuzz dependency. It does not
automatically shape complex scripts. `libs/cmake/imgui/` supplies packaging
for upstream sources and is fingerprinted. See `docs/imgui.md`; smoke consumers
verify actual widget/font pixels through SDL's offscreen software renderer.
LibreSSL provides OpenSSL-compatible crypto; zlib-ng uses
zlib compatibility mode. curl explicitly depends on SSL, zlib and SSH2.
ncurses builds its wide-character static library without host-tic-dependent
database installation; runtime terminfo comes from the target system.
GNU Readline 8.3 with official patches 001–006 installs libreadline.a,
libhistory.a and all public readline/ headers. It uses target ncursesw for
terminal support; relocatable readline.pc exports -lncursesw for static links.
history.pc needs no terminal library. Smoke tests exercise both packages
separately as static PIE consumers. Preserve the upstream GPL license.
GLib 2.90.1 builds GLib, GObject, GIO, GModule and GThread with host Meson.
It uses PCRE2 10.49, libffi 3.8.1, bundled GVDB and target zlib-ng. The GIO
profile omits TLS, libmount and SELinux integrations. Keep target pkg-config
lookup isolated in the Meson cross file and retain static PIE smoke coverage
for a regex, a generic GObject closure, gzip and a Unix stream.
Kyoto disables zlib and respects selected compile flags instead of upstream's
automatic -march=native/-O2 additions. Packaged ccache targets ARCH and is not a
substitute for the x86_64 host ccache during cross-compilation.

Versions were checked against upstream releases on 2026-11-01 (Nettle 3 API pin); recheck
on every update. Linux supplies userspace headers, not a shipped kernel.
For upgrades, compare upstream richfelker/musl-cross-make with `gcc-musl/`,
preserving Dyne's wrapper. Update configuration/default pins, supported archive
catalog entries in hashes, URL/SHA-256 pins, and version-specific patches.
Musl 1.2.6 integrates the old CVE-2025-26519 patches and carries the three newer
upstream fixes for CVE-2026-107891, CVE-2026-40200 and CVE-2026-6042.
Read `gcc-musl/patches/README.md` for the patch-port record, and update docs.
There is no download_from_dyne.sh and no second explicit source manifest.

Each `sources.urls` row records the canonical upstream URL followed by any
verified mirrors for the same SHA-256 pin. aria2 receives every listed HTTP
location for the selected file. GNU config revision `3d5db9ebe860` remains
pinned through its immutable Gnulib blob. The old `SOURCES_URL` override is
ignored. Build sources are selected from the committed pins.
Local verified download caches remain available for repeat and offline builds.
All selected compiler inputs and library caches are SHA-256 checked on builds.
LunaSVG and PlutoVG are pinned static C++ and C packages. FFmpeg uses the
SDK's LunaSVG adapter to decode SVG into an RGBA frame.
CI publishes `SOURCE-ARCHIVES.tsv` beside each release's SDK archives, using the
canonical URL and SHA-256 for each downloaded build input.
New downloads fail on HTTP errors and publish only after verification. Corrupt
existing inputs fail closed; remove the identified entry before retrying.
An external SOURCES path must already contain all inputs and is treated as
immutable. See maintenance for digest provenance and config.sub revision keys.
config.sub uses an immutable raw repository URL in coreutils/gnulib at commit
`52b0cbbc7bc3be8137ea0a71be48f62d68aa98ff`, path build-aux/config.sub. Its Git
blob `8d39c4ba39fe355d2282cc414828c01b762df133` and SHA-256 exactly match the
original GNU config pin. Savannah's cgit endpoint returned intermittent 404s;
its Git endpoint then timed out/transferred too slowly on two master CI targets.
Keep this routing independent of Savannah; do not use an unpinned branch URL.
The downloader still supports `git+https://REPOSITORY.git#FULL_40_HEX_COMMIT:PATH`
for explicitly selected Git inputs, with bounded retries, timeouts and SHA-256
checks. Git and timeout are required when downloading such inputs.

CI's compressed 2 GiB ccache snapshots are keyed by target, Alpine branch,
and build flavor. Jobs can restore snapshots from the former X11 builds.
PRs can restore
master caches; GitHub isolates PR-written caches to that PR, so they cannot warm
master or other PRs. Master release builds restore master caches. Snapshots are
not merged across jobs. No external remote cache service is configured.
`CCACHE_DIR` is the same workspace `.cache/ccache` path inside/outside Alpine;
CCACHE_* is explicitly whitelisted and compiler_check is content. CI verifies
the chroot settings, requires real C/C++ hits from scripts/check-ccache.sh, saves
stats, then repairs runner ownership before cache upload. See maintenance for
local commands and cache limitations.

## CMake and package checks

Use `-DCMAKE_TOOLCHAIN_FILE=/opt/dyne/gcc-musl/settings.cmake -DARCH=<tuple>`.
ROOT changes the base path; TOOLCHAIN_PREFIX and TARGET_PREFIX can override the
compiler and additional-library locations separately. CMake uses the compiler's
libc sysroot and restricts library/header/package lookup to target roots; build
programs remain host tools. FOR_MUSL_DYNE installs into TARGET_PREFIX.
CCACHE defaults ON for consumers: provide host ccache on PATH or use `-DCCACHE=OFF`.
Launcher discovery excludes the target prefix, whose packaged ccache may be a
foreign executable. GMP assembly generation requires host m4 (installed in Alpine).
FORCE_STATIC adds static runtime linker flags.

Preparation uses Bash, validates ARCH and uses target strip for target files
and host strip for compiler executables. It removes DSOs/libtool metadata for
the selected target while leaving other target sysroots alone, retains license
directories, and copies README.txt/settings.cmake. Python 3 normalizes library
metadata in `scripts/relocate-metadata.py` before packaging. Keep that helper and
`tests/curl/` synchronized with the compatibility copies in dyne/musl-action.

Run `make test` (Python 3.11+ with PyYAML, Make >=4.3, aria2, Git, CMake, cc/c++ and file) and
`shellcheck prepare.sh scripts/*.sh` for changed automation. The offline suite
checks cache failure paths, real Make rebuild/order behavior, cleanup, CMake,
preparation, checksums and tag identity. Install host ccache for the actual
cache-hit regression (required in CI); CCACHE_TEST_BINARY can select an existing
host binary. Tests also check pinned Git blobs, retries/cleanup and chroot cache
environment forwarding. For changed recipes, also run actual
clean target builds. `make smoke` links C against all bundled C libraries and
C++20/thread/atomic/Kyoto code, checks ELF architecture/static dependencies, and
runs x86_64 binaries on compatible hosts. The dependency CMake consumer exercises
Boost/SQLite, libsodium encryption/tamper rejection, CURVE loopback TCP and WSS
with a fresh certificate and wrong-hostname rejection. For package changes,
also validate relocation. A full Bitcoin Core build is optional and is not a
required musl CI or test-suite check. Smoke tests also check the ported static-PIE
link specs and libc sorting/GB18030/regex functionality. Foreign runtime behavior needs hardware
or emulation. Never infer full build success from lint or cross-linking alone.
The [validation report](docs/validation.md) records the initial 28-test result,
fresh native bootstrap, four target library/package checks, and remaining
production-Alpine/foreign-runtime validation limits.

## Release and website

CI validates on PRs, master pushes and manual dispatch. The standard SDK must
pass build and smoke checks on all four targets before a master release.
Canonical tags are **vX.Y.Z**, using new_release_git_tag consistently.
Conventional fix/feat/breaking commits drive patch/minor/major versions,
independently of GCC/musl versions. Archive completeness and the four-entry
SHA256SUMS manifest are checked before tagging; the manifest does not hash itself.

Publication stages a GitHub draft with assets, uploads the established filenames
to /srv/ftp/musl, then publishes GitHub. Tags are preserved on failure.
A manual dispatch with release_tag retries only a tag pointing to that exact
checked-out commit; it refuses to replace an already-public release's assets.
Use the retained tag as --ref when master has advanced.
Without release_tag, dispatch validates only. See maintenance before recovery;
legacy bare tags are historical state, not the new naming convention.

The mirror upload is not transactional across files; partial state requires a
retry and checksum validation. Build logs/configure logs are retained 90 days.
Only the release job has contents-write permission and mirror secrets.
Alpine package revisions and action major tags can still change, so branch/
runner pins are not proof of bit-for-bit reproducibility.

### musl-action compatibility

[dyne/musl-action](https://github.com/dyne/musl-action) is a separate repository
and a supported consumer of these archives. Include it in release maintenance:

1. Inspect its current source/revision and workflows before changing the
   archive names, tag convention, manifest, layout, compiler tuples or host
   requirements. Preserve its `target_arch`, `CC` and `CXX` interface unless an
   action release explicitly documents a breaking change. Archive suffix
   `riscv_64` maps to compiler tuple `riscv64-linux-musl`; the other mappings
   are recorded above. All compilers require an x86_64 Linux host.
2. Keep the installer independent of toolchain version bumps: it should accept
   an exact release tag and optionally `latest`, resolve `latest` once, then
   fetch the archive and `SHA256SUMS.txt` from that same GitHub release. Use
   GitHub's returned tag/asset URLs, including legacy bare tags when explicitly
   selected. A floating mirror is unsuitable for a pinned release. These are
   requirements to verify/implement in the action, not inputs it necessarily
   supports today. Consumers needing reproducible builds should pin both the
   action revision and the toolchain release (and optionally an expected digest).
3. Require successful HTTP responses, an unambiguous manifest entry and a valid
   SHA-256 match before extraction. Never skip verification or downgrade to an
   older release on failure. Key caches by runner host, target, resolved release,
   archive digest and installer schema; prevent a partial restore or old files
   from becoming a mixed installation. A checksum used only as a cache key does
   not verify the archive. Check compiler paths and `-dumpmachine` after install.
4. Test the action on an x86_64 Linux GitHub runner with cold and warm caches for
   all four targets, an explicit release and `latest`. Check exported paths,
   target tuples, C/C++ static linking and ELF machine/no INTERP or NEEDED;
   execute x86_64 binaries, including threads and static PIE. Exercise a relocated
   archive and the CMake consumer with the published package, not only the build
   staging tree. Foreign execution still requires hardware/emulation. Check
   missing tags/assets, HTTP errors and checksum mismatch fail clearly.
5. Before publication, validate candidate archives against the installer where
   possible. After publication, run an action consumer workflow against the
   exact released assets, recording the release tag/digests, action commit and
   CI run URL/results. Make this a post-publication release check; report action
   failures separately from compiler failures. Update action code/tests/docs and
   its own version only when installer behavior or the contract changes; an
   unchanged archive contract should not need an action commit per musl release.

Investigation baseline (2026-11-02): the old action's mirror manifest returned
HTTP 403 while GitHub's v2.5.0 manifest worked. The old installer lacked release
selection/archive verification and used the wrong RISC-V compiler tuple.
Initial compiler/library smoke passed, but quietproof's detailed report exposed
a separate v2.5.0 package defect: libcurl/LibreSSL pkg-config files and CURL/SSH2
CMake metadata retained `/home/runner/work/musl/musl/dyne/<tuple>` paths.
The added C++20/libcurl CMake consumer reproduces `cannot find -lssh2`, `-lz`,
and `-lcrypto` before normalization and passes afterward. `prepare.sh` now
normalizes metadata; the companion action repairs legacy metadata only after
verifying the archive. Do not replace public v2.5.0 assets; publish corrected
packages in a new release. Merge the companion action repair before enabling
the new downstream consumer job, which needs its version/digest inputs.

The release workflow explicitly calls `action-consumer.yml` after publication;
do not rely solely on a `release: published` trigger, because publication uses
GITHUB_TOKEN. The consumer workflow also supports manual dispatch for existing
public releases. It tests the standard SDK on four targets, a warm
archive cache, relocation and static consumers, recording the exact action
revision/tag/digest. For any
claimed static-link failure, capture the archive digest, compiler path/version/
target, exact link command and complete error before attributing it to a release.

Website work uses `cd docs && npm ci && npm run build` (Node 22 in CI).
VitePress uses base /musl/ and deploys docs/.vitepress/dist to GitHub Pages on
master. The independent website workflow watches docs/**. Update its lockfile
when changing dependencies.

musl-cross-make tooling is MIT/Expat (`gcc-musl/LICENSE`, `COPYRIGHT`); patches
and binaries retain their respective upstream licenses, including GNU components.
Preserve notices and source availability when distributing packages.

Primary references: [musl](https://wiki.musl-libc.org/getting-started.html),
[musl-cross-make](https://github.com/richfelker/musl-cross-make),
[semantic-release configuration](https://github.com/semantic-release/docs/blob/main/src/content/docs/usage/configuration.md),
[action v6](https://github.com/cycjimmy/semantic-release-action/blob/v6/README.md).
