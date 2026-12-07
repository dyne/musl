#!/usr/bin/env bash
set -euo pipefail

source_dir=${1:?Usage: build-mozjs.sh SOURCE PREFIX TOOLCHAIN JOBS}
prefix=${2:?Missing target prefix}
toolchain=${3:?Missing toolchain}
jobs=${4:?Missing job count}
target=x86_64-linux-musl
compiler=$toolchain/bin/$target-
host=$(cc -dumpmachine)
moz_target=$target
if [[ $host == x86_64-alpine-linux-musl ]]; then
    # Alpine ships LLVM tools off PATH and Rust's standard library under its own vendor tuple.
    export PATH="/usr/lib/llvm22/bin:$PATH"
    moz_target=$host
fi
obj=$source_dir/obj
major=161

mkdir -p "$obj/tool-wrappers"
cd "$obj"
for tool in gcc g++; do
    printf '#!/bin/sh\nexec "%s" -static "$@"\n' "$compiler$tool" > "tool-wrappers/$tool"
    chmod +x "tool-wrappers/$tool"
done
unset CFLAGS CXXFLAGS CPPFLAGS MOZCONFIG MACH_USE_SYSTEM_PYTHON
export CC="$obj/tool-wrappers/gcc" CXX="$obj/tool-wrappers/g++"
export HOST_CC=cc HOST_CXX=c++
export AR=${compiler}ar RANLIB=${compiler}ranlib LDFLAGS=-static LC_ALL=C
export MOZBUILD_STATE_PATH="$obj/mozbuild" CARGO_HOME="$obj/cargo-home"
export CARGO_NET_OFFLINE=true MACH_BUILD_PYTHON_NATIVE_PACKAGE_SOURCE=none
configure=(--host="$host" --target="$moz_target" --disable-bootstrap --disable-tests
           --disable-jemalloc --disable-debug-symbols --disable-shared-js)
if cache=$(command -v ccache); then
    configure+=("--with-ccache=$cache")
fi
"$source_dir/js/src/configure" "${configure[@]}"
make -j"$jobs"

rust_target=$(python3 -c 'import json; print(json.load(open("config.status.json"))["substs"]["RUST_TARGET"])')
engine=mozjs-engine.a
archive=libmozjs-$major.a
rm -f -- "$engine"
{
    printf 'create %s\naddlib js/src/build/libjs_static.a\n' "$engine"
    # The standalone link list identifies support objects outside libjs_static.
    # Omit the shell and mozglue's dynamic environment interposers.
    while IFS= read -r path || [[ -n $path ]]; do
        case "$path" in
            ../../../mozglue/interposers/*) ;;
            ../../../*.o) printf 'addmod %s\n' "${path#../../../}" ;;
        esac
    done < js/src/shell/js.list
    printf 'addlib %s/release/libjsrust.a\naddlib build/pure_virtual/libpure_virtual.a\nsave\nend\n' "$rust_target"
} | "${compiler}ar" -M
"${compiler}objcopy" --weaken-symbol=abort \
    --localize-symbol=getenv --localize-symbol=secure_getenv --localize-symbol=__secure_getenv \
    --localize-symbol=putenv --localize-symbol=setenv --localize-symbol=unsetenv --localize-symbol=clearenv \
    "$engine" "$archive"
install -Dm644 "$archive" "$prefix/lib/$archive"
install -d "$prefix/include/mozjs-$major" "$prefix/lib/pkgconfig"
cp -aL dist/include/. "$prefix/include/mozjs-$major/"
cat > "$prefix/lib/pkgconfig/mozjs-$major.pc" <<EOF
prefix=\${pcfiledir}/../..
libdir=\${prefix}/lib
includedir=\${prefix}/include/mozjs-$major

Name: SpiderMonkey
Description: Standalone Mozilla JavaScript engine
Version: $(tail -n 1 "$source_dir/config/milestone.txt")
Libs: -L\${libdir} -lmozjs-$major
Requires.private: zlib
Libs.private: -pthread -lm -ldl
Cflags: -I\${includedir} -DXP_UNIX
EOF
install -Dm644 "$source_dir/LICENSE" "$prefix/share/licenses/mozjs/LICENSE"
install -Dm644 "$source_dir/sourcestamp.txt" "$prefix/share/mozjs-$major/sourcestamp.txt"
