# Releasing MonarchyOS

How a MonarchyOS release is built, tested, signed and published. Releases are
signed with the **MonarchyOS Release Signing Key** (ed25519), whose public half
is [`GPG-KEY`](../GPG-KEY) at the repository root and whose fingerprint is
pinned in [`etc/monarchy/release-key.fpr`](../etc/monarchy/release-key.fpr):

```text
FC50 4EA7 C7CF 756B D2D1  AE21 BC87 9AD5 6DCC D5D0
```

Key policy, rotation and revocation are described in
[SECURITY.md](SECURITY.md#release-signing-key). Users verify downloads as
described in the README section
[Verifying releases](../README.md#verifying-releases).

## Who signs

The secret key lives only in the owner's signing key home
(`/home/box/.monarchy-gnupg` on the build host used so far), and its passphrase
lives only in the owner's vault. Signing is done either by the owner, or by the
Monarchy Distro bot **only when the owner has made the vault passphrase
available to it as the environment variable `MONARCHY_GPG_PASSPHRASE`**. The
passphrase is never written to a file in the repository, never passed on a
command line, and never printed.

`scripts/monarchy-sign.sh` refuses to sign unless:

- a key home is given with `--gnupghome <dir>` or `$GNUPGHOME`;
- `$MONARCHY_GPG_PASSPHRASE` is set;
- the key home holds a secret key whose fingerprint equals the pinned one
  (and `--key <fpr>`, if given, equals it too).

Every signature is verified immediately after it is created, and the signer's
fingerprint must be the pinned key.

## Procedure

1. **Prepare.** Start from a clean `main` with green CI:

   ```sh
   git checkout main && git pull --ff-only
   git log -1 --oneline
   ```

2. **Build** the release artifacts into one directory, for example the
   FML13V01 SD image, the x86-64 judges, tagfiles, boot evidence logs and the
   GPL source bundles (see `boards/framework13-riscv/README.md` and
   `docs/NIX2TXZ.md`). Put only files meant for download in that directory.

3. **Test** the artifacts: run the test suite and boot the exact image that
   will be published.

   ```sh
   bash tests/signing-test.sh
   bash tests/nix2txz-test.sh
   bash tests/sd-image-ssh-test.sh
   bash tests/boot/riscv64-claim.sh      # needs the prebuilt RISC-V RT kernel
   ```

4. **Sign.** `release` writes `SHA256SUMS` over every file in the directory
   and the detached signature `SHA256SUMS.asc`:

   ```sh
   scripts/monarchy-sign.sh release dist/vX.Y.Z --gnupghome /home/box/.monarchy-gnupg
   ```

   Individual Slackware packages get Slackware-style detached signatures:

   ```sh
   scripts/monarchy-sign.sh package dist/vX.Y.Z/*.txz --gnupghome /home/box/.monarchy-gnupg
   # or, while converting a Nix closure:
   GNUPGHOME=/home/box/.monarchy-gnupg scripts/monarchy-nix2txz.sh ... --sign
   ```

5. **Publish** with the GitHub CLI, attaching `SHA256SUMS`, `SHA256SUMS.asc`
   and `GPG-KEY` along with the artifacts:

   ```sh
   cp GPG-KEY dist/vX.Y.Z/
   gh release create vX.Y.Z -R ALH477/Monarchy --prerelease \
     --title "MonarchyOS vX.Y.Z" --notes-file dist/notes.md \
     dist/vX.Y.Z/*
   # or add files to an existing release:
   gh release upload vX.Y.Z -R ALH477/Monarchy dist/vX.Y.Z/SHA256SUMS.asc dist/vX.Y.Z/GPG-KEY
   ```

   If an artifact is replaced after signing, run `release` again and upload
   the new `SHA256SUMS` and `SHA256SUMS.asc`.

6. **Verify** the published release by downloading it back:

   ```sh
   mkdir -p /tmp/verify-vX.Y.Z && cd /tmp/verify-vX.Y.Z
   gh release download vX.Y.Z -R ALH477/Monarchy
   /path/to/Monarchy/scripts/monarchy-sign.sh verify .
   ```

   `verify` imports the repository `GPG-KEY` into a temporary keyring, checks
   that it is the pinned key, checks the signature on `SHA256SUMS`, and checks
   every listed checksum. It never touches your own GnuPG keyring.

## Testing the tooling

`tests/signing-test.sh` never uses the real release key. It creates a
throwaway ed25519 key in a temporary `GNUPGHOME`, pins that key in a temporary
copy of the repository layout, and checks signing, verification, tampering,
refusal of a non-pinned key, package signatures and `nix2txz --sign`. CI runs
it on every push.
