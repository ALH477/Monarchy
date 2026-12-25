#!/usr/bin/env bash
# tests/signing-test.sh -- tests for scripts/monarchy-sign.sh and nix2txz --sign.
#
# Generates a throwaway ed25519 key in a temporary GNUPGHOME (never the real
# release key) and pins it in a temporary copy of the repository layout, so
# the committed pin and GPG-KEY are not involved in signing. Checks:
#   1. release signing writes SHA256SUMS + SHA256SUMS.asc, and verify passes
#   2. a tampered SHA256SUMS (or a tampered listed file) fails verification
#   3. a key whose fingerprint is not the pinned one is refused
#   4. package writes a valid Slackware-style <file>.txz.asc
#   5. missing passphrase / missing key home / wrong passphrase are refused
#   6. verify never writes to the caller's GnuPG home
#   7. nix2txz --sign produces <pkg>.txz.asc, and refuses without the passphrase
#   8. the committed GPG-KEY fingerprint equals etc/monarchy/release-key.fpr
#
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
cleanup() {
  GNUPGHOME="$WORK/gnupg" gpgconf --kill gpg-agent >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

pass=0
fail=0
ok()  { printf '  [PASS] %s\n' "$*"; pass=$((pass + 1)); }
bad() { printf '  [FAIL] %s\n' "$*"; fail=$((fail + 1)); }
check() {
  local desc="$1"; shift
  if "$@"; then ok "$desc"; else bad "$desc"; fi
}

command -v gpg >/dev/null 2>&1 || { echo "signing-test: gpg is required" >&2; exit 1; }

TEST_PASS="throwaway-test-passphrase"
KEYHOME="$WORK/gnupg"
mkdir -p "$KEYHOME"
chmod 0700 "$KEYHOME"
GNUPGHOME="$KEYHOME" gpg --batch --quiet --pinentry-mode loopback --passphrase "$TEST_PASS" \
  --quick-generate-key "Monarchy signing test throwaway <test@example.invalid>" ed25519 sign 1d
TEST_FPR="$(GNUPGHOME="$KEYHOME" gpg --batch --with-colons --list-keys \
  | awk -F: '$1 == "fpr" { print $10; exit }')"

# Temporary repository layout with the throwaway key pinned.
FAKE="$WORK/repo"
mkdir -p "$FAKE/scripts" "$FAKE/etc/monarchy"
cp "$REPO_ROOT/scripts/monarchy-sign.sh" "$REPO_ROOT/scripts/monarchy-nix2txz.sh" "$FAKE/scripts/"
GNUPGHOME="$KEYHOME" gpg --batch --armor --export "$TEST_FPR" > "$FAKE/GPG-KEY"
printf '# throwaway test pin\n%s\n' "$TEST_FPR" > "$FAKE/etc/monarchy/release-key.fpr"
SIGN="$FAKE/scripts/monarchy-sign.sh"

REL="$WORK/release"
mkdir -p "$REL"
echo "image bytes" > "$REL/monarchy-test.img.xz"
echo "notes" > "$REL/SOURCES.md"

echo "== 1. release signing and verification"
if MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" release "$REL" --gnupghome "$KEYHOME" --key "$TEST_FPR" > "$WORK/log1" 2>&1; then
  ok "release signed"
else
  bad "release signing failed"; cat "$WORK/log1"
fi
check "SHA256SUMS written" test -s "$REL/SHA256SUMS"
check "SHA256SUMS.asc written" test -s "$REL/SHA256SUMS.asc"
check "SHA256SUMS.asc is armored" grep -q '^-----BEGIN PGP SIGNATURE-----' "$REL/SHA256SUMS.asc"
check "SHA256SUMS lists both files" test "$(wc -l < "$REL/SHA256SUMS")" = 2
if grep -q "SHA256SUMS" "$REL/SHA256SUMS"; then bad "SHA256SUMS lists itself"; else ok "SHA256SUMS excludes itself"; fi
if env -u GNUPGHOME "$SIGN" verify "$REL" > "$WORK/log2" 2>&1; then
  ok "verify release directory"
else
  bad "verify release directory failed"; cat "$WORK/log2"
fi
check "verify SHA256SUMS file" env -u GNUPGHOME "$SIGN" verify "$REL/SHA256SUMS"

# Same via GNUPGHOME from the environment instead of --gnupghome.
check "release signing via GNUPGHOME env" env GNUPGHOME="$KEYHOME" MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" release "$REL"

echo "== 2. tampering is detected"
cp "$REL/SHA256SUMS" "$WORK/SHA256SUMS.orig"
sed -i 's/^\(.\)/x/' "$REL/SHA256SUMS"
if "$SIGN" verify "$REL" > /dev/null 2>&1; then bad "tampered SHA256SUMS accepted"; else ok "tampered SHA256SUMS rejected"; fi
cp "$WORK/SHA256SUMS.orig" "$REL/SHA256SUMS"
echo "evil" >> "$REL/monarchy-test.img.xz"
if "$SIGN" verify "$REL" > /dev/null 2>&1; then bad "tampered release file accepted"; else ok "tampered release file rejected"; fi
echo "image bytes" > "$REL/monarchy-test.img.xz"
check "restored release verifies again" "$SIGN" verify "$REL"
cp "$REL/SHA256SUMS.asc" "$WORK/asc.orig"
sed -i '3s/^./X/' "$REL/SHA256SUMS.asc"
if "$SIGN" verify "$REL" > /dev/null 2>&1; then bad "tampered signature accepted"; else ok "tampered signature rejected"; fi
cp "$WORK/asc.orig" "$REL/SHA256SUMS.asc"

echo "== 3. wrong-fingerprint key is refused"
# 3a. Throwaway key against the real repository pin.
rm -f "$REL/SHA256SUMS.asc"
if MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$REPO_ROOT/scripts/monarchy-sign.sh" release "$REL" --gnupghome "$KEYHOME" > "$WORK/log3" 2>&1; then
  bad "throwaway key signed against the real pinned fingerprint"
else
  ok "throwaway key refused by the real pinned fingerprint"
fi
check "no signature left behind" test ! -e "$REL/SHA256SUMS.asc"
# 3b. --key naming a different fingerprint than the pin.
if MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" release "$REL" --gnupghome "$KEYHOME" \
    --key 0000000000000000000000000000000000000000 > /dev/null 2>&1; then
  bad "--key with a non-pinned fingerprint accepted"
else
  ok "--key with a non-pinned fingerprint refused"
fi
# 3c. verify against a keyring holding a different key than the pin.
MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" release "$REL" --gnupghome "$KEYHOME" > /dev/null
OTHERHOME="$WORK/other-gnupg"
mkdir -p "$OTHERHOME"; chmod 0700 "$OTHERHOME"
GNUPGHOME="$OTHERHOME" gpg --batch --quiet --pinentry-mode loopback --passphrase x \
  --quick-generate-key "Other throwaway <other@example.invalid>" ed25519 sign 1d
GNUPGHOME="$OTHERHOME" gpg --batch --armor --export > "$WORK/other-GPG-KEY"
if "$SIGN" verify "$REL" --keyring "$WORK/other-GPG-KEY" > /dev/null 2>&1; then
  bad "verify accepted a keyring that does not hold the pinned key"
else
  ok "verify refused a keyring that does not hold the pinned key"
fi
GNUPGHOME="$OTHERHOME" gpgconf --kill gpg-agent > /dev/null 2>&1 || true
# 3d. A signature made by another key is rejected even if SHA256SUMS is intact.
GNUPGHOME="$OTHERHOME" gpg --batch --quiet --pinentry-mode loopback --passphrase x \
  --yes --detach-sign --armor --output "$REL/SHA256SUMS.asc" "$REL/SHA256SUMS"
if "$SIGN" verify "$REL" > /dev/null 2>&1; then bad "signature by another key accepted"; else ok "signature by another key rejected"; fi
MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" release "$REL" --gnupghome "$KEYHOME" > /dev/null

echo "== 4. package signatures"
PKG="$WORK/monarchy-test-1.0-noarch-1_monarchy.txz"
echo "pretend package" > "$PKG"
if MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" package "$PKG" --gnupghome "$KEYHOME" > "$WORK/log4" 2>&1; then
  ok "package signed"
else
  bad "package signing failed"; cat "$WORK/log4"
fi
check "<file>.txz.asc written" test -s "$PKG.asc"
check "<file>.txz.asc is armored" grep -q '^-----BEGIN PGP SIGNATURE-----' "$PKG.asc"
check "verify package" "$SIGN" verify "$PKG"
check "verify package via its .asc" "$SIGN" verify "$PKG.asc"
echo "tamper" >> "$PKG"
if "$SIGN" verify "$PKG" > /dev/null 2>&1; then bad "tampered package accepted"; else ok "tampered package rejected"; fi

echo "== 5. missing or wrong secrets fail closed"
if env -u MONARCHY_GPG_PASSPHRASE "$SIGN" package "$PKG" --gnupghome "$KEYHOME" > /dev/null 2>&1; then
  bad "signed without MONARCHY_GPG_PASSPHRASE"
else
  ok "refused without MONARCHY_GPG_PASSPHRASE"
fi
if env -u GNUPGHOME MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" package "$PKG" > /dev/null 2>&1; then
  bad "signed without a key home"
else
  ok "refused without --gnupghome or GNUPGHOME"
fi
cp "$PKG.asc" "$WORK/pkg.asc.orig"
if MONARCHY_GPG_PASSPHRASE="wrong-passphrase" "$SIGN" package "$PKG" --gnupghome "$KEYHOME" > /dev/null 2>&1; then
  bad "signed with a wrong passphrase"
else
  ok "wrong passphrase refused"
fi
check "previous package signature kept after failed re-sign" cmp -s "$WORK/pkg.asc.orig" "$PKG.asc"
if MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$SIGN" package "$PKG" --gnupghome "$KEYHOME" --passphrase x > /dev/null 2>&1; then
  bad "--passphrase option accepted"
else
  ok "--passphrase option refused"
fi

echo "== 6. verify leaves the caller's GnuPG home alone"
USERHOME="$WORK/user-gnupg"
mkdir -p "$USERHOME"; chmod 0700 "$USERHOME"
GNUPGHOME="$USERHOME" "$SIGN" verify "$REL" > /dev/null 2>&1 || true
check "caller keyring not created" test ! -e "$USERHOME/pubring.kbx"

echo "== 7. nix2txz --sign"
NIX2TXZ="$FAKE/scripts/monarchy-nix2txz.sh"
CLOSURE="$WORK/closure/nix/store/11111111111111111111111111111111-hello-1.0"
mkdir -p "$CLOSURE/bin"
printf '#!/bin/sh\necho hello\n' > "$CLOSURE/bin/hello"
chmod 0755 "$CLOSURE/bin/hello"
OUT="$WORK/txz"
mkdir -p "$OUT"
if GNUPGHOME="$KEYHOME" MONARCHY_GPG_PASSPHRASE="$TEST_PASS" "$NIX2TXZ" --input "$WORK/closure" \
    --name hello --version 1.0 --output-dir "$OUT" --sign > "$WORK/log7" 2>&1; then
  ok "nix2txz --sign succeeded"
else
  bad "nix2txz --sign failed"; cat "$WORK/log7"
fi
TXZ="$(find "$OUT" -maxdepth 1 -name 'hello-1.0-*.txz' | head -n 1)"
check "nix2txz wrote the package" test -n "$TXZ"
check "nix2txz wrote <pkg>.txz.asc" test -n "$TXZ" -a -s "$TXZ.asc"
check "nix2txz signature verifies" "$SIGN" verify "$TXZ"
rm -f "$OUT"/*.asc
if env -u MONARCHY_GPG_PASSPHRASE GNUPGHOME="$KEYHOME" "$NIX2TXZ" --input "$WORK/closure" \
    --name hello --version 1.0 --output-dir "$OUT" --sign > /dev/null 2>&1; then
  bad "nix2txz --sign ran without MONARCHY_GPG_PASSPHRASE"
else
  ok "nix2txz --sign refused without MONARCHY_GPG_PASSPHRASE"
fi

echo "== 8. committed public key matches the pinned fingerprint"
committed_fpr="$(gpg --batch --show-keys --with-colons "$REPO_ROOT/GPG-KEY" | awk -F: '$1 == "fpr" { print $10; exit }')"
pinned_fpr="$(grep -v '^[[:space:]]*#' "$REPO_ROOT/etc/monarchy/release-key.fpr" | grep -v '^[[:space:]]*$' | head -n 1 | tr -d '[:space:]')"
check "GPG-KEY fingerprint $committed_fpr equals pin" test "$committed_fpr" = "$pinned_fpr"
check "pinned fingerprint is the MonarchyOS release key" test "$pinned_fpr" = "FC504EA7C7CF756BD2D1AE21BC879AD56DCCD5D0"
if grep -q "PRIVATE KEY" "$REPO_ROOT/GPG-KEY"; then bad "GPG-KEY holds secret key material"; else ok "GPG-KEY holds no secret key material"; fi

echo "---"
echo "signing-test: PASS=$pass FAIL=$fail"
[ "$fail" -eq 0 ]
