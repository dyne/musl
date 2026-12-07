#!/usr/bin/env bash
set -euo pipefail

arch=${1:?Usage: build-firefox.sh ARCH TARGET_PREFIX CACHE}
target=${2:?Missing target prefix}
cache=${3:?Missing package cache}
case "$arch" in
    x86_64-linux-musl) apk_arch=x86_64 ;;
    aarch64-linux-musl) apk_arch=aarch64 ;;
    *) printf 'Firefox packages are unavailable for %s\n' "$arch" >&2; exit 2 ;;
esac
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
input=$repo/libs/firefox
browser=$target/share/firefox
cache=$cache/$apk_arch
apk=${APK:-apk}
lock=$input/$apk_arch.lock
mkdir -p "$target/share" "$target/bin" "$cache"

if [[ -f $browser/root/usr/lib/firefox/firefox && -f $browser/packages.lock ]] &&
    cmp -s "$lock" "$browser/packages.lock"; then
    chmod -R a+rX -- "$browser"
    install -m755 "$input/firefox" "$target/bin/firefox"
    exit 0
fi

stage=$(mktemp -d "$target/share/.firefox.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
packages=()
while read -r sha url; do
    name=${url##*/}
    packages+=("$cache/$name")
    printf '%s  %s\n' "$sha" "$name" >> "$stage/SHA256SUMS"
    if [[ ! -e $cache/$name ]]; then
        printf '%s\n  out=%s\n  checksum=sha-256=%s\n' "$url" "$name" "$sha" >> "$stage/downloads"
    fi
done < "$lock"
if [[ -s $stage/downloads ]]; then
    aria2c --no-conf --dir="$cache" --input-file="$stage/downloads" --max-concurrent-downloads=8 \
        --auto-file-renaming=false --max-tries=4 --retry-wait=2 --summary-interval=0
fi
(cd "$cache" && sha256sum -c "$stage/SHA256SUMS")

root=$stage/root
mkdir -p "$root/etc/apk/keys" "$root"/{dev,proc,run,tmp,home/browser}
cp "$input"/keys/*.rsa.pub "$root/etc/apk/keys/"
touch "$root/etc/resolv.conf" "$root/etc/hosts"
apk_command=("$apk")
if ((EUID != 0)); then
    apk_command=(unshare -Ur "${apk_command[@]}")
fi
"${apk_command[@]}" --root "$root" --arch "$apk_arch" --initdb --no-network --no-scripts \
    --no-cache add "${packages[@]}"
test -x "$root/usr/lib/firefox/firefox"

# Keep links within the private runtime when the SDK archive is relocated.
python3 - "$root" <<'PY'
import os
from pathlib import Path
import sys

root = Path(sys.argv[1]).resolve()
for path in root.rglob("*"):
    if path.is_symlink():
        target = os.readlink(path)
        if target.startswith("/"):
            path.unlink()
            path.symlink_to(os.path.relpath(root / target.lstrip("/"), path.parent))
        if not path.resolve().is_relative_to(root):
            raise SystemExit(f"Symlink escapes the Firefox root: {path}")
PY
install -m644 "$lock" "$stage/packages.lock"
rm -f -- "$stage/SHA256SUMS" "$stage/downloads"
# The host runner archives files created by root inside the build chroot.
chmod -R a+rX -- "$stage"
rm -rf -- "$browser"
mv -- "$stage" "$browser"
install -m755 "$input/firefox" "$target/bin/firefox"
