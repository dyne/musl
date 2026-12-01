#!/usr/bin/env python3
"""Fetch, vendor, or list the registry archives pinned by a release's Cargo.lock."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile
import tomllib


def registry_archives(bundle):
    with tarfile.open(bundle) as archive:
        lock_path = bundle.name.removesuffix(".tar.xz") + "/Cargo.lock"
        lock = tomllib.loads(archive.extractfile(lock_path).read().decode())
    for package in lock["package"]:
        origin = package.get("source")
        if origin is None:
            continue
        if origin != "registry+https://github.com/rust-lang/crates.io-index":
            raise ValueError(f"Unsupported Cargo source: {origin}")
        name, version, digest = (package[key] for key in ("name", "version", "checksum"))
        if (not re.fullmatch(r"[A-Za-z0-9_-]+", name)
                or not re.fullmatch(r"[0-9][A-Za-z0-9.+-]*", version)
                or not re.fullmatch(r"[0-9a-f]{64}", digest)):
            raise ValueError(f"Invalid Cargo registry entry: {name} {version}")
        filename = f"{name}-{version}.crate"
        urls = [
            f"https://static.crates.io/crates/{name}/{filename}",
            f"https://crates.io/api/v1/crates/{name}/{version}/download",
            f"https://rsproxy.cn/api/v1/crates/{name}/{version}/download",
            f"https://mirrors.sjtug.sjtu.edu.cn/crates.io/crates/{name}/{filename}",
            f"https://mirrors.ustc.edu.cn/crates.io/crates/{name}/{filename}",
        ]
        yield filename, digest, urls


def fetch(archives, cache):
    download = Path(__file__).with_name("download.sh")
    with tempfile.TemporaryDirectory(prefix="dyne-cargo-manifests-") as directory:
        urls = Path(directory) / "urls"
        hashes = Path(directory) / "sha256"
        urls.write_text("".join(f"{filename} {' '.join(mirrors)}\n" for filename, _, mirrors in archives))
        hashes.write_text("".join(f"{digest}  {filename}\n" for filename, digest, _ in archives))

        def verify_or_download(entry):
            filename, _, _ = entry
            subprocess.run(["sh", download, "", cache / filename, hashes, filename, urls], check=True)

        with ThreadPoolExecutor(max_workers=8) as pool:
            # Collect every result so failed downloads fail the Make target.
            for _ in pool.map(verify_or_download, archives):
                pass


def vendor(archives, cache, cargo_home):
    cargo_home.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="vendor-", dir=cargo_home) as directory:
        staging = Path(directory)
        vendor_root = staging / "crates"
        vendor_root.mkdir()
        for filename, digest, _ in archives:
            with (cache / filename).open("rb") as source:
                if hashlib.file_digest(source, "sha256").hexdigest() != digest:
                    raise ValueError(f"Cached crate failed SHA-256 verification: {filename}")
            crate_dir = filename.removesuffix(".crate")
            with tarfile.open(cache / filename) as archive:
                members = archive.getmembers()
                if any(member.name != crate_dir and not member.name.startswith(crate_dir + "/")
                       for member in members):
                    raise ValueError(f"Unexpected path in {filename}")
                archive.extractall(vendor_root, members=members, filter="data")
            (vendor_root / crate_dir / ".cargo-checksum.json").write_text(
                json.dumps({"package": digest, "files": {}}))
        destination = cargo_home / "vendor"
        # Cargo's config points at this exact directory. Leave the old vendoring
        # in place until the new archives have all been extracted and verified.
        previous = staging / "previous"
        if destination.exists():
            destination.rename(previous)
        try:
            vendor_root.rename(destination)
        except OSError:
            if previous.exists():
                previous.rename(destination)
            raise
        config = staging / "config.toml"
        config.write_text(
            '[net]\noffline = true\n'
            '[source.crates-io]\nreplace-with = "dyne-vendor"\n'
            f'[source.dyne-vendor]\ndirectory = {json.dumps(str(destination.resolve()))}\n')
        config.replace(cargo_home / "config.toml")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("cache_directory", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--vendor", type=Path, metavar="CARGO_HOME")
    mode.add_argument("--list", action="store_true")
    args = parser.parse_args()
    try:
        archives = list(registry_archives(args.bundle))
        if args.list:
            for filename, digest, urls in archives:
                print(filename, urls[0], digest, sep="\t")
        elif args.vendor is not None:
            vendor(archives, args.cache_directory, args.vendor)
        else:
            fetch(archives, args.cache_directory)
    except (KeyError, OSError, ValueError, tarfile.TarError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
