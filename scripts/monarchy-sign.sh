#!/usr/bin/env bash
# scripts/monarchy-sign.sh -- GPG release and package signing for MonarchyOS.
#
# Usage:
#   monarchy-sign.sh release <dir> [--gnupghome <dir>] [--key <fpr>]
#   monarchy-sign.sh package <file.txz>... [--gnupghome <dir>] [--key <fpr>]
#   monarchy-sign.sh verify <dir|file> [--keyring <GPG-KEY>] [--ignore-missing]
#
#   release   Write <dir>/SHA256SUMS over every regular file in <dir> (except
#             SHA256SUMS and SHA256SUMS.asc) and create the detached armored
#             signature <dir>/SHA256SUMS.asc.
#   package   Create a Slackware-style detached armored signature <file>.asc
#             next to each <file>.txz.
#   verify    Check a release directory (SHA256SUMS.asc + SHA256SUMS + the
#             listed files) or a single signed file (<file>.asc) against the
#             repository GPG-KEY, using a throwaway keyring so the user's own
#             GnuPG keyring is never touched. The signing key's fingerprint
#             must equal the one pinned in etc/monarchy/release-key.fpr.
#
# Signing key:
#   The secret key is read from --gnupghome <dir>, or from $GNUPGHOME when that
#   is set in the environment. There is no built-in default.
#   --key <fpr> selects the key; it defaults to the pinned fingerprint and is
#   refused if it differs from the pin.
#   The passphrase is read only from $MONARCHY_GPG_PASSPHRASE and handed to gpg
#   through --passphrase-fd. It is never put on a command line or printed.
#
# Fail closed: nothing is signed unless the signing key's fingerprint equals
# the pinned fingerprint, and every signature is verified (and its signer
# fingerprint checked) immediately after it is created. A signature that does
# not verify is removed and the command exits non-zero.
#
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

PROG="monarchy-sign.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PIN_FILE="${REPO_ROOT}/etc/monarchy/release-key.fpr"
DEFAULT_KEYRING="${REPO_ROOT}/GPG-KEY"

die() {
  echo "${PROG}: $*" >&2
  exit 1
}

usage() {
  sed -n '3,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

norm_fpr() {
  printf '%s' "$1" | tr -d '[:space:]' | tr 'a-f' 'A-F'
}

# Read the pinned fingerprint: first non-comment, non-blank line.
read_pin() {
  local line
  [ -f "$PIN_FILE" ] || die "pinned fingerprint file not found: $PIN_FILE"
  line="$(grep -v '^[[:space:]]*#' "$PIN_FILE" | grep -v '^[[:space:]]*$' | head -n 1 || true)"
  line="$(norm_fpr "$line")"
  [[ "$line" =~ ^[0-9A-F]{40}$ ]] || die "pinned fingerprint in $PIN_FILE is not a 40-hex-digit v4 fingerprint"
  printf '%s' "$line"
}

# Primary-key fingerprints in a keyring listing (colon format).
list_fprs() {
  local home="$1" which="$2"
  # Only primary keys (the fpr line right after pub/sec), not subkeys.
  GNUPGHOME="$home" gpg --batch --with-colons "$which" 2>/dev/null \
    | awk -F: '$1 == "pub" || $1 == "sec" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }'
}

TMPDIRS=()
cleanup() {
  local d
  for d in "${TMPDIRS[@]}"; do
    [ -n "$d" ] && rm -rf "$d"
  done
}
trap cleanup EXIT

# Sets TMPDIR_NEW (not via $(...), so the cleanup list survives).
TMPDIR_NEW=""
new_tmpdir() {
  TMPDIR_NEW="$(mktemp -d)"
  chmod 0700 "$TMPDIR_NEW"
  TMPDIRS+=("$TMPDIR_NEW")
}

# Verify SIG over FILE with keyring home VRFY_HOME; require signer == PIN.
# Prints nothing on success.
check_sig() {
  local vrfy_home="$1" sig="$2" file="$3" pin="$4" status signer
  status="$(GNUPGHOME="$vrfy_home" gpg --batch --no-auto-key-retrieve --status-fd 1 \
    --verify "$sig" "$file" 2>/dev/null || true)"
  if ! printf '%s\n' "$status" | grep -q '^\[GNUPG:\] GOODSIG '; then
    return 1
  fi
  if printf '%s\n' "$status" | grep -qE '^\[GNUPG:\] (EXPKEYSIG|REVKEYSIG|EXPSIG|BADSIG|ERRSIG) '; then
    return 1
  fi
  signer="$(printf '%s\n' "$status" | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $3; exit }')"
  # VALIDSIG reports the signing (sub)key first; accept the primary key too.
  local primary
  primary="$(printf '%s\n' "$status" | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF; exit }')"
  [ "$signer" = "$pin" ] || [ "$primary" = "$pin" ] || return 2
  return 0
}

# Build a temporary verification keyring from an armored public key file and
# make sure it holds exactly the pinned key.
make_verify_home() {
  local keyring="$1" pin="$2" home fprs
  [ -f "$keyring" ] || die "public key not found: $keyring"
  if grep -q 'PRIVATE KEY' "$keyring"; then
    die "$keyring contains secret key material; refusing"
  fi
  new_tmpdir
  home="$TMPDIR_NEW"
  GNUPGHOME="$home" gpg --batch --quiet --import "$keyring" 2>/dev/null \
    || die "could not import public key from $keyring"
  fprs="$(list_fprs "$home" --list-keys | tr '\n' ' ')"
  [ "$fprs" = "$pin " ] \
    || die "public key in $keyring (fingerprint: ${fprs:-none}) does not match pinned $pin"
  VRFY_HOME="$home"
}

# Check the files listed in <dir>/SHA256SUMS. With --ignore-missing, files
# that were not downloaded are skipped, but at least one must be present.
check_sums() {
  local dir="$1" f missing=0 present=0
  if [ "$IGNORE_MISSING" = "yes" ]; then
    while read -r _ f; do
      f="${f#\*}"
      if [ -e "$dir/$f" ]; then present=$((present + 1)); else missing=$((missing + 1)); fi
    done < "$dir/SHA256SUMS"
    [ "$present" -gt 0 ] || { echo "${PROG}: none of the files listed in $dir/SHA256SUMS are present" >&2; return 1; }
    ( cd "$dir" && sha256sum --quiet --ignore-missing -c SHA256SUMS ) || return 1
    echo "${PROG}: $present listed file(s) match, $missing not present (ignored)"
  else
    ( cd "$dir" && sha256sum --quiet -c SHA256SUMS ) || return 1
    echo "${PROG}: all files listed in $dir/SHA256SUMS match"
  fi
}

# --- argument parsing -------------------------------------------------------
[ $# -ge 1 ] || { usage >&2; exit 2; }
CMD="$1"
shift

GNUPGHOME_OPT=""
KEY_OPT=""
KEYRING_OPT=""
IGNORE_MISSING="no"
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --gnupghome) [ $# -ge 2 ] || die "--gnupghome requires a directory"; GNUPGHOME_OPT="$2"; shift 2 ;;
    --gnupghome=*) GNUPGHOME_OPT="${1#*=}"; shift ;;
    --key) [ $# -ge 2 ] || die "--key requires a fingerprint"; KEY_OPT="$2"; shift 2 ;;
    --key=*) KEY_OPT="${1#*=}"; shift ;;
    --keyring) [ $# -ge 2 ] || die "--keyring requires a file"; KEYRING_OPT="$2"; shift 2 ;;
    --ignore-missing) IGNORE_MISSING="yes"; shift ;;
    --passphrase|--passphrase=*|--passphrase-file)
      die "the passphrase is read only from \$MONARCHY_GPG_PASSPHRASE; refusing $1" ;;
    -h|--help) usage; exit 0 ;;
    --) shift; while [ $# -gt 0 ]; do ARGS+=("$1"); shift; done ;;
    -*) die "unknown option: $1" ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

command -v gpg >/dev/null 2>&1 || die "gpg is not installed"
PIN="$(read_pin)"

# Locate and validate the signing key home. Sets SIGN_HOME.
SIGN_HOME=""
prepare_signing() {
  local fprs
  if [ -n "$GNUPGHOME_OPT" ]; then
    SIGN_HOME="$GNUPGHOME_OPT"
  elif [ -n "${GNUPGHOME:-}" ]; then
    SIGN_HOME="$GNUPGHOME"
  else
    die "no signing key home: pass --gnupghome <dir> or set GNUPGHOME"
  fi
  [ -d "$SIGN_HOME" ] || die "signing key home is not a directory: $SIGN_HOME"
  [ -n "${MONARCHY_GPG_PASSPHRASE:-}" ] || die "MONARCHY_GPG_PASSPHRASE is not set; refusing to sign"

  if [ -n "$KEY_OPT" ]; then
    KEY="$(norm_fpr "$KEY_OPT")"
    [ "$KEY" = "$PIN" ] \
      || die "--key $KEY does not match the pinned release key $PIN; refusing to sign"
  else
    KEY="$PIN"
  fi

  fprs="$(list_fprs "$SIGN_HOME" --list-secret-keys | tr '\n' ' ')"
  case " $fprs " in
    *" $PIN "*) ;;
    *) die "signing key home $SIGN_HOME does not hold the pinned release key $PIN (found: ${fprs:-none}); refusing to sign" ;;
  esac
}

# Detached-sign FILE to SIG, then verify SIG. The signature is written to a
# temporary name and moved into place only after it verifies, so a failed
# re-sign never destroys a previous good signature.
sign_one() {
  local file="$1" sig="$2" tmp
  tmp="${sig}.tmp.$$"
  rm -f "$tmp"
  # Drop any passphrase gpg-agent has cached for this key home, so the
  # passphrase supplied in MONARCHY_GPG_PASSPHRASE is the one actually checked.
  gpgconf --homedir "$SIGN_HOME" --kill gpg-agent >/dev/null 2>&1 || true
  if ! printf '%s\n' "$MONARCHY_GPG_PASSPHRASE" \
      | GNUPGHOME="$SIGN_HOME" gpg --batch --yes --quiet --pinentry-mode loopback \
          --passphrase-fd 0 --local-user "$KEY" --digest-algo SHA512 \
          --detach-sign --armor --output "$tmp" "$file" 2>/dev/null; then
    rm -f "$tmp"
    die "signing failed for $file (wrong passphrase or unusable key?)"
  fi
  if ! check_sig "$SIGN_HOME" "$tmp" "$file" "$PIN"; then
    rm -f "$tmp"
    die "signature for $file did not verify against the pinned key; discarded it"
  fi
  mv -f "$tmp" "$sig"
}

case "$CMD" in
  release)
    [ "${#ARGS[@]}" -eq 1 ] || die "usage: $PROG release <dir>"
    dir="${ARGS[0]}"
    [ -d "$dir" ] || die "not a directory: $dir"
    prepare_signing
    # Plain names only, so SHA256SUMS stays trivially parseable.
    while IFS= read -r -d '' f; do
      case "$f" in
        *$'\n'*) die "unsupported file name in $dir: $f" ;;
      esac
    done < <(find "$dir" -maxdepth 1 -type f -printf '%P\0')
    new_tmpdir
    sums_tmp="${TMPDIR_NEW}/SHA256SUMS"
    ( cd "$dir" && find . -maxdepth 1 -type f ! -name SHA256SUMS ! -name SHA256SUMS.asc -printf '%P\0' \
        | LC_ALL=C sort -z | xargs -0 -r sha256sum -- > "$sums_tmp" )
    [ -s "$sums_tmp" ] || die "no files to checksum in $dir"
    cp "$sums_tmp" "$dir/SHA256SUMS"
    sign_one "$dir/SHA256SUMS" "$dir/SHA256SUMS.asc"
    echo "${PROG}: wrote $dir/SHA256SUMS and $dir/SHA256SUMS.asc (signed by $PIN, verified)"
    ;;

  package)
    [ "${#ARGS[@]}" -ge 1 ] || die "usage: $PROG package <file.txz>..."
    for f in "${ARGS[@]}"; do
      case "$f" in
        *.txz|*.tgz|*.tlz|*.tbz) ;;
        *) die "not a Slackware package (expected .txz/.tgz/.tlz/.tbz): $f" ;;
      esac
      [ -f "$f" ] || die "package not found: $f"
    done
    prepare_signing
    for f in "${ARGS[@]}"; do
      sign_one "$f" "$f.asc"
      echo "${PROG}: wrote $f.asc (signed by $PIN, verified)"
    done
    ;;

  verify)
    [ "${#ARGS[@]}" -eq 1 ] || die "usage: $PROG verify <dir|file>"
    [ -z "$GNUPGHOME_OPT" ] || die "--gnupghome is for signing; verify always uses a temporary keyring"
    target="${ARGS[0]}"
    keyring="${KEYRING_OPT:-$DEFAULT_KEYRING}"
    make_verify_home "$keyring" "$PIN"
    vhome="$VRFY_HOME"

    if [ -d "$target" ]; then
      [ -f "$target/SHA256SUMS" ] || die "$target/SHA256SUMS not found"
      [ -f "$target/SHA256SUMS.asc" ] || die "$target/SHA256SUMS.asc not found"
      if check_sig "$vhome" "$target/SHA256SUMS.asc" "$target/SHA256SUMS" "$PIN"; then
        echo "${PROG}: good signature on $target/SHA256SUMS by $PIN"
      else
        die "BAD or untrusted signature on $target/SHA256SUMS"
      fi
      check_sums "$target" || die "checksum mismatch in $target"
    elif [ -f "$target" ]; then
      case "$target" in
        *.asc) sig="$target"; file="${target%.asc}" ;;
        *) file="$target"; sig="$target.asc" ;;
      esac
      [ -f "$file" ] || die "signed file not found: $file"
      [ -f "$sig" ] || die "signature not found: $sig"
      if check_sig "$vhome" "$sig" "$file" "$PIN"; then
        echo "${PROG}: good signature on $file by $PIN"
      else
        die "BAD or untrusted signature on $file"
      fi
      if [ "$(basename "$file")" = "SHA256SUMS" ]; then
        check_sums "$(dirname "$file")" || die "checksum mismatch for $file"
      fi
    else
      die "not found: $target"
    fi
    ;;

  -h|--help|help)
    usage
    ;;
  *)
    die "unknown subcommand: $CMD (try --help)"
    ;;
esac
