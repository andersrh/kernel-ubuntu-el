# kernel-ubuntu-el

Ubuntu's kernel (7.0 series, resolute) built as EL-native RPMs for Enterprise
Linux 10, using Ubuntu's own version-matched kernel config with a minimal
deliberate EL delta on top. The packaging is derived from CIQ's EL-native
kernel spec lineage (module splitting, kernel-rpm-macros, dracut/kernel-install
integration), so the resulting packages behave like native EL kernel packages.

## Design

- **Source**: pristine Ubuntu kernel git tag (`git.launchpad.net` resolute),
  shallow-cloned in CI. The tarball is the unmodified tag content.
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
- **Spec adaptation**: `ci/patch-ciq-spec.py` transforms CIQ's clk spec with
  anchor-checked edits (fails loudly if CIQ changes underneath us).

## CI/CD (Forgejo Actions)

`.forgejo/workflows/build.yml` runs daily (05:00) plus on pushes to ci/patches/
config/packaging and manually:

1. `ci/latest-ubuntu-tag.sh` - newest `Ubuntu-7.0.0-*` tag via git ls-remote
2. `ci/registry-check.py` - skip if that ABI is already published in the
   Forgejo RPM registry; otherwise compute buildid iteration counter
3. shallow clone the tag, read upstream patchlevel from the Makefile,
   `ci/write-versions.sh` + `ci/prepare-rpm-sources.sh`
4. SRPM + mock build (alma+epel-10 chroot)
5. sign with `secrets.GPG_PRIVATE_KEY` and upload to the owner's Forgejo RPM
   registry under group `kernel-ubuntu-el`

`sign-latest.yml` (manual) re-signs already-published packages, e.g. for
signing locally built RPMs after uploading them unsigned.

### Required Forgejo secrets

- `GPG_PRIVATE_KEY` - armored private key
- `GPG_PASSPHRASE` - key passphrase (if any)
- `PACKAGE_TOKEN` - token with package write permission

### Consumer setup

`RPM-GPG-KEY-kernel-ubuntu-el` is the public key for the repo (verify it
matches the signing key before publishing).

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
