#!/usr/bin/env python3
"""Print filename, canonical source URL and SHA-256 for the given source keys."""

from pathlib import Path
import sys


def main():
    root = Path(__file__).resolve().parents[1]
    origins = {fields[0]: fields[1] for fields in
               map(str.split, (root / "sources.urls").read_text().splitlines())}
    checksums = {filename: digest for digest, filename in
                 map(str.split, (root / "sources.sha256").read_text().splitlines())}
    for key in sorted(set(sys.stdin.read().split())):
        if key not in origins or key not in checksums:
            sys.exit(f"Missing source provenance: {key}")
        filename = "config.sub" if key.startswith("config.sub.") else key
        print(filename, origins[key], checksums[key], sep="\t")


if __name__ == "__main__":
    main()
