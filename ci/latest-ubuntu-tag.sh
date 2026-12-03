#!/usr/bin/env bash
# Print the newest Ubuntu kernel tag for the target series.
# Usage: ci/latest-ubuntu-tag.sh [series-major-minor]   (default 7.0)
# Output: two lines on stdout:
#   tag=Ubuntu-7.0.0-44.44
#   abi=44.44
set -euo pipefail
SERIES="${1:-7.0}"
REPO="${UBUNTU_KERNEL_GIT:-https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/resolute}"

git ls-remote --tags "$REPO" "Ubuntu-${SERIES}.0-*" 2>/dev/null |
    grep -oE "Ubuntu-${SERIES}\.0-[0-9]+\.[0-9]+$" |
    sort -t- -k2 -V | tail -1 | {
        read -r tag
        [ -n "$tag" ] || { echo "no Ubuntu-${SERIES}.0-* tags found" >&2; exit 1; }
        abi="${tag##*-}"
        echo "tag=$tag"
        echo "abi=$abi"
    }
