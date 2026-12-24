#!/usr/bin/env bash
# monarchy-sb-verify.sh — SlackBuild integrity and security audit helper.
#
# Usage: monarchy-sb-verify.sh [--require-arca] [--arca <path>] SLACKBUILD_DIR [SLACKBUILD_DIR ...]
#
# For each SlackBuild directory:
#   1. Reads the .info file (parsed, never executed) and checks MD5SUM /
#      MD5SUM_x86_64, plus SHA256SUM / SHA256SUM_x86_64 when present, against
#      the downloaded source archives in that directory.
#   2. Verifies detached GPG signatures (*.asc, *.sig) found next to the
#      sources, if any.
#   3. When exsecutor-arca is available (or --require-arca is passed), inspects
#      any downloaded .tar* / .tgz / .txz source archives with exsecutor-arca
#      to catch hostile tar headers before extraction.
#   4. Flags risky patterns in the *.SlackBuild script: missing "set -e",
#      unquoted $TMP / $PKG expansions, unsafe "rm -rf", and network fetches
#      (curl / wget) inside the build.
#
# Exit status: 0 = no failures (warnings allowed), 1 = at least one FAIL,
# 2 = usage error.

set -euo pipefail

fails=0
warns=0
REQUIRE_ARCA=0
ARCA_BIN=""
ARCA_NOTE_SHOWN=0

pass() { printf '  [PASS] %s\n' "$*"; }
info() { printf '  [INFO] %s\n' "$*"; }
warn() { printf '  [WARN] %s\n' "$*"; warns=$((warns + 1)); }
fail() { printf '  [FAIL] %s\n' "$*"; fails=$((fails + 1)); }

usage() {
    echo "Usage: $0 [--require-arca] [--arca <path>] SLACKBUILD_DIR [SLACKBUILD_DIR ...]" >&2
}

# Print the value of KEY from a .info file, with surrounding quotes removed.
info_value() {
    local file="$1" key="$2" line
    line=$(grep -E "^[[:space:]]*${key}=" "$file" | tail -n 1 || true)
    [ -n "$line" ] || return 0
    line="${line#*=}"
    line="${line%$'\r'}"
    case "$line" in
        \"*) line="${line#\"}"; line="${line%\"}" ;;
        \'*) line="${line#\'}"; line="${line%\'}" ;;
    esac
    printf '%s' "$line"
}

# Locate a downloaded archive by file name in the SlackBuild dir.
find_source() {
    local dir="$1" name="$2"
    if [ -f "$dir/$name" ]; then
        printf '%s' "$dir/$name"
    elif [ -f "$dir/sources/$name" ]; then
        printf '%s' "$dir/sources/$name"
    fi
}

check_sum() {
    local algo="$1" file="$2" expected="$3" actual
    case "$algo" in
        md5)    actual=$(md5sum "$file" | cut -d' ' -f1) ;;
        sha256) actual=$(sha256sum "$file" | cut -d' ' -f1) ;;
    esac
    expected=$(printf '%s' "$expected" | tr 'A-F' 'a-f')
    if [ "$actual" = "$expected" ]; then
        pass "$algo OK: $(basename "$file")"
    else
        fail "$algo MISMATCH: $(basename "$file") expected $expected got $actual"
    fi
}

check_signature() {
    local src="$1" sig="" s out
    for s in "$src.asc" "$src.sig"; do
        if [ -f "$s" ]; then sig="$s"; break; fi
    done
    [ -n "$sig" ] || return 0
    if ! command -v gpg >/dev/null 2>&1; then
        warn "signature $(basename "$sig") present but gpg is not installed"
        return 0
    fi
    if out=$(gpg --batch --verify "$sig" "$src" 2>&1); then
        pass "GPG signature valid: $(basename "$sig")"
    elif printf '%s' "$out" | grep -q 'BAD signature'; then
        fail "GPG BAD signature: $(basename "$sig")"
    else
        warn "GPG signature could not be verified (signing key missing?): $(basename "$sig")"
    fi
}

is_tar_archive() {
    local lower
    lower=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$lower" in
        *.tar|*.tar.gz|*.tgz|*.tar.xz|*.txz|*.tar.bz2|*.tbz2|*.tbz|*.tar.zst|*.tzst)
            return 0 ;;
        *)
            return 1 ;;
    esac
}

check_arca() {
    local src="$1"
    is_tar_archive "$src" || return 0

    local bin="$ARCA_BIN"
    if [ -z "$bin" ]; then
        bin=$(command -v exsecutor-arca 2>/dev/null || true)
    fi

    if [ -z "$bin" ]; then
        if [ "$REQUIRE_ARCA" -eq 1 ]; then
            fail "arca required but exsecutor-arca is not installed: $(basename "$src")"
        elif [ "$ARCA_NOTE_SHOWN" -eq 0 ]; then
            info "exsecutor-arca not installed; skipping tar-header audit (pass --require-arca to enforce)"
            ARCA_NOTE_SHOWN=1
        fi
        return 0
    fi

    if [ ! -x "$bin" ]; then
        fail "exsecutor-arca binary not executable: $bin"
        return 0
    fi

    local lower tmpdir tar_path out rc verdict
    lower=$(printf '%s' "$src" | tr '[:upper:]' '[:lower:]')
    tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/monarchy-sb-arca.XXXXXX")
    tar_path="$tmpdir/archive.tar"

    case "$lower" in
        *.tar)
            tar_path="$src"
            ;;
        *.tar.gz|*.tgz)
            if ! command -v gzip >/dev/null 2>&1 || ! gzip -dc -- "$src" > "$tar_path"; then
                rm -rf "$tmpdir"
                fail "arca: failed to decompress $(basename "$src") with gzip"
                return 0
            fi
            ;;
        *.tar.xz|*.txz)
            if ! command -v xz >/dev/null 2>&1 || ! xz -dc -- "$src" > "$tar_path"; then
                rm -rf "$tmpdir"
                fail "arca: failed to decompress $(basename "$src") with xz"
                return 0
            fi
            ;;
        *.tar.bz2|*.tbz2|*.tbz)
            if ! command -v bzip2 >/dev/null 2>&1 || ! bzip2 -dc -- "$src" > "$tar_path"; then
                rm -rf "$tmpdir"
                fail "arca: failed to decompress $(basename "$src") with bzip2"
                return 0
            fi
            ;;
        *.tar.zst|*.tzst)
            if ! command -v zstd >/dev/null 2>&1 || ! zstd -dc -- "$src" > "$tar_path"; then
                rm -rf "$tmpdir"
                fail "arca: failed to decompress $(basename "$src") with zstd"
                return 0
            fi
            ;;
    esac

    rc=0
    out=$("$bin" < "$tar_path" 2>&1) || rc=$?
    rm -rf "$tmpdir"
    verdict=$(printf '%s\n' "$out" | tail -n 1)

    if [ "$rc" -eq 0 ] && [ "$verdict" = "ADMIT" ]; then
        pass "arca ADMIT: $(basename "$src")"
    else
        fail "arca REFUSE: $(basename "$src") (${verdict:-exit $rc})"
    fi
}

# Verify one DOWNLOAD/MD5SUM pair (values may hold several whitespace-separated entries).
check_downloads() {
    local dir="$1" label="$2" downloads="$3" md5s="$4" sha256s="$5"
    [ -n "$downloads$md5s$sha256s" ] || return 0

    local -a urls=() sums=() shas=()
    read -r -a urls <<< "$downloads" || true
    read -r -a sums <<< "$md5s" || true
    read -r -a shas <<< "$sha256s" || true

    if [ -z "$md5s" ] && [ -z "$sha256s" ]; then
        warn "$label: no checksum recorded in .info"
        return 0
    fi
    if [ "${#urls[@]}" -eq 0 ]; then
        warn "$label: checksum present but DOWNLOAD is empty; cannot match a source file"
        return 0
    fi
    if [ "${#sums[@]}" -gt 0 ] && [ "${#sums[@]}" -ne "${#urls[@]}" ]; then
        fail "$label: ${#urls[@]} download(s) but ${#sums[@]} MD5 sum(s)"
        return 0
    fi
    if [ "${#shas[@]}" -gt 0 ] && [ "${#shas[@]}" -ne "${#urls[@]}" ]; then
        fail "$label: ${#urls[@]} download(s) but ${#shas[@]} SHA256 sum(s)"
        return 0
    fi

    local i name src
    for i in "${!urls[@]}"; do
        name="${urls[$i]##*/}"
        src=$(find_source "$dir" "$name")
        if [ -z "$src" ]; then
            warn "$label: source not downloaded: $name"
            continue
        fi
        if [ "${#sums[@]}" -gt 0 ]; then
            if [[ "${sums[$i]}" =~ ^[0-9a-fA-F]{32}$ ]]; then
                check_sum md5 "$src" "${sums[$i]}"
            else
                fail "$label: malformed MD5 for $name: '${sums[$i]}'"
            fi
        fi
        if [ "${#shas[@]}" -gt 0 ]; then
            if [[ "${shas[$i]}" =~ ^[0-9a-fA-F]{64}$ ]]; then
                check_sum sha256 "$src" "${shas[$i]}"
            else
                fail "$label: malformed SHA256 for $name: '${shas[$i]}'"
            fi
        fi
        check_signature "$src"
        check_arca "$src"
    done
}

# Print matching lines of a SlackBuild (grep -n format), ignoring full-line comments.
scan() {
    local sb="$1" regex="$2"
    grep -nE -e "$regex" "$sb" | grep -vE '^[0-9]+:[[:space:]]*#' || true
}

report_lines() {
    local level="$1" msg="$2" lines="$3" l
    [ -n "$lines" ] || return 0
    while IFS= read -r l; do
        "$level" "$msg (line ${l%%:*}):${l#*:}"
    done <<< "$lines"
}

audit_script() {
    local sb="$1" hits

    if grep -qE '^[[:space:]]*set[[:space:]]+-[a-zA-Z]*e' "$sb"; then
        pass "uses set -e"
    else
        warn "no 'set -e': failures mid-build may go unnoticed"
    fi

    # Unquoted $TMP / $PKG / ${TMP} / ${PKG}: expansion not preceded by a
    # double quote, '=', ':' or '-' (assignments and :- defaults are safe).
    hits=$(scan "$sb" '(^|[^=:"[:alnum:]_-])[$][{]?(TMP|PKG)[}]?')
    report_lines warn 'unquoted TMP/PKG expansion' "$hits"

    # rm -r/-rf targeting / or /*.
    hits=$(scan "$sb" 'rm[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*(/|/[*])([[:space:]]|$|;|&)')
    report_lines fail 'unsafe rm -rf on /' "$hits"

    # rm -rf with an unquoted variable.
    hits=$(scan "$sb" 'rm[[:space:]]+-[a-zA-Z]*[[:space:]]+[$][{]?(TMP|PKG|CWD|SRCDIR)[}]?[^[:space:]]*([[:space:]]|$|;|&)')
    report_lines warn 'rm -rf with unquoted variable' "$hits"

    # rm -rf "$PKG" / "$PKG/" — wipes the tree if the variable is empty or unset.
    hits=$(scan "$sb" 'rm[[:space:]]+-[a-zA-Z]*[[:space:]]+"[$][{]?(TMP|PKG)[}]?/?"([[:space:]]|$|;|&)')
    report_lines warn 'rm -rf on quoted PKG/TMP deletes the whole tree if the variable is empty' "$hits"

    hits=$(scan "$sb" '(^|[;&|(]|[[:space:]])(curl|wget)[[:space:]]')
    report_lines warn 'network fetch inside SlackBuild (sources should be downloaded beforehand)' "$hits"
}

audit_dir() {
    local dir="$1" infofile="" sb="" f
    echo "== $dir"
    if [ ! -d "$dir" ]; then
        fail "not a directory"
        return 0
    fi

    for f in "$dir"/*.info; do
        [ -f "$f" ] && { infofile="$f"; break; }
    done
    for f in "$dir"/*.SlackBuild; do
        [ -f "$f" ] && { sb="$f"; break; }
    done

    if [ -n "$infofile" ]; then
        info ".info: $(basename "$infofile")"
        check_downloads "$dir" "source" \
            "$(info_value "$infofile" DOWNLOAD)" \
            "$(info_value "$infofile" MD5SUM)" \
            "$(info_value "$infofile" SHA256SUM)"
        check_downloads "$dir" "x86_64 source" \
            "$(info_value "$infofile" DOWNLOAD_x86_64)" \
            "$(info_value "$infofile" MD5SUM_x86_64)" \
            "$(info_value "$infofile" SHA256SUM_x86_64)"
        if [ -z "$(info_value "$infofile" DOWNLOAD)$(info_value "$infofile" DOWNLOAD_x86_64)" ]; then
            info "no DOWNLOAD in .info (sources may be committed alongside the SlackBuild)"
        fi
    else
        warn "no .info file found"
    fi

    if [ -n "$sb" ]; then
        info "SlackBuild: $(basename "$sb")"
        audit_script "$sb"
    else
        fail "no *.SlackBuild found"
    fi
}

DIRS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --require-arca)
            REQUIRE_ARCA=1
            shift
            ;;
        --arca)
            if [ $# -lt 2 ]; then
                echo "monarchy-sb-verify: --arca requires a path" >&2
                usage
                exit 2
            fi
            ARCA_BIN="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            while [ $# -gt 0 ]; do
                DIRS+=("$1")
                shift
            done
            ;;
        -*)
            echo "monarchy-sb-verify: unknown option: $1" >&2
            usage
            exit 2
            ;;
        *)
            DIRS+=("$1")
            shift
            ;;
    esac
done

[ "${#DIRS[@]}" -ge 1 ] || { usage; exit 2; }

if [ "$REQUIRE_ARCA" -eq 1 ]; then
    resolved_arca="$ARCA_BIN"
    if [ -z "$resolved_arca" ]; then
        resolved_arca=$(command -v exsecutor-arca 2>/dev/null || true)
    fi
    if [ -z "$resolved_arca" ] || [ ! -x "$resolved_arca" ]; then
        fail "exsecutor-arca required (--require-arca) but not found or not executable"
    fi
fi

for d in "${DIRS[@]}"; do
    audit_dir "$d"
done

echo "---"
echo "Summary: $fails failure(s), $warns warning(s)"
[ "$fails" -eq 0 ]
