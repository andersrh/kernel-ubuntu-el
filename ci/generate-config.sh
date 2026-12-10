#!/usr/bin/env bash
# Generate the x86_64 kernel config for the Ubuntu/EL proof of concept.
# Two base modes, selected with CONFIG_BASE_MODE (default: ubuntu):
#   ubuntu: Ubuntu's own flattened amd64 config as base, with a minimal
#           deliberate EL delta applied on top (SELinux as the active major
#           LSM, Canonical cert placeholders cleared). Binder, hardening,
#           IMA/EVM, audit, module signing and BTF are inherited from
#           Ubuntu's config untouched - it is version-matched to the tree.
#   el:     the running EL10 kernel's 6.12 config forwarded through
#           olddefconfig, with Android binder deliberately enabled
#           (original proof-of-concept mode, kept for comparison).
set -euo pipefail

MODE="${CONFIG_BASE_MODE:-ubuntu}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/linux-ubuntu-7.0"
OUT="$ROOT/build/config-work"
FINAL="$ROOT/config/kernel-x86_64.config"
REPORT="$ROOT/config/config-report.txt"
NEW_ACTIVE="$ROOT/config/new-active-since-el-config.txt"
UBUNTU_DELTA="$ROOT/config/ubuntu-annotations-not-in-final.txt"

case "$MODE" in
    ubuntu) BASE="$ROOT/config/ubuntu-amd64-annotations.config" ;;
    el)     BASE="$ROOT/config/el10-6.12.0-211.74.2.config" ;;
    *)      echo "unknown CONFIG_BASE_MODE: $MODE" >&2; exit 1 ;;
esac

[ -d "$SRC" ] || { echo "missing kernel source: $SRC" >&2; exit 1; }
[ -f "$BASE" ] || { echo "missing base config: $BASE" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
cp "$BASE" "$OUT/.config"

if [ "$MODE" = ubuntu ]; then
    # Minimal deliberate EL delta on top of Ubuntu's tested config:
    # - SELinux becomes the active major LSM (EL ordering). AppArmor stays
    #   compiled in but dormant, matching how it can be re-enabled at boot.
    # - Canonical's signing cert placeholders reference files injected only
    #   in Ubuntu's own build environment; they do not exist in the public
    #   tree and would fail the build. Empty matches EL10's stock setting.
    # - IKCONFIG + IKCONFIG_PROC expose the running kernel's config at
    #   /proc/config.gz. libbpf needs it to resolve kconfig externs when
    #   loading BPF objects; without it every scx scheduler fails with
    #   EINVAL on this kernel (Ubuntu disables IKCONFIG entirely, and the
    #   EL packaging does not ship /boot/config-* either). RHEL/Fedora
    #   ship both, so this aligns with the EL target.
    # - Binder is built into the kernel (=y) rather than shipped as Ubuntu's
    #   modules, and ANDROID_BINDER_DEVICES is reset to the kernel upstream
    #   default. Ubuntu empties it, but the upstream waydroid integration
    #   (dev-binderfs.mount plus its /dev symlink setup) is designed around
    #   the pre-created binder/hwbinder/vndbinder nodes, and this project's
    #   original el mode both set the same string and enabled the driver
    #   built-in. Modular binder cannot autoload (the module carries no
    #   fs-binder alias, so dev-binderfs.mount fails at boot), and waydroid's
    #   own fallback modprobe forces anbox-* node names that mismatch the
    #   waydroid config - built-in removes that whole failure class with no
    #   userspace configuration needed.
    # CONFIG_CRYPTO_FIPS is deliberately not enabled: the kernel symbol
    # alone does not provide FIPS compliance without the certified RHEL
    # userspace crypto stack.
    "$SRC/scripts/config" --file "$OUT/.config" \
        --set-str LSM 'lockdown,yama,integrity,selinux,bpf,landlock' \
        --set-str SYSTEM_TRUSTED_KEYS '' \
        --set-str SYSTEM_REVOCATION_KEYS '' \
        --enable IKCONFIG \
        --enable IKCONFIG_PROC \
        --enable ANDROID_BINDER_IPC \
        --enable ANDROID_BINDERFS \
        --set-str ANDROID_BINDER_DEVICES 'binder,hwbinder,vndbinder'
else
    # Deliberate project addition: Android binder, C implementation, with binderfs.
    "$SRC/scripts/config" --file "$OUT/.config" \
        --enable ANDROID_BINDER_IPC \
        --enable ANDROID_BINDERFS \
        --set-str ANDROID_BINDER_DEVICES 'binder,hwbinder,vndbinder' \
        --disable ANDROID_BINDER_IPC_RUST
fi

make -C "$SRC" O="$OUT" olddefconfig
cp "$OUT/.config" "$FINAL"

python3 - "$BASE" "$FINAL" "$ROOT/config/ubuntu-amd64-annotations.config" "$REPORT" "$NEW_ACTIVE" "$UBUNTU_DELTA" <<'PY'
import sys
from pathlib import Path

base_path, final_path, ubuntu_path, report_path, new_path, delta_path = map(Path, sys.argv[1:])

def parse(path):
    values = {}
    for line in path.read_text(errors='replace').splitlines():
        line = line.strip()
        if line.startswith('CONFIG_') and '=' in line:
            k, v = line.split('=', 1)
            values[k] = v
        elif line.startswith('# CONFIG_') and line.endswith(' is not set'):
            values[line[len('# '):-len(' is not set')]] = 'n'
    return values

def active(v):
    return v not in (None, 'n')

base = parse(base_path)
final = parse(final_path)
ubuntu = parse(ubuntu_path)

new_active = sorted(k for k, v in final.items() if active(v) and not active(base.get(k)))
new_path.write_text('\n'.join(new_active) + ('\n' if new_active else ''))

delta = []
for k in sorted(ubuntu):
    uv = ubuntu[k]
    fv = final.get(k)
    if active(uv) and fv != uv:
        delta.append(f'{k}: ubuntu={uv} final={fv if fv is not None else "<absent>"}')
delta_path.write_text('\n'.join(delta) + ('\n' if delta else ''))

keys = [
    'CONFIG_SECURITY_SELINUX', 'CONFIG_SECURITY_APPARMOR', 'CONFIG_LSM',
    'CONFIG_ANDROID_BINDER_IPC', 'CONFIG_ANDROID_BINDERFS', 'CONFIG_ANDROID_BINDER_DEVICES',
    'CONFIG_ANDROID_BINDER_IPC_RUST', 'CONFIG_DEBUG_INFO_BTF', 'CONFIG_MODULE_SIG',
    'CONFIG_MODULE_SIG_ALL', 'CONFIG_MODULE_SIG_FORCE', 'CONFIG_SYSTEM_TRUSTED_KEYS',
    'CONFIG_PREEMPT_DYNAMIC', 'CONFIG_PREEMPT', 'CONFIG_HZ', 'CONFIG_NR_CPUS',
    'CONFIG_DRM_AMDGPU', 'CONFIG_DRM_NOUVEAU', 'CONFIG_DRM_XE', 'CONFIG_SND_HDA_INTEL',
    'CONFIG_VIRTIO_PCI', 'CONFIG_VIRTIO_BLK', 'CONFIG_VIRTIO_NET', 'CONFIG_RUST',
]

def fmt(cfg, key):
    v = cfg.get(key)
    if v is None:
        return f'{key}: <absent>'
    if v == 'n':
        return f'# {key} is not set'
    return f'{key}={v}'

lines = []
lines.append('kernel-ubuntu-el config report')
lines.append(f'base:   {base_path}')
lines.append(f'final:  {final_path}')
lines.append('')
lines.append('key final values:')
for key in keys:
    lines.append('  ' + fmt(final, key))
lines.append('')
lines.append(f'active symbols in final absent/inactive in EL base: {len(new_active)} (see {new_path})')
lines.append(f'active Ubuntu annotation entries differing from final: {len(delta)} (see {delta_path})')
lines.append('')
lines.append('first 80 new active symbols (informational, not automatic additions):')
lines.extend('  ' + x for x in new_active[:80])
report_path.write_text('\n'.join(lines) + '\n')
PY

echo "generated $FINAL"
echo "report:   $REPORT"
