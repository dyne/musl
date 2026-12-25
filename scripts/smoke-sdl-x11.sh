#!/usr/bin/env bash
set -euo pipefail
arch=${1:?Usage: smoke-sdl-x11.sh TARGET SDK_ROOT}
sdk=$(realpath "${2:?Usage: smoke-sdl-x11.sh TARGET SDK_ROOT}")
case "$arch" in
    x86_64-linux-musl) machine='Advanced Micro Devices X86-64' ;;
    aarch64-linux-musl) machine=AArch64 ;;
    arm-linux-musleabihf) machine=ARM ;;
    riscv64-linux-musl) machine=RISC-V ;;
    *) echo "Unsupported target: $arch" >&2; exit 2 ;;
esac
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
compiler=$sdk/gcc-musl
target=$sdk/$arch
readelf=$compiler/bin/$arch-readelf
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT

locale_dir=$target/share/X11/locale
for entry in locale.alias locale.dir compose.dir en_US.UTF-8/Compose en_US.UTF-8/XLC_LOCALE; do
    test -s "$locale_dir/$entry" || { echo "Missing X11 locale data: $entry" >&2; exit 1; }
done
cmake -S "$repo/tests/sdl-x11" -B "$build" \
    -DCMAKE_TOOLCHAIN_FILE="$compiler/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build" --parallel 2

for consumer in sdl-x11 sdl-x11-pkgconfig; do
    binary=$build/$consumer
    "$readelf" -h "$binary" > "$build/elf-header"
    "$readelf" -lWd "$binary" > "$build/elf-segments"
    if ! grep -E "Machine:[[:space:]]+$machine$" "$build/elf-header" ||
       ! grep -E 'Type:[[:space:]]+DYN' "$build/elf-header" ||
       grep -E 'INTERP|\(NEEDED\)' "$build/elf-segments"; then
        echo "Expected a fully static $arch PIE: $binary" >&2
        exit 1
    fi
    echo "$arch $consumer has no ELF interpreter or shared-library dependency"
done

if [[ $arch == x86_64-linux-musl && $(uname -m) == x86_64 ]]; then
    export SDL_VIDEO_DRIVER=x11 LC_ALL=C.UTF-8 XLOCALEDIR="$locale_dir"
    if [[ -n ${DYNE_TEST_X11_DISPLAY:-} ]]; then
        # The caller supplies an isolated server and authenticates via XAUTHORITY.
        DISPLAY="$DYNE_TEST_X11_DISPLAY" ctest --test-dir "$build" --output-on-failure
    else
        xvfb-run -a -s '-screen 0 640x480x24 -nolisten tcp' \
            ctest --test-dir "$build" --output-on-failure
    fi
fi
