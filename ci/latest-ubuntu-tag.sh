#!/usr/bin/env bash
# Print the newest Ubuntu kernel tag for the target series, as actually
# published to Ubuntu users. The source of truth is the Ubuntu archive
# (Release/Updates/Security pockets), NOT the kernel team's git tags:
# git tags run ahead of the archive while uploads are prepared and sit in
# -proposed, and we deliberately ship only what Ubuntu itself ships.
# Usage: ci/latest-ubuntu-tag.sh [series-major-minor]   (default 7.0)
# Output: two lines on stdout:
#   tag=Ubuntu-7.0.0-44.44
#   abi=44.44
# The archive publication always corresponds to a git tag of the same
# version, so the tag is not verified against the git repo here; the
# source checkout step fails loudly if that invariant is ever broken.
set -euo pipefail
SERIES="${1:-7.0}"
DISTRO="${UBUNTU_DISTRO_SERIES:-resolute}"

python3 - "$SERIES" "$DISTRO" <<'PYEOF'
import json
import sys
import urllib.request

series, distro = sys.argv[1], sys.argv[2]

url = (
    "https://api.launchpad.net/1.0/ubuntu/+archive/primary"
    "?ws.op=getPublishedSources&exact_match=true&source_name=linux"
    f"&distro_series=https%3A%2F%2Fapi.launchpad.net%2F1.0%2Fubuntu%2F{distro}"
    "&ws.size=300"
)

with urllib.request.urlopen(url, timeout=60) as r:
    data = json.load(r)

prefix = f"{series}.0-"
versions = set()
for e in data.get("entries", []):
    if e.get("status") != "Published":
        continue
    if e.get("pocket") not in ("Release", "Updates", "Security"):
        continue
    v = e.get("source_package_version", "")
    if v.startswith(prefix):
        versions.add(v)

if not versions:
    sys.exit(f"no published {series}.0-* linux versions found in ubuntu/{distro}")


def key(v):
    # "7.0.0-44.44" -> (7, 0, 0, 44, 44) for numeric comparison
    return tuple(int(x) for part in v.split("-") for x in part.split("."))


best = max(versions, key=key)
abi = best[len(prefix):]
print(f"tag=Ubuntu-{best}")
print(f"abi={abi}")
PYEOF
