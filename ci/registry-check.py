#!/usr/bin/env python3
"""Decide whether the Ubuntu kernel ABI needs a (re)build.

Queries the Forgejo RPM package registry for already-published
"kernel-ubuntu70" packages whose version-release contains the Ubuntu ABI
string (ubuntu<major>.<minor>). Prints key=value lines for $GITHUB_OUTPUT:

  build=true|false
  buildid=   e.g. ".ubuntu44.44.1" or ".ubuntu44.44.2" for rebuilds

Usage: registry-check.py <abi-major.minor> <force> <base-url> <owner>
"""
import re
import sys
import json
import urllib.request


def iter_registry_entries(base_url, owner):
    page = 1
    while True:
        url = (f"{base_url}/api/v1/packages/{owner}"
               f"?type=rpm&q=kernel-ubuntu70&limit=50&page={page}")
        try:
            with urllib.request.urlopen(url) as resp:
                items = json.load(resp)
        except Exception:
            return
        if not items:
            return
        yield from items
        page += 1


def decide(abi, force, entries):
    tag = f"ubuntu{abi}"
    pat = re.compile(re.escape(tag) + r"\.(\d+)\.el10")
    counters = [
        int(m.group(1))
        for e in entries
        if e.get("name") == "kernel-ubuntu70"
        for m in [pat.search(e.get("version", ""))]
        if m
    ]
    if not counters:
        return True, f".{tag}.1"
    if force != "true":
        return False, ""
    return True, f".{tag}.{max(counters) + 1}"


def main(argv):
    abi, force, base_url, owner = argv[1:5]
    entries = list(iter_registry_entries(base_url, owner))
    build, buildid = decide(abi, force, entries)
    print(f"build={'true' if build else 'false'}")
    print(f"buildid={buildid}")


if __name__ == "__main__":
    main(sys.argv)
