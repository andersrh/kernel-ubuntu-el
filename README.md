# kernel-ubuntu-el

Ubuntu's kernel (7.0 series) built as EL-native RPMs for Enterprise Linux 10,
signed and published in a Forgejo RPM registry.

## Installation

The packages are GPG-signed. Because they are signed with a personal key
rather than the Forgejo instance's registry key, importing the correct key
first is required - otherwise dnf cannot verify the packages.

1. Import the GPG key:

   ```sh
   sudo rpm --import https://pc-rytteren.dk/forge/anders/kernel-ubuntu-el/raw/branch/master/RPM-GPG-KEY-kernel-ubuntu-el
   ```

2. Add the repository:

   ```sh
   sudo dnf config-manager --add-repo="https://pc-rytteren.dk/forge/api/packages/anders/rpm/kernel-ubuntu-el.repo"
   ```

3. Install the kernel:

   ```sh
   sudo dnf install kernel-ubuntu70
   ```

   The package is deliberately named `kernel-ubuntu70` rather than `kernel`,
   so it installs **alongside** the stock EL kernel instead of replacing it.
   The stock kernel remains available as a fallback in the boot menu.

   Useful optional subpackages:

   - `kernel-ubuntu70-modules-extra` - additional drivers not in the core set
   - `kernel-ubuntu70-modules-internal` - internal-use modules (e.g. BTRFS)
   - `kernel-ubuntu70-devel` - headers for building out-of-tree modules

4. Reboot and select the new kernel in the boot menu (it is sorted first by
   version, so normally it is the default):

   ```sh
   sudo reboot
   ```

5. Verify after booting:

   ```sh
   uname -r   # should print 7.0.x-1.ubuntuXX.XX.N.el10.x86_64+ubuntu70
   ```

### Automatic updates

New upstream Ubuntu stable releases are built, signed and published daily by
CI (see below), so `sudo dnf upgrade` will offer updated kernel-ubuntu70
packages as they appear.

## Design

- **Source**: pristine Ubuntu kernel git tag (`git.launchpad.net` resolute),
  shallow-cloned in CI. The tarball is the unmodified tag content.
  Version selection follows what Ubuntu actually publishes to users
  (the Release/Updates/Security archive pockets, queried via the Launchpad
  API) - never the newest git tag, which runs ahead while uploads sit in
  -proposed.
- **Downstream changes**: carried as proper RPM patches in `patches/`, applied
  in the spec's `%prep` - never baked into the tarball.
- **Config**: `config/kernel-x86_64.config` = Ubuntu's own flattened amd64
  config (version-matched, Canonical-tested) plus a minimal deliberate delta:
  - `CONFIG_LSM="lockdown,yama,integrity,selinux,bpf,landlock"` - SELinux as
    the active major LSM (EL ordering); AppArmor stays compiled in but dormant
  - `CONFIG_SYSTEM_TRUSTED_KEYS=""` / `CONFIG_SYSTEM_REVOCATION_KEYS=""` -
    Canonical's cert placeholders reference files only present in their own
    build environment
  - binder, IMA/EVM, audit, hardening, BTF are inherited from Ubuntu untouched
  - regenerate with `ci/generate-config.sh` when Ubuntu's series moves
- **Packaging**: derived from CIQ's EL-native kernel spec lineage (module
  splitting, kernel-rpm-macros, dracut/kernel-install integration), vendored
  in `packaging/`, so the resulting packages behave like native EL kernel
  packages. `ci/patch-ciq-spec.py` transforms the spec with anchor-checked
  edits (fails loudly if CIQ changes underneath us).

## CI/CD (Forgejo Actions)

`.forgejo/workflows/build.yml` runs daily (05:00) plus on pushes to ci/patches/
config/packaging and manually:

1. `ci/latest-ubuntu-tag.sh` - newest `Ubuntu-7.0.0-*` tag via git ls-remote
2. `ci/registry-check.py` - skip if that ABI is already published; otherwise
   compute buildid iteration counter
3. shallow clone the tag, read upstream patchlevel from the Makefile,
   `ci/write-versions.sh` + `ci/prepare-rpm-sources.sh`
4. SRPM + mock build (alma+epel-10 chroot)
5. sign with `secrets.GPG_PRIVATE_KEY` and upload to the owner's Forgejo RPM
   registry under group `kernel-ubuntu-el`

`sign-latest.yml` (manual) re-signs already-published packages, e.g. for
signing locally built RPMs after uploading them unsigned.

## Local build

`ci/prepare-rpm-sources.sh` + `ci/build-rpm.sh` build the kernel with direct
rpmbuild given an Ubuntu kernel git clone (set `UBUNTU_SRC` if not at
`linux-ubuntu-7.0/`). The CI workflow uses the same preparation script but
builds through mock.

## Verified state

Iteration 3 (`7.0.14-1.ubuntu44.44.3.el10`) boot-verified on EL10 bootc:
SELinux Enforcing with correct LSM order, binder as module + binderfs working,
BTF present (scx prerequisites), AVC baseline statistically identical to the
stock 6.12 kernel.
