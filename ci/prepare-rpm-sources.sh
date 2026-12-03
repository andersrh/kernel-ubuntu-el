#!/usr/bin/env bash
# Prepare a self-contained rpmbuild source tree for the Ubuntu/EL kernel.
#
# Inputs (all committed in this repo):
#   packaging/SOURCES+SPECS   CIQ-derived EL-native packaging files
#   patches/                  downstream fixes applied in the spec's %prep
#   config/kernel-x86_64.config
#
# The kernel tarball is created with git archive from the PRISTINE Ubuntu tag
# (no downstream commits baked in) - all deviations are applied as patches at
# rpmbuild time, so the pipeline works identically from a fresh shallow clone.
#
# Env overrides:
#   UBUNTU_SRC   path to the ubuntu kernel git clone (default: linux-ubuntu-7.0)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=versions.env
. "$ROOT/ci/versions.env"

SRC="${UBUNTU_SRC:-$ROOT/linux-ubuntu-7.0}"
PACKAGING="$ROOT/packaging"
SPECDIR="$ROOT/build/specs"
SOURCEDIR="$ROOT/build/sources"
CONFIG="$ROOT/config/kernel-x86_64.config"

SPECVERSION="${KERNEL_MAJOR_MINOR}.${KERNEL_PATCH}"
PKGRELEASE="1${BUILDID}"
TARFILE_RELEASE="${SPECVERSION}-${PKGRELEASE}.el${EL_VERSION}"
TARBALL="$SOURCEDIR/linux-${TARFILE_RELEASE}.tar.zst"

[ -d "$SRC/.git" ] || { echo "missing Ubuntu kernel git tree: $SRC (set UBUNTU_SRC)" >&2; exit 1; }
[ -d "$PACKAGING/SOURCES" ] || { echo "missing packaging dir: $PACKAGING" >&2; exit 1; }
[ -f "$CONFIG" ] || { echo "missing $CONFIG; run ci/generate-config.sh first" >&2; exit 1; }

git -C "$SRC" rev-parse --verify "$UBUNTU_TAG^{commit}" >/dev/null 2>&1 || {
    echo "Ubuntu tag '$UBUNTU_TAG' not found in $SRC" >&2; exit 1; }

if [ ! -f "$SRC/.git/shallow" ]; then
    if ! git -C "$SRC" merge-base --is-ancestor "$UBUNTU_TAG" HEAD 2>/dev/null; then
        echo "warning: HEAD is not a descendant of '$UBUNTU_TAG' - using the pristine tag anyway" >&2
    fi
fi
echo "Ubuntu source: pristine $UBUNTU_TAG (downstream changes applied as spec patches)"

mkdir -p "$SPECDIR" "$SOURCEDIR"
cp -a "$PACKAGING/SOURCES/." "$SOURCEDIR/"
cp "$CONFIG" "$SOURCEDIR/kernel-x86_64.config"
cp "$ROOT"/patches/*.patch "$SOURCEDIR/"
# The redhat patch is not used (--with vanilla); keep a correctly named empty
# file as a convenience for non-vanilla manual experiments.
: > "$SOURCEDIR/patch-${KERNEL_MAJOR_MINOR}-redhat.patch"

BUILDID="$BUILDID" python3 "$ROOT/ci/patch-ciq-spec.py" \
    "$PACKAGING/SPECS/kernel-clk6.18.spec" \
    "$SPECDIR/kernel-ubuntu70.spec"

if [ ! -s "$TARBALL" ]; then
    echo "creating $(basename "$TARBALL") from pristine tag"
    tmp="$TARBALL.tmp"
    rm -f "$tmp"
    git -C "$SRC" archive --format=tar --prefix="linux-${TARFILE_RELEASE}/" "$UBUNTU_TAG" \
        | zstd -19 -T0 > "$tmp"
    mv "$tmp" "$TARBALL"
else
    echo "reusing $(basename "$TARBALL")"
fi

# Parse check. This catches malformed spec syntax before the expensive build.
rpmspec -q --qf '%{name}-%{version}-%{release}.%{arch}\n' \
    --define "_sourcedir $SOURCEDIR" \
    --define "dist .el${EL_VERSION}" \
    --with vanilla \
    --without debug --without debuginfo --without realtime \
    --without x86_64_minimal --without efiuki \
    --without perf --without libperf --without tools --without selftests \
    --without doc --without headers --without cross_headers \
    --without configchecks \
    "$SPECDIR/kernel-ubuntu70.spec" | tee "$ROOT/build/package-nvr.txt"

echo "prepared spec:     $SPECDIR/kernel-ubuntu70.spec"
echo "prepared sources:  $SOURCEDIR"
echo "tarball:           $TARBALL"
