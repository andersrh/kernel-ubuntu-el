#!/usr/bin/env python3
"""List the RPM files in the Forgejo registry for one package version.

Usage: registry-latest.py <server> <owner> [version]

If version is empty, the version of the package named "kernel" with the
newest created_at is used. Prints one line per file, for every package
(regardless of name) whose version matches:

  <name> <version> <arch> <filename>
"""
import json
import sys
import urllib.request


def get(url):
    with urllib.request.urlopen(url) as resp:
        return json.load(resp)


def iter_packages(server, owner):
    page = 1
    while True:
        items = get(f"{server}/api/v1/packages/{owner}?type=rpm&limit=50&page={page}")
        if not items:
            return
        yield from items
        page += 1


def main(argv):
    server, owner = argv[1], argv[2]
    want = argv[3] if len(argv) > 3 and argv[3] else None
    pkgs = list(iter_packages(server, owner))
    if want is None:
        kernels = [p for p in pkgs if p.get("name") == "kernel-ubuntu70"]
        if not kernels:
            sys.exit("no kernel-ubuntu70 package found in registry")
        want = max(kernels, key=lambda p: p.get("created_at") or "")["version"]
        print(f"latest kernel version: {want}", file=sys.stderr)
    matching = sorted(
        (p for p in pkgs if p.get("version") == want),
        key=lambda p: p.get("name", ""),
    )
    if not matching:
        sys.exit(f"no packages with version {want}")
    count = 0
    for p in matching:
        files = get(f"{server}/api/v1/packages/{owner}/rpm/{p['name']}/{p['version']}/files")
        for f in files:
            filename = f["name"]
            prefix = f"{p['name']}-{p['version']}."
            if not (filename.startswith(prefix) and filename.endswith(".rpm")):
                sys.exit(f"unexpected filename {filename!r} for {p['name']} {p['version']}")
            arch = filename[len(prefix):-len(".rpm")]
            print(f"{p['name']} {p['version']} {arch} {filename}")
            count += 1
    if count == 0:
        sys.exit(f"no files found for version {want}")


if __name__ == "__main__":
    main(sys.argv)
