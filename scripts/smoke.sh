#!/usr/bin/env bash
set -euo pipefail
arch=${1:?Usage: smoke.sh TARGET}
case "$arch" in
    x86_64-linux-musl) machine='Advanced Micro Devices X86-64' ;;
    arm-linux-musleabihf) machine=ARM ;;
    aarch64-linux-musl) machine=AArch64 ;;
    riscv64-linux-musl) machine=RISC-V ;;
    *) echo "Unsupported smoke-test target: $arch" >&2; exit 2 ;;
esac
compiler=${TOOLCHAIN:-$PWD/dyne/gcc-musl}
target=${TARGET_PREFIX:-$PWD/dyne/$arch}
build=${SMOKE_BUILD_DIR:-$PWD/build/smoke/$arch}
readelf=$compiler/bin/$arch-readelf
mkdir -p "$build"
for library in ssl crypto z curl ssh2 ncursesw readline history kyotocabinet sqlite3 gmp nettle hogweed gnutls sodium zmq SDL3 SDL3_image SDL3_ttf freetype harfbuzz imgui ffi pcre2-8 glib-2.0 gobject-2.0 gmodule-2.0 gthread-2.0 gio-2.0 uuid; do
    test -s "$target/lib/lib$library.a"
done
test -x "$target/bin/ccache"
"$compiler/bin/$arch-gcc" -static -Os tests/toolchain.c -o "$build/toolchain"
"$compiler/bin/$arch-gcc" -static-pie -fPIE -Os tests/toolchain.c -o "$build/static-pie"
"$compiler/bin/$arch-gcc" -static -pie -fPIE -Os tests/toolchain.c -o "$build/static-and-pie"
"$compiler/bin/$arch-gcc" -static -Os -I"$target/include" tests/smoke.c \
    -L"$target/lib" -lcurl -lssh2 -lssl -lcrypto -lz -lncursesw -lpthread -o "$build/c"
"$compiler/bin/$arch-g++" -static -Os -std=c++20 -I"$target/include" tests/smoke.cpp \
    -L"$target/lib" -lkyotocabinet -latomic -lpthread -o "$build/cpp"
cmake -S tests/dependencies -B "$build/dependencies" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/dependencies" --parallel 2
cmake -S tests/curl -B "$build/curl" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/curl" --parallel 2
cmake -S tests/sdl -B "$build/sdl" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/sdl" --parallel 2
cmake -S tests/imgui -B "$build/imgui" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/imgui" --parallel 2
cmake -S tests/readline -B "$build/readline" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/readline" --parallel 2
cmake -S tests/glib -B "$build/glib" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/glib" --parallel 2
cmake -S tests/uuid -B "$build/uuid" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/uuid" --parallel 2
cmake -S tests/magic -B "$build/magic" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/magic" --parallel 2
cmake -S tests/media -B "$build/media" \
    -DCMAKE_TOOLCHAIN_FILE="$PWD/settings.cmake" -DARCH="$arch" \
    -DTOOLCHAIN_PREFIX="$compiler" -DTARGET_PREFIX="$target" -DCCACHE=OFF -DFORCE_STATIC=ON
cmake --build "$build/media" --parallel 2
mozjs_binaries=()
if [[ $arch == x86_64-linux-musl ]]; then
    mozjs_binaries=("$build/media/mozjs")
fi
for binary in "$build/toolchain" "$build/static-pie" "$build/static-and-pie" \
    "$build/c" "$build/cpp" "$build/uuid/uuid-smoke" "$build/magic/magic-smoke" \
    "$build/dependencies/dependencies" "$build/dependencies/pkgconfig" \
    "$build/dependencies/avena-dependencies" "$build/sdl/sdl" "$build/sdl/sdl-pkgconfig" "$build/sdl/sdl-fbdev" \
    "$build/curl/curl-pkgconfig" "$build/curl/curl-config" \
    "$build/imgui/imgui" "$build/imgui/imgui-pkgconfig" \
    "$build/readline/readline" "$build/readline/history" "$build/glib/glib-smoke" \
    "$build/media/svg" "$build/media/svg-pkgconfig" "$build/media/execinfo" "$build/media/alsa" "$build/media/ffmpeg-api" "$build/media/freej-sdk" \
    "$target/bin/ffmpeg" "$target/bin/ffprobe" "$target/bin/ccache" "${mozjs_binaries[@]}"; do
    headers=$("$readelf" -h -l -d "$binary")
    if ! grep -q "$machine" <<< "$headers"; then
        echo "Unexpected ELF machine for $arch: $binary" >&2
        exit 1
    fi
    if grep -Eq 'INTERP|NEEDED' <<< "$headers"; then
        echo "Unexpected dynamic dependency: $binary" >&2
        exit 1
    fi
done
for binary in "$build/static-pie" "$build/static-and-pie" "$build/uuid/uuid-smoke" "$build/magic/magic-smoke" \
    "$build/dependencies/dependencies" "$build/dependencies/pkgconfig" "$build/sdl/sdl" "$build/sdl/sdl-pkgconfig" "$build/sdl/sdl-fbdev" \
    "$build/imgui/imgui" "$build/imgui/imgui-pkgconfig" \
    "$build/readline/readline" "$build/readline/history" "$build/glib/glib-smoke" \
    "$build/media/svg" "$build/media/svg-pkgconfig" "$build/media/execinfo" "$build/media/alsa"; do
    headers=$("$readelf" -h "$binary")
    if ! grep -Eq 'Type:[[:space:]]+DYN' <<< "$headers"; then
        echo "Expected static PIE (ELF DYN): $binary" >&2
        exit 1
    fi
done
if [[ $arch == x86_64-linux-musl && $(uname -m) == x86_64 ]]; then
    "$build/toolchain"
    "$build/static-pie"
    "$build/static-and-pie"
    "$build/c"
    "$build/cpp"
    "$build/uuid/uuid-smoke"
    ctest --test-dir "$build/magic" --output-on-failure
    "$build/dependencies/dependencies"
    "$build/dependencies/pkgconfig"
    "$build/dependencies/avena-dependencies"
    "$build/curl/curl-pkgconfig"
    "$build/curl/curl-config"
    ctest --test-dir "$build/sdl" --output-on-failure --parallel 1
    ctest --test-dir "$build/imgui" --output-on-failure --parallel 1
    INPUTRC=/dev/null TERM=dumb ctest --test-dir "$build/readline" --output-on-failure
    "$build/glib/glib-smoke"
    ctest --test-dir "$build/media" --output-on-failure
    "$target/bin/ccache" --version
    echo "Native libc/static-PIE, C, C++20/thread/database and ccache smoke tests passed"
else
    echo "Cross-target link/ELF checks passed for $arch; execution requires a target runner"
fi
