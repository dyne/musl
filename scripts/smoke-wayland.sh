#!/usr/bin/env bash
set -euo pipefail
arch=${1:?Usage: smoke-wayland.sh TARGET SDK_ROOT}
sdk=$(realpath "${2:?Usage: smoke-wayland.sh TARGET SDK_ROOT}")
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
trap 'rm -r -- "$build"' EXIT

cmake -S "$repo/tests/wayland" -B "$build" \
    -DCMAKE_TOOLCHAIN_FILE="$compiler/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build" --parallel 2
"$readelf" -h "$build/wayland-smoke" > "$build/elf-header"
"$readelf" -lWd "$build/wayland-smoke" > "$build/elf-segments"
if ! grep -E "Machine:[[:space:]]+$machine$" "$build/elf-header" ||
   ! grep -E 'Type:[[:space:]]+DYN' "$build/elf-header" ||
   grep -E 'INTERP|\(NEEDED\)' "$build/elf-segments"; then
    echo "Expected a fully static $arch Wayland client PIE" >&2
    exit 1
fi
if [[ $arch == x86_64-linux-musl && $(uname -m) == x86_64 ]]; then
    "$build/wayland-smoke"
fi
