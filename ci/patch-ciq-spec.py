#!/usr/bin/env python3
"""Adapt CIQ's EL-native kernel spec to the Ubuntu 7.0 proof-of-concept.

The transformations are deliberately anchor-checked. If CIQ changes the spec,
this fails loudly rather than silently producing a package with the wrong
source, version, config, or signing behavior.
"""
import sys
from pathlib import Path

if len(sys.argv) != 3:
    sys.exit(f"usage: {sys.argv[0]} <input.spec> <output.spec>")

src = Path(sys.argv[1])
out = Path(sys.argv[2])
text = src.read_text()


def replace_once(s, old, new, name):
    count = s.count(old)
    if count != 1:
        raise SystemExit(f"anchor {name!r} occurs {count} times, expected 1")
    return s.replace(old, new, 1)

# Package identity and versioning. RPM Version is the actual upstream-stable
# base in the Ubuntu tree (7.0.14); Ubuntu's ABI/upload identity is carried in
# Release/buildid because '-' is not valid in an RPM Version field.
text = replace_once(text, "%global pkg_suffix clk%{kernel_major_minor}", "%global pkg_suffix ubuntu70", "pkg suffix")
text = replace_once(text, "%define kernel_major_minor 6.18", "%define kernel_major_minor 7.0", "kernel major/minor")
text = replace_once(text, "%define kernel_patch 64", "%define kernel_patch 14", "kernel patchlevel")
import os
buildid = os.environ.get("BUILDID", ".ubuntu44.44.1")
text = replace_once(text, "%define buildid .1", f"%define buildid {buildid}", "buildid")
text = replace_once(text, "%global sbat_suffix rocky", "%global sbat_suffix ubuntu-el", "sbat suffix")

# Secure Boot signing with CIQ's private key infrastructure is not available in
# this downstream proof-of-concept. Keep module signing enabled (it uses a
# build-time generated key), but do not pesign the boot image.
sign_block = "%ifarch %{secure_boot_arch}\n%global signkernel 1\n%else\n%global signkernel 0\n%endif"
text = replace_once(text, sign_block, "%global signkernel 0", "secure boot signing block")

# EL10 provides sha512hmac in libkcapi-hmaccalc, not in the old hmaccalc package.
text = replace_once(
    text,
    "BuildRequires: gcc, binutils, redhat-rpm-config, hmaccalc, bison, flex, gcc-c++",
    "BuildRequires: gcc, binutils, redhat-rpm-config, libkcapi-hmaccalc, bison, flex, gcc-c++",
    "hmaccalc BuildRequires",
)

# The upstream CIQ spec expects configs inside the kernel tarball at
# ciq/configs. For this project the config is a first-class RPM source generated
# from AlmaLinux EL10's running config plus olddefconfig and binder.
old_copy = "# Copy kernel config files from ciq/configs in the source tarball\ncp ../ciq/configs/kernel-*.config ."
new_copy = "# Use the EL10-derived x86_64 config shipped as an RPM source\ncp %{SOURCE1100} kernel-x86_64.config"
text = replace_once(text, old_copy, new_copy, "config source copy")

old_loop = "for config in ../ciq/configs/kernel-*.config; do\n    arch=$(echo $config | sed -n 's/.*kernel-\\(.*\\)\\.config/\\1/p')\n    cp $config %{name}-%{specversion}-$arch.config\ndone"
new_loop = "cp kernel-x86_64.config %{name}-%{specversion}-x86_64.config"
text = replace_once(text, old_loop, new_loop, "config rename loop")

text = replace_once(text, "Source3001: kernel-local", "Source3001: kernel-local\nSource1100: kernel-x86_64.config", "config Source entry")

# Downstream fixes are carried as proper RPM patches applied in %prep, so the
# kernel tarball can stay the pristine Ubuntu tag content.
patch_entries = (
    "Patch9000: 0001-UBUNTU-EL-exclude-linux-apparmor.h-from-UAPI-header-syntax-test.patch\n"
    "Patch9001: 0002-UBUNTU-EL-fix-min_sz_region-typo-in-damon_set_regions.patch"
)
text = replace_once(text, "Patch999999: linux-kernel-test.patch", "Patch999999: linux-kernel-test.patch\n" + patch_entries, "patch source entries")

# with_debuginfo=0 must only suppress debuginfo RPM generation
# (_enable_debug_packages, handled elsewhere in the spec). It must NOT strip
# CONFIG_DEBUG_INFO from .config: BTF is generated from DWARF at build time
# and is required at runtime by scx/BPF CO-RE/systemd. Full DWARF compile costs
# build resources, but final artifacts stay small because modules are stripped
# at install and bzImage never carries DWARF.
sed_block = "%if %{with_debuginfo} == 0\n    sed -i 's/^\\(CONFIG_DEBUG_INFO.*\\)=y/# \\1 is not set/' .config\n%endif"
text = replace_once(text, sed_block, "# DEBUG_INFO/BTF intentionally kept even without debuginfo RPMs (scx/BPF)", "debuginfo config strip")

# driver_cert/kpatch_cert are only defined inside the signkernel block in CIQ's
# spec. With signkernel disabled but signmodules still enabled, reference the
# public-cert sources directly when constructing the in-kernel trusted keyring.
old_apply = "ApplyOptionalPatch linux-kernel-test.patch"
new_apply = ("ApplyOptionalPatch linux-kernel-test.patch\n"
    "ApplyPatch 0001-UBUNTU-EL-exclude-linux-apparmor.h-from-UAPI-header-syntax-test.patch\n"
    "ApplyPatch 0002-UBUNTU-EL-fix-min_sz_region-typo-in-damon_set_regions.patch")
text = replace_once(text, old_apply, new_apply, "downstream patch application")

text = replace_once(text, "openssl x509 -inform der -in %{driver_cert} -out ciqkerneldup1.pem", "openssl x509 -inform der -in %{SOURCE8003} -out ciqkerneldup1.pem", "driver cert reference")
text = replace_once(text, "openssl x509 -inform der -in %{kpatch_cert} -out ciqkernelkpatch1.pem", "openssl x509 -inform der -in %{SOURCE8004} -out ciqkernelkpatch1.pem", "kpatch cert reference")

out.write_text(text)
print(f"wrote {out}")
