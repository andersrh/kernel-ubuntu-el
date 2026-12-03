#!/bin/bash
# Sign all non-.src RPMs in a directory with the key in $GPG_PRIVATE_KEY and
# verify the signatures, or verify only.
#
# Usage: sign-rpms.sh [--verify-only] <dir>
#
# Env: GPG_PRIVATE_KEY   armored private key (required)
#      GPG_PASSPHRASE   key passphrase (optional)
#
# Exits non-zero if signing fails or any RPM is not properly signed.
set -euo pipefail

VERIFY_ONLY=0
if [ "${1:-}" = "--verify-only" ]; then
  VERIFY_ONLY=1
  shift
fi
dir="${1:?usage: sign-rpms.sh [--verify-only] <dir>}"

command -v gpg >/dev/null 2>&1 || dnf install -y gnupg2
if [ "$VERIFY_ONLY" -eq 0 ]; then
  command -v rpmsign >/dev/null 2>&1 || dnf install -y rpm-sign
fi

export GNUPGHOME="$(mktemp -d)"
chmod 700 "$GNUPGHOME"
echo "$GNUPGHOME" > /tmp/gnupghome.path
trap 'rm -rf "$GNUPGHOME" ~/.rpmmacros /tmp/gnupghome.path' EXIT

printf '%s' "${GPG_PRIVATE_KEY:?GPG_PRIVATE_KEY is not set}" | gpg --batch --import
FPR="$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')"
if [ -z "$FPR" ]; then
  echo "no secret key found after import"
  exit 1
fi

if [ "$VERIFY_ONLY" -eq 0 ]; then
  PASSOPT=""
  if [ -n "${GPG_PASSPHRASE:-}" ]; then
    printf '%s' "$GPG_PASSPHRASE" > "$GNUPGHOME/passphrase"
    chmod 600 "$GNUPGHOME/passphrase"
    PASSOPT="--passphrase-file $GNUPGHOME/passphrase"
  fi
  cat > ~/.rpmmacros <<RPMEOF
%_gpg_name $FPR
%__gpg_sign_cmd %{__gpg} gpg --batch --no-verbose --no-armor --pinentry-mode loopback $PASSOPT -u "%{_gpg_name}" -sbo %{__signature_filename} %{__plaintext_filename}
RPMEOF
  find "$dir" -name '*.rpm' ! -name '*.src.rpm' -print0 | sort -z | while IFS= read -r -d '' rpm; do
    echo "signing $(basename "$rpm")"
    rpmsign --addsign "$rpm"
  done
fi

gpg --export --armor "$FPR" > "$GNUPGHOME/pub.key"
rpm --import "$GNUPGHOME/pub.key"

failed=0
while IFS= read -r -d '' rpm; do
  out="$(rpm --checksig "$rpm" 2>&1 || true)"
  echo "$out"
  if echo "$out" | grep -qi 'not ok' \
      || ! echo "$out" | grep -q ' OK' \
      || ! echo "$out" | grep -qiE 'signatures|pgp|gpg'; then
    echo "ERROR: $rpm is not properly signed"
    failed=1
  fi
done < <(find "$dir" -name '*.rpm' ! -name '*.src.rpm' -print0 | sort -z)
if [ "$failed" -ne 0 ]; then
  echo "signature verification failed"
  exit 1
fi
echo "all RPMs in $dir are properly signed"
