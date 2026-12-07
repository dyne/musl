# FreeJ SDK dependencies

The SDK supplies SDL **3.4.20** with static ALSA playback, SDL_image **3.4.8**
with TIFF and WebP support, and SDL_ttf **3.2.2**. It also supplies static
S-Lang, FFTW3, libsamplerate, liblo, Ogg, Vorbis and Vorbisenc, Theora,
libshout and Speex. FFV1, libvpx VP9, libopus and the limiter are available
through [FFmpeg](ffmpeg.md).

Use the target's `lib/pkgconfig` with `pkg-config --static` for the
development libraries. FreeJ owns the application-specific CMake integration
and its SpiderMonkey and Firefox builds.

## PipeWire and frei0r

The PipeWire archive includes FreeJ's built-in native protocol, client-node,
and SPA support. Set `PIPEWIRE_CONFIG_DIR="$SDK/share/pipewire"` to select
its client configuration when running an embedded client. Audio connections
use a running PipeWire service on the target system.

`$SDK/lib/libfrei0r-bundle-static.a` provides Brightness, Invert0r and
onecol0r. Set FreeJ's `FREEJ_FREI0R_BUNDLE` to the SDK target directory.
The FreeJ PipeWire and frei0r patches are recorded in the
[SDK patch notes](https://github.com/dyne/musl/blob/master/libs/patches/README.md).
