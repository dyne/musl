# SDL3 graphics, images and fonts

The SDK includes static SDL **3.4.20**, SDL_image **3.4.8**, SDL_ttf **3.2.2**,
FreeType **2.15.0** and HarfBuzz **15.0.0**, for all four target architectures.
The standard SDK supports X11 windows and input, offscreen rendering, and
direct Linux framebuffer output. SDL uses software rendering and includes
ALSA for audio, alongside the dummy and disk audio drivers. ALSA playback
uses the host's ALSA configuration and sound devices.

[Dear ImGui 1.93.0](imgui.md) is also available for headless widgets on SDL3's
software renderer. Its built-in font rasterizer is independent of SDL_ttf.

## Capabilities

- SDL core supplies surfaces, software rendering, events, timers and threads.
  Dynamic loading is disabled.
- SDL_image uses the release's built-in codecs, including stb and NanoSVG.
  PNG and JPEG loading/saving work without separate libpng/libjpeg packages.
  BMP, GIF, QOI, PNM, PCX, TGA, simple SVG and other built-in formats are also
  enabled. TIFF and WebP use the SDK's static libtiff and libwebp. The TIFF
  build supports standard TIFF compression and Deflate.
- SDL_ttf uses FreeType for TrueType/OpenType rasterization and HarfBuzz for
  complex-script shaping. Applications supply font files and choose their text
  direction/language and layout. No font collection is bundled. SVG/color emoji
  through PlutoSVG, PNG-compressed font bitmaps, bzip2 fonts and Brotli/WOFF2
  fonts are disabled. FreeType reuses the SDK's zlib for compressed font data.

FreeType's reverse HarfBuzz dependency is disabled, keeping the static build
graph acyclic: zlib → FreeType → HarfBuzz → SDL_ttf. SDL_ttf also links SDL core.

## X11 windows

Download the standard `dyne-gcc-musl-<arch>.tar.xz` asset and `SHA256SUMS.txt`
from the same [GitHub release](https://github.com/dyne/musl/releases), or use
[dyne/musl-action](https://github.com/dyne/musl-action) with its default inputs.
For the historical v2.12.0 release, select `profile: static-x11` to install
that release's separate X11 archive.

The SDK includes static Xlib, XCB, Xau and the X.Org extension libraries
SDL uses, plus the X11 headers, locale and Compose data, and upstream license
notices. CMake and pkg-config supply the link dependencies from the SDK. To open
a window, the application needs access to an X server such as X.Org, XWayland or
Xvfb. Select SDL's `software` renderer and use `SDL_VIDEO_DRIVER=x11` to require
X11. When distributing the application with the bundled locale files, set
`XLOCALEDIR` to the deployed `share/X11/locale` directory.

## Direct framebuffer output

The SDK includes the `fbdev` driver. Select it explicitly on a dedicated
Linux console with write access to `/dev/fb0`.

```sh
SDL_VIDEO_DRIVER=fbdev ./my_app
```

Use `SDL_CreateRenderer(window, "software")` or an SDL window surface. The
driver exposes one fullscreen window in the device's current packed true-color
mode. It supports standard 16-, 24- and 32-bit RGB layouts and uses the Linux
framebuffer API directly. Applications handle console input and terminal
ownership separately.

## CMake consumers

Use the SDK's normal toolchain options:

```sh
cmake -S . -B build -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/opt/dyne/gcc-musl/settings.cmake \
  -DARCH=x86_64-linux-musl -DFORCE_STATIC=ON -DCCACHE=OFF
cmake --build build
```

In the application's `CMakeLists.txt`:

```cmake
find_package(SDL3 3.4 CONFIG REQUIRED COMPONENTS SDL3-static)
find_package(SDL3_image 3.4 CONFIG REQUIRED COMPONENTS SDL3_image-static)
find_package(SDL3_ttf 3.2 CONFIG REQUIRED COMPONENTS SDL3_ttf-static)
target_link_libraries(my_app PRIVATE SDL3_ttf::SDL3_ttf-static
  SDL3_image::SDL3_image-static SDL3::SDL3-static)
```

The exported targets resolve the static font, zlib, and X11 dependencies. Enable
C++ in the consumer project alongside C when using the CMake font target,
because HarfBuzz is implemented in C++. `pkg-config --static` also supplies
the C++ runtime for C callers:

```sh
target=/opt/dyne/x86_64-linux-musl
PKG_CONFIG_LIBDIR="$target/lib/pkgconfig:$target/share/pkgconfig" PKG_CONFIG_PATH= \
  pkg-config --static --cflags --libs sdl3-image sdl3-ttf
```

Use the selected target's pkg-config database, with no host package paths.
Compile/link with that target's compiler and `-static`; use `-fPIE -static-pie`
for static PIE. New libraries are built with PIC and their package metadata
supports SDK relocation. HarfBuzz's CMake export is adjusted to preserve the
FreeType/zlib closure; see [the patch notes](https://github.com/dyne/musl/blob/master/libs/patches/README.md).

For offscreen windows, set `SDL_VIDEO_DRIVER=offscreen`.
Surface processing can also run without creating a window.

## Maintenance and validation

Update the five version variables in `libs/GNUmakefile`, exact URLs in
`sources.urls` and SHA-256 pins in `sources.sha256` together. Recheck upstream
options, codec availability, static dependency metadata and the HarfBuzz export
patch. Builds never fetch optional codecs or vendored font libraries.
The initial SDL/SDL_image/HarfBuzz hashes match GitHub's release-asset digests;
SDL_ttf and FreeType hashes were computed from their exact upstream archives.

`make test` checks build order, source integrity, metadata recovery and package
helper invalidation. `make smoke` builds CMake and pure-C pkg-config consumers
and checks static-PIE ELF files for every target. Native x86_64 runs offscreen
software rendering, PNG/JPEG round trips, font rasterization and Arabic
lam–alef ligature shaping. A tiny original geometric font is generated with
Python's standard library; tests need no host fonts, display server or network.
Foreign runtime validation requires target hardware or emulation. The
`sdl-fbdev` smoke executable checks that SDL exposes the driver. Run
`sdl-fbdev --draw` on a dedicated framebuffer console or VM to verify frame
presentation and clipped updates by reading back the framebuffer.

Set `SDL_PROFILE` when building the SDK from source.

| Setting | SDL3 video drivers |
| --- | --- |
| `make prepare` or `make prepare SDL_PROFILE=static-x11` | X11, Linux framebuffer, offscreen, dummy |
| `make prepare SDL_PROFILE=headless` | Linux framebuffer, offscreen, dummy |

Release builds use `static-x11` and publish one standard archive per
architecture. X.Org versions are pinned in `libs/x11.mk`.
Release CI extracts and moves each SDK archive,
links consumers using both metadata formats, then checks their ELF architecture
and absence of an interpreter and shared-library dependencies. On x86_64 it
also runs both programs under Xvfb, reads back a presented pixel from the X11
window and checks keyboard input. Run the same checks against an extracted SDK
with `bash scripts/smoke-sdl-x11.sh <target-tuple> <path-to-dyne>`.

### XLibre and Wayland

Use SDL's X11 driver on an XLibre display. The SDK supplies the standard
static X11 protocol libraries. XLibre runs on the target machine as the display
server. To test against an isolated, authenticated XLibre display, pass its
display name in `DYNE_TEST_X11_DISPLAY` and provide the matching `XAUTHORITY`
when running `scripts/smoke-sdl-x11.sh`.

The standard archive also includes static Wayland 1.24.0 client, cursor,
EGL window and server libraries, built with the same target compiler and
libffi. It includes Wayland Protocols 1.45 XML and a statically linked
x86-64 build-host scanner. The scanner, static pkg-config metadata and
protocol data relocate with the SDK. Run `scripts/smoke-wayland.sh` with
the target tuple and SDK directory to generate an xdg-shell header, link
a static PIE consumer and test the client on a local socket.

SDL's display drivers remain X11, framebuffer, offscreen and dummy.
Applications can link the Wayland client packages independently. A visible
Wayland application requires a running compositor.

Preserve the installed license notices for SDL, SDL_image's bundled codecs,
SDL_ttf, FreeType and HarfBuzz when packaging. The upstream sources and current
release notes are [SDL](https://github.com/libsdl-org/SDL/releases/tag/release-3.4.20),
[SDL_image](https://github.com/libsdl-org/SDL_image/releases/tag/release-3.4.8),
[SDL_ttf](https://github.com/libsdl-org/SDL_ttf/releases/tag/release-3.2.2),
[FreeType](https://freetype.org/) and
[HarfBuzz](https://github.com/harfbuzz/harfbuzz/releases/tag/15.0.0).
