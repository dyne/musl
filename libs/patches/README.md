# Library patches

The ZeroMQ 4.3.5 patches are copied from Bitcoin Core 32.1, commit
`f0de87f040621468b956f01f526a43a010310501`, directory
[`depends/patches/zeromq`](https://github.com/bitcoin/bitcoin/tree/f0de87f040621468b956f01f526a43a010310501/depends/patches/zeromq).

- `cmake_minimum.patch`: declare CMake 3.16 before project(), supporting CMake 4.
- `cacheline_undefined.patch`: compare getconf's `undefined` result as a string,
  not a number (upstream zeromq/libzmq#4711).
- `add_new_include.patch`: explicit `<new>` includes for modern compilers,
  upstream patch commit `2e8a6ccb414ca79636392604893c79c3b0d00dc4`.
- `no_librt.patch`: clock_gettime is provided by musl; omit obsolete librt
  discovery and exported link requirements (upstream zeromq/libzmq#4702).

Patches apply without fuzz after verified extraction. Their contents participate
in the library configuration fingerprint, so edits force a fresh extraction.
When changing ZeroMQ versions, check each patch against the pristine release.

`static-crypto-dependencies.patch` is maintained by dyne/musl. It replaces
raw absolute GnuTLS/libsodium library paths with pkg-config imported targets,
resolves their static dependency closure, recreates those targets in the
installed ZeroMQConfig.cmake and records libsodium in Requires.private. Missing
requested crypto backends fail configuration instead of disabling encryption.
This is required for static linking and relocating the installed SDK.

The profile enables TCP/IPC/inproc, WebSockets, WSS via GnuTLS, CURVE via
libsodium and POSIX threads. WebSockets require ENABLE_DRAFTS=ON in 4.3.5;
applications opt into the exposed draft API. LibreSSL is not a supported ZeroMQ
backend. Absent NSS, libbsd, OpenPGM and NORM backends are explicitly disabled.
GnuTLS reuses existing zlib-ng through its own static dependency graph.

## HarfBuzz 15.0.0

`static-freetype-export.patch` replaces the absolute FreeType archive in the
CMake export with a pkg-config imported target carrying FreeType's static zlib
closure. `libs/cmake/harfbuzzConfig.cmake` recreates it and Threads in consumers,
then loads the upstream export as `harfbuzz-targets.cmake`. This keeps the
static SDK relocatable. Both the patch and package helper invalidate library
state. Recheck the export and installed consumer when upgrading HarfBuzz.

## Readline 8.3

`readline83-001.patch` through `readline83-006.patch` are unchanged official
patches from https://ftp.gnu.org/gnu/readline/readline-8.3-patches/, checked on
2026-11-07. They apply sequentially with `patch --fuzz=0 -p0`, including their
upstream `patchlevel` changes. The tracked patch bytes participate in the
library configuration fingerprint. Recheck the complete upstream patch series
when updating Readline.

The archive SHA-256 pin was computed from the exact GNU HTTPS release bytes.
Its detached signature verified against the key linked by the upstream
maintainer at https://tiswww.case.edu/php/chet/gpgkey.asc, fingerprint
`7C0135FB088AAF6C66C650B9BB5869F064EA74AB` (no independent trust certification).

## SDL 3.4.20

`fbdev.patch` registers the SDK's Linux framebuffer backend from
`libs/sdl-fbdev/SDL_fbdevvideo.c` in both profiles. Recheck SDL's internal
video callbacks and the framebuffer smoke test when updating SDL.

`static-x11.patch` makes SDL export the SDK's `DyneX11::` targets for static
X11 linkage. The standard build applies it before configuring SDL. The targets
use the installed prefix and include the transitive XCB and Xau dependencies.

## FreeJ SDK dependencies

`static-codec-dependencies.patch` makes SDL_image 3.4.8's static CMake
targets carry TIFF's zlib and WebP's SharpYUV dependencies.

`cmake-policy-range.patch` corrects libsamplerate 0.2.2's CMake version range
so CMake 4 uses the intended 3.18 policy level.

The PipeWire native client patch, the frei0r shader exclusion, and the
SpiderMonkey static stack patch come from dyne/FreeJ at
`74d1f3d1a47ada26dc3940686e36414fb7ec58b2`, under `tests/`.
The PipeWire SDK patch installs the static archive and records its
private linker dependencies. Its SDK client configuration selects the
embedded native protocol and client-node modules.

The SpiderMonkey configure patch allows static libstdc++ linkage for the
standalone engine. Packaging combines its engine, Rust and runtime
support objects and leaves environment access to musl.
`alpine-standalone-cargo-linker.patch` lets Cargo's Alpine host tools use the
host linker when the standalone target and host share the same Rust tuple.
