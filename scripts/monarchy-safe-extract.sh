#!/usr/bin/env bash
# monarchy-safe-extract.sh -- Tarball extraction gated by exsecutor-arca.
#
# Decompresses a tar archive to a temporary file, runs the pure-Exsecutor
# exsecutor-arca tar-header security judge on the uncompressed tar stream,
# and only extracts into <dest-dir> if arca returns ADMIT. If arca refuses
# the archive (symlinks, hardlinks, device nodes, FIFOs, path traversal, or
# non-zero trailing bytes), extraction is aborted and <dest-dir> is left
# completely untouched.
#
# Usage:
#   monarchy-safe-extract.sh [--arca <bin>] [--dry-run] <archive> <dest-dir>
#   monarchy-safe-extract.sh --help

set -euo pipefail

ARCA_BIN=""
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: monarchy-safe-extract.sh [OPTIONS] <archive> <dest-dir>

Inspect a tar archive with exsecutor-arca before extracting it with tar.

Options:
  --arca <path>   Path to the exsecutor-arca binary (default: exsecutor-arca on PATH)
  --dry-run       Run exsecutor-arca and print its verdict, but do not extract
  -h, --help      Show this help message and exit

Supported archive extensions:
  .tar, .tar.gz, .tgz, .tar.xz, .txz, .tar.bz2, .tbz2, .tbz, .tar.zst, .tzst

Exit status:
  0  arca returned ADMIT (and extraction succeeded, unless --dry-run)
  1  arca returned REFUSE, or archive/tool error (<dest-dir> left untouched)
  2  usage error
EOF
}

die() {
  printf 'monarchy-safe-extract: %s\n' "$*" >&2
  exit 1
}

die_usage() {
  printf 'monarchy-safe-extract: %s\n' "$*" >&2
  usage >&2
  exit 2
}

POSITIONAL=()
while (( $# > 0 )); do
  case "$1" in
    --arca)
      (( $# >= 2 )) || die_usage "--arca requires a path"
      ARCA_BIN="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while (( $# > 0 )); do
        POSITIONAL+=("$1")
        shift
      done
      ;;
    -*)
      die_usage "unknown option: $1"
      ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done

(( ${#POSITIONAL[@]} == 2 )) || die_usage "expected <archive> and <dest-dir>"
ARCHIVE="${POSITIONAL[0]}"
DEST_DIR="${POSITIONAL[1]}"

[[ -f "$ARCHIVE" && -r "$ARCHIVE" ]] || die "archive not readable: $ARCHIVE"

if [[ -n "$ARCA_BIN" ]]; then
  [[ -x "$ARCA_BIN" ]] || die "exsecutor-arca not executable: $ARCA_BIN"
else
  ARCA_BIN="$(command -v exsecutor-arca 2>/dev/null || true)"
  [[ -n "$ARCA_BIN" ]] || die "exsecutor-arca not found on PATH (install slackbuilds/exsecutor-arca or pass --arca <path>)"
fi

command -v tar >/dev/null 2>&1 || die "tar is required"

TMPDIR_WORK="$(mktemp -d "${TMPDIR:-/tmp}/monarchy-safe-extract.XXXXXX")"
cleanup() {
  rm -rf "$TMPDIR_WORK"
}
trap cleanup EXIT

decompress_to_tar() {
  local src="$1" out="$2" lower
  lower="$(printf '%s' "$src" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    *.tar)
      printf '%s\n' "$src"
      return 0
      ;;
    *.tar.gz|*.tgz)
      command -v gzip >/dev/null 2>&1 || die "gzip is required for $src"
      gzip -dc -- "$src" > "$out" || die "gzip decompression failed: $src"
      ;;
    *.tar.xz|*.txz)
      command -v xz >/dev/null 2>&1 || die "xz is required for $src"
      xz -dc -- "$src" > "$out" || die "xz decompression failed: $src"
      ;;
    *.tar.bz2|*.tbz2|*.tbz)
      command -v bzip2 >/dev/null 2>&1 || die "bzip2 is required for $src"
      bzip2 -dc -- "$src" > "$out" || die "bzip2 decompression failed: $src"
      ;;
    *.tar.zst|*.tzst)
      command -v zstd >/dev/null 2>&1 || die "zstd is required for $src"
      zstd -dc -- "$src" > "$out" || die "zstd decompression failed: $src"
      ;;
    *)
      die "unsupported archive extension: $src"
      ;;
  esac
  printf '%s\n' "$out"
}

TAR_PATH="$(decompress_to_tar "$ARCHIVE" "$TMPDIR_WORK/archive.tar")"

ARCA_OUT=""
ARCA_RC=0
ARCA_OUT="$("$ARCA_BIN" < "$TAR_PATH" 2>&1)" || ARCA_RC=$?
VERDICT="$(printf '%s\n' "$ARCA_OUT" | tail -n 1)"

if (( ARCA_RC != 0 )) || [[ "$VERDICT" != "ADMIT" ]]; then
  printf 'monarchy-safe-extract: %s: %s\n' "$ARCHIVE" "${VERDICT:-REFUSE (exit $ARCA_RC)}" >&2
  exit 1
fi

printf 'monarchy-safe-extract: %s: %s\n' "$ARCHIVE" "$VERDICT"

if (( DRY_RUN == 1 )); then
  exit 0
fi

mkdir -p "$DEST_DIR"
if (( EUID == 0 )); then
  tar -xf "$TAR_PATH" -C "$DEST_DIR"
else
  tar --no-same-owner -xf "$TAR_PATH" -C "$DEST_DIR"
fi
