#!/usr/bin/env bash
# scripts/monarchy-nix2txz.sh -- Convert a Nix store closure (tarball or dir)
# into a self-contained, store-free Slackware .txz package for MonarchyOS.
#
# Supports cross-packaging on an x86_64 host for riscv64 (e.g. Framework 13
# RISC-V / DeepComputing FML13V01) as well as native x86_64, aarch64, and
# noarch packages. Requires NO Nix installation on the Slackware/Monarchy side.
#
# SPDX-License-Identifier: BSD-2-Clause
set -euo pipefail

VERSION_TOOL="0.1.0"

INPUT=""
OUTPUT=""
OUTPUT_DIR="."
PKG_NAME=""
PKG_VERSION=""
PKG_ARCH=""
PKG_BUILD="1"
PKG_TAG="_monarchy"
PREFIX=""
MAIN_STORE=""
DESC_SUMMARY=""
SYSTEM_INTERP="no"
SHARED_RUNTIME=""
EXCLUDE_LIBS_DIR=""
USE_MAKEPKG="no"
STRIP_BINARIES="yes"
PRUNE_DEV="yes"
KEEP_ALL_BINS="no"
ALLOW_STORE_STRINGS=()
PATCHELF_BIN="${PATCHELF:-}"
SIGN="no"

usage() {
  cat <<'EOF'
Usage: monarchy-nix2txz.sh --input <closure.tar|dir> --name <pkg> --version <ver> [options]

Convert a Nix store closure into a relocated, /nix/store-free Slackware .txz.

Required:
  --input <path>             Closure tarball (.tar/.tar.gz/.tar.xz/.tar.zst) or
                             directory containing nix/store/<hash>-<name> trees
  --name <pkg>               Slackware package name (e.g. demod-rt, hello)
  --version <ver>            Package version (e.g. 0.1.0, 2.12.3)

Optional:
  --output <file.txz>        Explicit output .txz path
                             (default: <output-dir>/<name>-<ver>-<arch>-<build><tag>.txz)
  --output-dir <dir>         Output directory when --output is not set (default: .)
  --arch <arch>              Expected arch (riscv64|x86_64|aarch64|i586|noarch);
                             auto-detected from ELF e_machine and verified if set
  --build <N>                Slackware build number (default: 1)
  --tag <tag>                Slackware build tag (default: _monarchy)
  --prefix <dir>             Install prefix inside rootfs (default: /opt/monarchy/<name>)
  --main <substring>         Substring to identify the primary store path when
                             auto-detection is ambiguous (default: <name>)
  --summary <text>           Short summary for install/slack-desc (<= 60 chars)
  --system-interp            Point PT_INTERP at system /lib/ld-linux-*.so.* instead
                             of bundling glibc/ld-linux under <prefix>/lib
  --shared-runtime <prefix>  Use an external shared runtime prefix (e.g. /opt/demod/runtime)
                             for PT_INTERP and secondary RPATH
  --exclude-libs-from <dir>  Skip bundling shared libs whose basename already exists in <dir>
  --keep-all-bins            Copy binaries from all closure store paths (not just primary)
  --no-strip                 Do not strip debug symbols from copied ELF binaries
  --no-prune                 Keep docs, headers, manpages, and static archives
  --makepkg                  Use /sbin/makepkg when available instead of tar+xz
  --allow-store-string <rel> Allow-list a specific relative file path in the /nix/store gate
                             (repeatable; prints a warning with justification)
  --patchelf <path>          Path to patchelf binary (default: auto-detect)
  --sign                     Also write <output>.asc with scripts/monarchy-sign.sh
                             package (needs MONARCHY_GPG_PASSPHRASE and the
                             signing key home in GNUPGHOME; see docs/RELEASING.md)
  -h, --help                 Show this help
  -V, --version-tool         Show converter version
EOF
}

die() {
  echo "monarchy-nix2txz.sh: $*" >&2
  exit 1
}

warn() {
  echo "monarchy-nix2txz.sh: warning: $*" >&2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --input)              INPUT="${2:?--input requires a path}"; shift 2 ;;
    --output)             OUTPUT="${2:?--output requires a path}"; shift 2 ;;
    --output-dir)         OUTPUT_DIR="${2:?--output-dir requires a dir}"; shift 2 ;;
    --name)               PKG_NAME="${2:?--name requires a name}"; shift 2 ;;
    --version)            PKG_VERSION="${2:?--version requires a version}"; shift 2 ;;
    --arch)               PKG_ARCH="${2:?--arch requires an arch}"; shift 2 ;;
    --build)              PKG_BUILD="${2:?--build requires a value}"; shift 2 ;;
    --tag)                PKG_TAG="${2:?--tag requires a value}"; shift 2 ;;
    --prefix)             PREFIX="${2:?--prefix requires a path}"; shift 2 ;;
    --main)               MAIN_STORE="${2:?--main requires a pattern}"; shift 2 ;;
    --summary)            DESC_SUMMARY="${2:?--summary requires text}"; shift 2 ;;
    --system-interp)      SYSTEM_INTERP="yes"; shift ;;
    --shared-runtime)     SHARED_RUNTIME="${2:?--shared-runtime requires a prefix}"; shift 2 ;;
    --exclude-libs-from)  EXCLUDE_LIBS_DIR="${2:?--exclude-libs-from requires a dir}"; shift 2 ;;
    --keep-all-bins)      KEEP_ALL_BINS="yes"; shift ;;
    --no-strip)           STRIP_BINARIES="no"; shift ;;
    --no-prune)           PRUNE_DEV="no"; shift ;;
    --makepkg)            USE_MAKEPKG="yes"; shift ;;
    --allow-store-string) ALLOW_STORE_STRINGS+=("${2:?--allow-store-string requires a path}"); shift 2 ;;
    --patchelf)           PATCHELF_BIN="${2:?--patchelf requires a path}"; shift 2 ;;
    --sign)               SIGN="yes"; shift ;;
    -h|--help)            usage; exit 0 ;;
    -V|--version-tool)    echo "monarchy-nix2txz.sh ${VERSION_TOOL}"; exit 0 ;;
    *)                    die "unknown option: $1 (try --help)" ;;
  esac
done

[ -n "$INPUT" ]       || die "--input is required"
[ -n "$PKG_NAME" ]    || die "--name is required"
[ -n "$PKG_VERSION" ] || die "--version is required"
[ -e "$INPUT" ]       || die "input not found: $INPUT"

if [ "$SIGN" = "yes" ]; then
  [ -n "${MONARCHY_GPG_PASSPHRASE:-}" ]     || die "--sign requires MONARCHY_GPG_PASSPHRASE in the environment"
  [ -n "${GNUPGHOME:-}" ]     || die "--sign requires GNUPGHOME (the signing key home) in the environment"
  [ -x "$(dirname "${BASH_SOURCE[0]}")/monarchy-sign.sh" ]     || die "--sign needs scripts/monarchy-sign.sh next to this script"
fi

case "$PKG_NAME" in
  */*|*[[:space:]]*) die "invalid --name: $PKG_NAME" ;;
esac
case "$PKG_VERSION" in
  */*|*-*|*[[:space:]]*) die "invalid --version (must not contain '-' or '/'): $PKG_VERSION" ;;
esac

if [ -z "$PREFIX" ]; then
  PREFIX="/opt/monarchy/${PKG_NAME}"
fi
case "$PREFIX" in
  /*) ;;
  *) die "--prefix must be an absolute path: $PREFIX" ;;
esac
PREFIX="${PREFIX%/}"
[ -n "$PREFIX" ] || die "--prefix cannot be /"
PREFIX_REL="${PREFIX#/}"

if [ -n "$SHARED_RUNTIME" ]; then
  case "$SHARED_RUNTIME" in
    /*) ;;
    *) die "--shared-runtime must be an absolute path: $SHARED_RUNTIME" ;;
  esac
  SHARED_RUNTIME="${SHARED_RUNTIME%/}"
fi

for cmd in tar xz readelf file grep find; do
  command -v "$cmd" >/dev/null 2>&1 || die "missing required tool: $cmd"
done

if [ -z "$PATCHELF_BIN" ]; then
  if command -v patchelf >/dev/null 2>&1; then
    PATCHELF_BIN="$(command -v patchelf)"
  else
    for cand in /nix/store/*-patchelf-*/bin/patchelf; do
      if [ -x "$cand" ] && "$cand" --version >/dev/null 2>&1; then
        PATCHELF_BIN="$cand"
        break
      fi
    done
  fi
fi
if [ -z "$PATCHELF_BIN" ] || [ ! -x "$PATCHELF_BIN" ]; then die "patchelf not found (install patchelf or pass --patchelf)"; fi

REWRITER=""
if command -v perl >/dev/null 2>&1; then
  REWRITER="perl"
elif command -v python3 >/dev/null 2>&1; then
  REWRITER="python3"
else
  die "perl or python3 is required for binary-safe /nix/store string scrubbing"
fi

WORK="$(mktemp -d)"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

# --- Step 1: Unpack or locate the closure store directory -----------------
CLOSURE_ROOT="${WORK}/closure"
STORE_DIR=""

if [ -d "$INPUT" ]; then
  if [ -d "${INPUT}/nix/store" ]; then
    STORE_DIR="${INPUT}/nix/store"
  else
    STORE_DIR="$INPUT"
  fi
elif [ -f "$INPUT" ]; then
  mkdir -p "$CLOSURE_ROOT"
  case "$INPUT" in
    *.tar.zst|*.tzst)
      command -v zstd >/dev/null 2>&1 || die "zstd is required to unpack $INPUT"
      zstd -dc "$INPUT" | tar -xf - -C "$CLOSURE_ROOT"
      ;;
    *.tar.xz|*.txz)   tar -xJf "$INPUT" -C "$CLOSURE_ROOT" ;;
    *.tar.gz|*.tgz)   tar -xzf "$INPUT" -C "$CLOSURE_ROOT" ;;
    *.tar.bz2|*.tbz2) tar -xjf "$INPUT" -C "$CLOSURE_ROOT" ;;
    *.tar)            tar -xf  "$INPUT" -C "$CLOSURE_ROOT" ;;
    *)                tar -xf  "$INPUT" -C "$CLOSURE_ROOT" ;;
  esac
  if [ -d "${CLOSURE_ROOT}/nix/store" ]; then
    STORE_DIR="${CLOSURE_ROOT}/nix/store"
  else
    STORE_DIR="$CLOSURE_ROOT"
  fi
else
  die "unsupported input type: $INPUT"
fi

STORE_ENTRIES=()
while IFS= read -r -d '' d; do
  STORE_ENTRIES+=("$d")
done < <(find "$STORE_DIR" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

[ "${#STORE_ENTRIES[@]}" -gt 0 ] || die "no store directories found in $STORE_DIR"

# --- Step 2: Identify the primary store path ------------------------------
PRIMARY_DIR=""
SEARCH_PAT="${MAIN_STORE:-$PKG_NAME}"

for d in "${STORE_ENTRIES[@]}"; do
  base="$(basename "$d")"
  stripped="${base#*-}"
  case "$stripped" in
    "${SEARCH_PAT}"|"${SEARCH_PAT}"-*)
      if [ -z "$PRIMARY_DIR" ] || { [ -d "$d/bin" ] && [ ! -d "$PRIMARY_DIR/bin" ]; }; then
        PRIMARY_DIR="$d"
      fi
      ;;
  esac
done

if [ -z "$PRIMARY_DIR" ]; then
  for d in "${STORE_ENTRIES[@]}"; do
    base="$(basename "$d")"
    case "$base" in
      *"${SEARCH_PAT}"*)
        if [ -z "$PRIMARY_DIR" ] || { [ -d "$d/bin" ] && [ ! -d "$PRIMARY_DIR/bin" ]; }; then
          PRIMARY_DIR="$d"
        fi
        ;;
    esac
  done
fi

if [ -z "$PRIMARY_DIR" ] && [ "${#STORE_ENTRIES[@]}" -eq 1 ]; then
  PRIMARY_DIR="${STORE_ENTRIES[0]}"
fi

if [ -z "$PRIMARY_DIR" ]; then die "could not identify primary store path matching '${SEARCH_PAT}'; pass --main <substring>"; fi
echo "monarchy-nix2txz: primary store path: $(basename "$PRIMARY_DIR") (${#STORE_ENTRIES[@]} closure path(s))"

# --- Step 3: Stage package root -------------------------------------------
PKGROOT="${WORK}/pkgroot"
STAGE_PREFIX="${PKGROOT}/${PREFIX_REL}"
mkdir -p "${PKGROOT}/install" "${PKGROOT}/usr/bin" \
         "${STAGE_PREFIX}/bin" "${STAGE_PREFIX}/lib"

copy_tree_writable() {
  local src="$1" dst="$2"
  [ -d "$src" ] || return 0
  mkdir -p "$dst"
  cp -a "${src}/." "$dst/"
  chmod -R u+w "$dst" 2>/dev/null || true
}

copy_tree_writable "${PRIMARY_DIR}/bin"     "${STAGE_PREFIX}/bin"
copy_tree_writable "${PRIMARY_DIR}/libexec" "${STAGE_PREFIX}/libexec"
copy_tree_writable "${PRIMARY_DIR}/share"   "${STAGE_PREFIX}/share"
copy_tree_writable "${PRIMARY_DIR}/etc"     "${STAGE_PREFIX}/etc"

# Record primary bin names so /usr/bin only exposes primary entrypoints unless --keep-all-bins
PRIMARY_BINS=()
if [ -d "${STAGE_PREFIX}/bin" ]; then
  while IFS= read -r -d '' pb; do
    PRIMARY_BINS+=("$(basename "$pb")")
  done < <(find "${STAGE_PREFIX}/bin" -maxdepth 1 \( -type f -o -type l \) -print0 | sort -z)
fi

if [ "$KEEP_ALL_BINS" = "yes" ]; then
  for d in "${STORE_ENTRIES[@]}"; do
    [ "$d" = "$PRIMARY_DIR" ] && continue
    copy_tree_writable "${d}/bin" "${STAGE_PREFIX}/bin"
  done
else
  # Auto-stage secondary closure binaries directly referenced by primary wrapper scripts
  # (e.g. demod-mixer invoking /nix/store/...-demod-ui-dcf-.../bin/demod-ui).
  # They stay internal under <prefix>/bin and are not exposed in /usr/bin to avoid collisions.
  if [ -d "${STAGE_PREFIX}/bin" ]; then
    while IFS= read -r -d '' sb; do
      if [ ! -f "$sb" ] || file -b "$sb" | grep -q '^ELF'; then continue; fi
      while IFS= read -r ref; do
        [ -n "$ref" ] || continue
        ref_store="${ref#/nix/store/}"
        ref_entry="${ref_store%%/bin/*}"
        ref_prog="${ref_store#*/bin/}"
        case "$ref_prog" in
          ""|*/*) continue ;;
        esac
        if [ -e "${STORE_DIR}/${ref_entry}/bin/${ref_prog}" ] && [ ! -e "${STAGE_PREFIX}/bin/${ref_prog}" ]; then
          cp -a "${STORE_DIR}/${ref_entry}/bin/${ref_prog}" "${STAGE_PREFIX}/bin/${ref_prog}"
          chmod u+w "${STAGE_PREFIX}/bin/${ref_prog}" 2>/dev/null || true
        fi
      done < <(grep -aoE '/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+/bin/[A-Za-z0-9._+-]+' "$sb" 2>/dev/null | sort -u || true)
    done < <(find "${STAGE_PREFIX}/bin" -maxdepth 1 -type f -print0)
  fi
fi

if [ "$PRUNE_DEV" = "yes" ]; then
  rm -rf \
    "${STAGE_PREFIX}/share/doc" \
    "${STAGE_PREFIX}/share/man" \
    "${STAGE_PREFIX}/share/info" \
    "${STAGE_PREFIX}/share/gtk-doc" \
    "${STAGE_PREFIX}/include"
fi

is_libc_store_dir() {
  local base
  base="$(basename "$1")"
  case "$base" in
    *-glibc-*|*-musl-*) return 0 ;;
    *) return 1 ;;
  esac
}

BUNDLED_INTERP=""
for d in "${STORE_ENTRIES[@]}"; do
  if [ "$SYSTEM_INTERP" = "yes" ] && is_libc_store_dir "$d"; then
    continue
  fi
  for libdir in "${d}/lib" "${d}/lib64" "${d}"/*-linux-*/lib "${d}"/*-linux-*/lib64; do
    [ -d "$libdir" ] || continue
    while IFS= read -r -d '' f; do
      bn="$(basename "$f")"
      case "$bn" in
        *.a|*.la|*.o|*.pc) continue ;;
      esac
      case "$bn" in
        *.so|*.so.*) ;;
        *) continue ;;
      esac
      if [ -f "$f" ] && [ ! -L "$f" ]; then
        if ! file -b "$f" | grep -q '^ELF'; then
          continue
        fi
      fi
      if [ -n "$EXCLUDE_LIBS_DIR" ] && [ -e "${EXCLUDE_LIBS_DIR}/${bn}" ]; then
        continue
      fi
      if [ ! -e "${STAGE_PREFIX}/lib/${bn}" ] && [ ! -L "${STAGE_PREFIX}/lib/${bn}" ]; then
        cp -a "$f" "${STAGE_PREFIX}/lib/${bn}"
        if [ -f "${STAGE_PREFIX}/lib/${bn}" ] && [ ! -L "${STAGE_PREFIX}/lib/${bn}" ]; then
          chmod u+w "${STAGE_PREFIX}/lib/${bn}" 2>/dev/null || true
        fi
      fi
      case "$bn" in
        ld-linux*.so.*|ld-musl-*.so.*)
          if [ -z "$BUNDLED_INTERP" ]; then
            BUNDLED_INTERP="$bn"
          fi
          ;;
      esac
    done < <(find "$libdir" -maxdepth 1 \( -type f -o -type l \) -print0)

    for plugdir in spa-0.2 pipewire-0.3 jack lua security; do
      if [ -d "${libdir}/${plugdir}" ]; then
        copy_tree_writable "${libdir}/${plugdir}" "${STAGE_PREFIX}/lib/${plugdir}"
      fi
    done
    if [ -x "${d}/sbin/unix_chkpwd" ] && [ ! -e "${STAGE_PREFIX}/bin/unix_chkpwd" ]; then
      cp -a "${d}/sbin/unix_chkpwd" "${STAGE_PREFIX}/bin/unix_chkpwd"
      chmod u+w "${STAGE_PREFIX}/bin/unix_chkpwd" 2>/dev/null || true
    fi
  done
done

# Fix symlinks inside STAGE_PREFIX/lib that pointed into /nix/store
while IFS= read -r -d '' lnk; do
  tgt="$(readlink "$lnk")"
  case "$tgt" in
    /nix/store/*)
      tbase="$(basename "$tgt")"
      if [ -e "${STAGE_PREFIX}/lib/${tbase}" ] || [ -L "${STAGE_PREFIX}/lib/${tbase}" ]; then
        ln -sf "$tbase" "$lnk"
      else
        rm -f "$lnk"
      fi
      ;;
  esac
done < <(find "${STAGE_PREFIX}/lib" -type l -print0)

rmdir "${STAGE_PREFIX}/libexec" 2>/dev/null || true
rmdir "${STAGE_PREFIX}/share"   2>/dev/null || true
rmdir "${STAGE_PREFIX}/etc"     2>/dev/null || true

# --- Step 4: Detect and validate ELF architecture -------------------------
detect_elf_arch() {
  local elf="$1" mach
  mach="$(readelf -h "$elf" 2>/dev/null | awk -F: '/^[[:space:]]*Machine:/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit }')"
  case "$mach" in
    "RISC-V")                        echo "riscv64" ;;
    "Advanced Micro Devices X86-64") echo "x86_64" ;;
    "AArch64")                       echo "aarch64" ;;
    "Intel 80386")                   echo "i586" ;;
    *)                               echo "unknown:${mach}" ;;
  esac
}

DETECTED_ARCH=""
ELF_FILES=()
while IFS= read -r -d '' f; do
  if file -b "$f" | grep -q '^ELF'; then
    ELF_FILES+=("$f")
    a="$(detect_elf_arch "$f")"
    case "$a" in
      unknown:*) die "unsupported ELF machine (${a#unknown:}) in ${f#"$PKGROOT/"}" ;;
    esac
    if [ -z "$DETECTED_ARCH" ]; then
      DETECTED_ARCH="$a"
    elif [ "$DETECTED_ARCH" != "$a" ]; then
      die "mixed ELF architectures in closure: saw both '${DETECTED_ARCH}' and '${a}' (at ${f#"$PKGROOT/"})"
    fi
  fi
done < <(find "$STAGE_PREFIX" -type f -print0)

if [ -z "$DETECTED_ARCH" ]; then
  DETECTED_ARCH="noarch"
fi

if [ -n "$PKG_ARCH" ] && [ "$PKG_ARCH" != "$DETECTED_ARCH" ]; then
  die "architecture mismatch: --arch is '${PKG_ARCH}' but ELF binaries are '${DETECTED_ARCH}'"
fi
FINAL_ARCH="$DETECTED_ARCH"
echo "monarchy-nix2txz: detected arch: ${FINAL_ARCH} (${#ELF_FILES[@]} ELF file(s))"

# --- Step 5: Pick target PT_INTERP and strip tool -------------------------
TARGET_INTERP=""
if [ -n "$SHARED_RUNTIME" ]; then
  case "$FINAL_ARCH" in
    riscv64) TARGET_INTERP="${SHARED_RUNTIME}/lib/ld-linux-riscv64-lp64d.so.1" ;;
    x86_64)  TARGET_INTERP="${SHARED_RUNTIME}/lib/ld-linux-x86-64.so.2" ;;
    aarch64) TARGET_INTERP="${SHARED_RUNTIME}/lib/ld-linux-aarch64.so.1" ;;
  esac
elif [ "$SYSTEM_INTERP" = "yes" ]; then
  case "$FINAL_ARCH" in
    riscv64) TARGET_INTERP="/lib/ld-linux-riscv64-lp64d.so.1" ;;
    x86_64)  TARGET_INTERP="/lib64/ld-linux-x86-64.so.2" ;;
    aarch64) TARGET_INTERP="/lib/ld-linux-aarch64.so.1" ;;
  esac
elif [ -n "$BUNDLED_INTERP" ]; then
  TARGET_INTERP="${PREFIX}/lib/${BUNDLED_INTERP}"
fi

STRIP_BIN=""
if [ "$STRIP_BINARIES" = "yes" ]; then
  case "$FINAL_ARCH" in
    riscv64)
      command -v riscv64-linux-gnu-strip >/dev/null 2>&1 && STRIP_BIN="riscv64-linux-gnu-strip"
      ;;
    aarch64)
      command -v aarch64-linux-gnu-strip >/dev/null 2>&1 && STRIP_BIN="aarch64-linux-gnu-strip"
      ;;
    x86_64)
      if [ "$(uname -m)" = "x86_64" ] && command -v strip >/dev/null 2>&1; then
        STRIP_BIN="strip"
      fi
      ;;
  esac
fi

# --- Step 6: Relocate ELF binaries with patchelf --------------------------
for f in "${ELF_FILES[@]}"; do
  bn="$(basename "$f")"
  rel="${f#"$STAGE_PREFIX/"}"

  is_ldso="no"
  case "$bn" in
    ld-linux*.so.*|ld-musl-*.so.*) is_ldso="yes" ;;
  esac

  has_interp="no"
  if readelf -l "$f" 2>/dev/null | grep -q 'Requesting program interpreter:'; then
    has_interp="yes"
  fi

  has_dynamic="no"
  if readelf -l "$f" 2>/dev/null | grep -q '^[[:space:]]*DYNAMIC[[:space:]]'; then
    has_dynamic="yes"
  fi

  if [ -n "$STRIP_BIN" ]; then
    "$STRIP_BIN" --strip-debug "$f" 2>/dev/null || true
  fi

  if [ "$has_interp" = "yes" ] && [ "$is_ldso" = "no" ]; then
    [ -n "$TARGET_INTERP" ] || die "ELF ${rel} needs an interpreter, but no ld-linux was bundled (pass --system-interp or --shared-runtime)"
    "$PATCHELF_BIN" --set-interpreter "$TARGET_INTERP" "$f"
  fi

  if [ "$has_dynamic" = "yes" ] && [ "$is_ldso" = "no" ]; then
    rpath=""
    case "$rel" in
      bin/*|libexec/*) rpath="\$ORIGIN/../lib" ;;
      lib/*/*/*)       rpath="\$ORIGIN/../.." ;;
      lib/*/*)         rpath="\$ORIGIN/.." ;;
      lib/*)           rpath="\$ORIGIN" ;;
      *)               rpath="${PREFIX}/lib" ;;
    esac
    if [ -n "$SHARED_RUNTIME" ]; then
      rpath="${rpath}:${SHARED_RUNTIME}/lib"
    fi
    "$PATCHELF_BIN" --set-rpath "$rpath" "$f"
  fi
done

# --- Step 7: Rewrite script shebangs and /nix/store paths -----------------
rewrite_text_file() {
  local f="$1"
  if [ "$REWRITER" = "perl" ]; then
    PREFIX_ENV="$PREFIX" perl -0777 -i -pe '
      my $p = $ENV{PREFIX_ENV};
      s{\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/sh\b}{#!/bin/sh};
      s{\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/bash\b}{#!/usr/bin/env bash};
      s{\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/env\b}{#!/usr/bin/env};
      s{\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/([^\s]+)}{#!/usr/bin/env $1};
      s{/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+}{$p}g;
    ' "$f"
  else
    python3 - "$f" "$PREFIX" <<'PYEOF'
import re, sys
path, prefix = sys.argv[1], sys.argv[2]
with open(path, "rb") as fh:
    data = fh.read()
text = data.decode("utf-8", errors="surrogateescape")
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/sh\b", "#!/bin/sh", text)
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/bash\b", "#!/usr/bin/env bash", text)
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/env\b", "#!/usr/bin/env", text)
text = re.sub(r"\A#!/nix/store/[0-9a-z]{32}-[^/\s]+/bin/([^\s]+)", r"#!/usr/bin/env \1", text)
text = re.sub(r"/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+", prefix, text)
with open(path, "wb") as fh:
    fh.write(text.encode("utf-8", errors="surrogateescape"))
PYEOF
  fi
}

# Binary-safe exact-length /nix/store/<hash>-<name> replacement for ELF .rodata:
# replaces /nix/store/<32-char>-<name> (len L >= 44) with <PREFIX> + "/"*(L-len(PREFIX)).
# Exact byte length preserves C NUL strings, glibc ld.so system_dirs_len, and Rust/Go slices.
scrub_elf_store_strings() {
  local f="$1"
  if [ "$REWRITER" = "perl" ]; then
    PREFIX_ENV="$PREFIX" perl -0777 -i -pe '
      my $p = $ENV{PREFIX_ENV};
      s{/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+}{
        my $m = $&;
        my $diff = length($m) - length($p);
        if ($diff >= 0) { $p . ("/" x $diff) } else { $m }
      }ge;
      s{/run/wrappers/bin/}{/usr//////////bin/}g;
    ' "$f"
  else
    python3 - "$f" "$PREFIX" <<'PYEOF'
import re, sys
path, prefix = sys.argv[1], sys.argv[2].encode("ascii")
with open(path, "rb") as fh:
    data = fh.read()
def repl(m):
    orig = m.group(0)
    diff = len(orig) - len(prefix)
    return prefix + (b"/" * diff) if diff >= 0 else orig
out = re.sub(rb"/nix/store/[0-9a-z]{32}-[A-Za-z0-9._+-]+", repl, data)
out = out.replace(b"/run/wrappers/bin/", b"/usr//////////bin/")
if out != data:
    with open(path, "wb") as fh:
        fh.write(out)
PYEOF
  fi
}

while IFS= read -r -d '' f; do
  if file -b "$f" | grep -q '^ELF'; then
    if grep -aqE '/nix/store|/run/wrappers/bin/' "$f"; then
      scrub_elf_store_strings "$f"
    fi
  else
    if grep -aq '/nix/store' "$f"; then
      rewrite_text_file "$f"
    fi
  fi
done < <(find "$STAGE_PREFIX" -type f -print0)

# --- Step 8: Wire /usr/bin wrappers or symlinks + install/doinst.sh -------
DOINST="${PKGROOT}/install/doinst.sh"
HAS_DOINST="no"

NEED_ENV_WRAPPER="no"
ENV_LINES=()
if [ -d "${STAGE_PREFIX}/lib/spa-0.2" ]; then
  NEED_ENV_WRAPPER="yes"
  ENV_LINES+=("export SPA_PLUGIN_DIR=\"\${SPA_PLUGIN_DIR:-${PREFIX}/lib/spa-0.2}\"")
fi
if [ -d "${STAGE_PREFIX}/lib/pipewire-0.3" ]; then
  NEED_ENV_WRAPPER="yes"
  ENV_LINES+=("export PIPEWIRE_MODULE_DIR=\"\${PIPEWIRE_MODULE_DIR:-${PREFIX}/lib/pipewire-0.3}\"")
fi
if [ -d "${STAGE_PREFIX}/lib/jack" ]; then
  NEED_ENV_WRAPPER="yes"
  ENV_LINES+=("export JACK_DRIVER_DIR=\"\${JACK_DRIVER_DIR:-${PREFIX}/lib/jack}\"")
fi
if [ -f "${STAGE_PREFIX}/share/alsa/alsa.conf" ]; then
  NEED_ENV_WRAPPER="yes"
  ENV_LINES+=("export ALSA_CONFIG_DIR=\"\${ALSA_CONFIG_DIR:-${PREFIX}/share/alsa}\"")
  ENV_LINES+=("export ALSA_CONFIG_PATH=\"\${ALSA_CONFIG_PATH:-${PREFIX}/share/alsa/alsa.conf}\"")
fi
if [ -d "${STAGE_PREFIX}/lib/gconv" ]; then
  NEED_ENV_WRAPPER="yes"
  ENV_LINES+=("export GCONV_PATH=\"\${GCONV_PATH:-${PREFIX}/lib/gconv}\"")
fi
if [ -d "${STAGE_PREFIX}/share/lua" ]; then
  lua_paths=""
  for luaver in "${STAGE_PREFIX}"/share/lua/*; do
    [ -d "$luaver" ] || continue
    v="$(basename "$luaver")"
    lua_paths="${lua_paths}${PREFIX}/share/lua/${v}/?.lua;${PREFIX}/share/lua/${v}/?/init.lua;"
  done
  if [ -n "$lua_paths" ]; then
    NEED_ENV_WRAPPER="yes"
    ENV_LINES+=("export LUA_PATH=\"${lua_paths}\${LUA_PATH:-;}\"")
  fi
fi
if [ -d "${STAGE_PREFIX}/lib/lua" ]; then
  lua_cpaths=""
  for luaver in "${STAGE_PREFIX}"/lib/lua/*; do
    [ -d "$luaver" ] || continue
    v="$(basename "$luaver")"
    lua_cpaths="${lua_cpaths}${PREFIX}/lib/lua/${v}/?.so;"
  done
  if [ -n "$lua_cpaths" ]; then
    NEED_ENV_WRAPPER="yes"
    ENV_LINES+=("export LUA_CPATH=\"${lua_cpaths}\${LUA_CPATH:-;}\"")
  fi
fi

is_exposed_bin() {
  local name="$1" pb
  if [ "$KEEP_ALL_BINS" = "yes" ]; then
    return 0
  fi
  for pb in "${PRIMARY_BINS[@]}"; do
    if [ "$pb" = "$name" ]; then
      return 0
    fi
  done
  return 1
}

if [ -d "${STAGE_PREFIX}/bin" ]; then
  while IFS= read -r -d '' b; do
    bn="$(basename "$b")"
    is_exposed_bin "$bn" || continue
    if [ "$NEED_ENV_WRAPPER" = "yes" ]; then
      {
        echo "#!/bin/sh"
        echo "# Wrapper generated by monarchy-nix2txz.sh for ${PKG_NAME}"
        for line in "${ENV_LINES[@]}"; do
          echo "$line"
        done
        echo "exec \"${PREFIX}/bin/${bn}\" \"\$@\""
      } > "${PKGROOT}/usr/bin/${bn}"
      chmod 0755 "${PKGROOT}/usr/bin/${bn}"
    else
      echo "( cd usr/bin ; rm -rf ${bn} ; ln -sf ../../${PREFIX_REL}/bin/${bn} ${bn} )" >> "$DOINST"
      HAS_DOINST="yes"
    fi
  done < <(find "${STAGE_PREFIX}/bin" -maxdepth 1 \( -type f -o -type l \) -print0 | sort -z)
fi

if [ "$HAS_DOINST" = "yes" ]; then
  chmod 0755 "$DOINST"
fi
if [ -z "$(find "${PKGROOT}/usr/bin" -mindepth 1 -maxdepth 1 2>/dev/null)" ] && [ "$HAS_DOINST" = "no" ]; then
  rmdir "${PKGROOT}/usr/bin" 2>/dev/null || true
fi

# --- Step 9: Generate Slackware install/slack-desc ------------------------
if [ -z "$DESC_SUMMARY" ]; then
  DESC_SUMMARY="relocated Nix package for MonarchyOS"
fi
HEAD_LINE="${PKG_NAME} (${DESC_SUMMARY})"
if [ "${#HEAD_LINE}" -gt 70 ]; then
  HEAD_LINE="${HEAD_LINE:0:70}"
fi
PREFIX_LINE="Installed under ${PREFIX} (${FINAL_ARCH})."
if [ "${#PREFIX_LINE}" -gt 70 ]; then
  PREFIX_LINE="${PREFIX_LINE:0:70}"
fi

{
  cat <<'EOF'
# HOW TO EDIT THIS FILE:
# The "handy ruler" below makes it easier to edit a package description.
# Line up the first '|' above the ':' following the base package name, and
# the '|' on the right side marks the last column you can put a character in.
# You must make exactly 11 lines for the formatting to be correct.  It's also
# customary to leave one space after the ':' except on otherwise blank lines.

EOF
  printf '%*s|-----handy-ruler------------------------------------------------------|\n' "${#PKG_NAME}" ""
  printf '%s: %s\n' "$PKG_NAME" "$HEAD_LINE"
  printf '%s:\n'    "$PKG_NAME"
  printf '%s: %s\n' "$PKG_NAME" "Converted from a Nix store closure with monarchy-nix2txz.sh."
  printf '%s: %s\n' "$PKG_NAME" "$PREFIX_LINE"
  printf '%s: %s\n' "$PKG_NAME" "Relocated with no Nix store runtime references."
  printf '%s:\n'    "$PKG_NAME"
  printf '%s:\n'    "$PKG_NAME"
  printf '%s:\n'    "$PKG_NAME"
  printf '%s:\n'    "$PKG_NAME"
  printf '%s:\n'    "$PKG_NAME"
  printf '%s:\n'    "$PKG_NAME"
} > "${PKGROOT}/install/slack-desc"

DESC_LINES="$(grep -c "^${PKG_NAME}:" "${PKGROOT}/install/slack-desc" || true)"
[ "$DESC_LINES" -eq 11 ] || die "internal error: slack-desc has ${DESC_LINES} lines (expected 11)"

# --- Step 10: HARD GATE -- scan every file for /nix/store -----------------
is_allowlisted() {
  local rel="$1" a
  for a in "${ALLOW_STORE_STRINGS[@]}"; do
    if [ "$a" = "$rel" ]; then
      return 0
    fi
  done
  return 1
}

GATE_FAIL=0
INSPECTED_FILES=0
while IFS= read -r -d '' f; do
  INSPECTED_FILES=$((INSPECTED_FILES + 1))
  rel="${f#"$PKGROOT/"}"
  if file -b "$f" | grep -q '^ELF'; then
    if readelf -l "$f" 2>/dev/null | grep -q 'program interpreter: /nix/store'; then
      echo "GATE FAIL: ${rel}: ELF PT_INTERP still points to /nix/store" >&2
      GATE_FAIL=1
    fi
    if readelf -d "$f" 2>/dev/null | grep -E 'NEEDED|RPATH|RUNPATH' | grep -q '/nix/store'; then
      echo "GATE FAIL: ${rel}: ELF dynamic section still references /nix/store" >&2
      GATE_FAIL=1
    fi
  else
    if head -c 2 "$f" 2>/dev/null | grep -q '^#!' && head -n 1 "$f" | grep -q '/nix/store'; then
      echo "GATE FAIL: ${rel}: script shebang still points to /nix/store" >&2
      GATE_FAIL=1
    fi
  fi
  if grep -aq '/nix/store' "$f"; then
    if is_allowlisted "$rel"; then
      warn "allow-listed /nix/store string in ${rel}"
    else
      echo "GATE FAIL: ${rel}: contains literal /nix/store reference" >&2
      GATE_FAIL=1
    fi
  fi
done < <(find "$PKGROOT" -type f -print0)

while IFS= read -r -d '' lnk; do
  rel="${lnk#"$PKGROOT/"}"
  tgt="$(readlink "$lnk")"
  case "$tgt" in
    */nix/store/*)
      echo "GATE FAIL: ${rel}: symlink points to ${tgt}" >&2
      GATE_FAIL=1
      ;;
  esac
done < <(find "$PKGROOT" -type l -print0)

if [ "$GATE_FAIL" -ne 0 ]; then
  die "refusing to package ${PKG_NAME}: /nix/store gate failed (see errors above)"
fi
echo "monarchy-nix2txz: /nix/store gate PASSED (${INSPECTED_FILES} file(s), ${#ELF_FILES[@]} ELF(s), 0 leaks)"

# --- Step 11: Pack Slackware .txz -----------------------------------------
TXZ_NAME="${PKG_NAME}-${PKG_VERSION}-${FINAL_ARCH}-${PKG_BUILD}${PKG_TAG}.txz"
if [ -z "$OUTPUT" ]; then
  mkdir -p "$OUTPUT_DIR"
  OUTPUT="${OUTPUT_DIR%/}/${TXZ_NAME}"
else
  mkdir -p "$(dirname "$OUTPUT")"
fi
OUTPUT_ABS="$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")"

if [ "$USE_MAKEPKG" = "yes" ] && [ -x /sbin/makepkg ]; then
  ( cd "$PKGROOT" && /sbin/makepkg -l y -c n "$OUTPUT_ABS" )
else
  tar -C "$PKGROOT" --owner=0 --group=0 --numeric-owner --sort=name \
    -cJf "$OUTPUT_ABS" .
fi

BYTES="$(wc -c < "$OUTPUT_ABS")"
echo "monarchy-nix2txz: wrote ${OUTPUT_ABS} (${BYTES} bytes)"

# --- Step 12: optional detached signature ----------------------------------
if [ "$SIGN" = "yes" ]; then
  "$(dirname "${BASH_SOURCE[0]}")/monarchy-sign.sh" package "$OUTPUT_ABS"
fi
