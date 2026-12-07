# FreeJ dependencies and Firefox

The SDK supplies SDL **3.4.20** with static ALSA playback, SDL_image **3.4.8**
with TIFF and WebP support, and SDL_ttf **3.2.2**. It also supplies static
S-Lang, FFTW3, libsamplerate, liblo, Ogg, Vorbis and Vorbisenc, Theora,
libshout and Speex. FFV1, libvpx VP9, libopus and the limiter are available
through [FFmpeg](ffmpeg.md).

Use the target's `lib/pkgconfig` with `pkg-config --static` for the
development libraries. The application-specific CMake integration lives in
FreeJ.

## PipeWire and frei0r

The PipeWire archive includes FreeJ's built-in native protocol, client-node,
and SPA support. Set `PIPEWIRE_CONFIG_DIR="$SDK/share/pipewire"` to select
its client configuration when running an embedded client. Audio connections
use a running PipeWire service on the target system.

`$SDK/lib/libfrei0r-bundle-static.a` provides Brightness, Invert0r and
onecol0r. Set FreeJ's `FREEJ_FREI0R_BUNDLE` to the SDK target directory.
The FreeJ PipeWire and frei0r patches are recorded in the
[SDK patch notes](https://github.com/dyne/musl/blob/master/libs/patches/README.md).

## SpiderMonkey and Firefox

The **x86_64** SDK packages standalone SpiderMonkey **161.0.1** built for
musl. Its static archive and public headers are available through the
`mozjs-161` pkg-config module. Link C++ consumers with
`pkg-config --static --cflags --libs mozjs-161`. The build uses the Firefox
source release and the standalone build's Rust and C++ support objects.

The **x86_64** and **AArch64** SDKs also include Firefox **161.0.1**, built
for musl by Alpine. Run `"$SDK/bin/firefox"` on the target system with
bubblewrap and Linux user namespaces available. The launcher mounts the
private browser runtime, maps your home directory to `/home/browser`, and
uses the session's X11 or Wayland socket. Browser shared libraries live
under `$SDK/share/firefox/root`.

The Alpine package lock for each architecture records the exact signed
APK closure and its SHA-256 digests. The bundled copy is in
`$SDK/share/firefox/packages.lock`. Use `make firefox ARCH=<tuple>` to
build just the browser runtime. `make prepare FIREFOX=0` prepares the
development SDK without the browser step.
