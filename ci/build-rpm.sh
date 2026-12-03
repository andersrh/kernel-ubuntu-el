#!/usr/bin/env bash
# Build the proof-of-concept kernel RPMs. Assumes prepare-rpm-sources.sh has run.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=versions.env
. "$ROOT/ci/versions.env"

SPECDIR="$ROOT/build/specs"
SOURCEDIR="$ROOT/build/sources"
TOPDIR="$ROOT/build/rpmbuild"
RESULT="$ROOT/build/results"
SPEC="$SPECDIR/kernel-ubuntu70.spec"

[ -f "$SPEC" ] || { echo "missing $SPEC; run ci/prepare-rpm-sources.sh first" >&2; exit 1; }
mkdir -p "$TOPDIR" "$RESULT"

rpmbuild -ba "$SPEC" \
    --define "_topdir $TOPDIR" \
    --define "_sourcedir $SOURCEDIR" \
    --define "_specdir $SPECDIR" \
    --define "dist .el${EL_VERSION}" \
    --with vanilla \
    --without debug --without debuginfo --without realtime \
    --without x86_64_minimal --without efiuki \
    --without perf --without libperf --without tools --without selftests \
    --without doc --without headers --without cross_headers \
    --without configchecks

mkdir -p "$RESULT"
cp -a "$TOPDIR"/RPMS/x86_64/*.rpm "$RESULT/" 2>/dev/null || true
cp -a "$TOPDIR"/SRPMS/*.src.rpm "$RESULT/" 2>/dev/null || true
echo "build results copied to $RESULT"
ls -lh "$RESULT"
