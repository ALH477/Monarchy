#!/usr/bin/env bash
# monarchy-sb-verify.sh — SlackBuild integrity and security audit helper.
#
# Usage: monarchy-sb-verify.sh SLACKBUILD_DIR [SLACKBUILD_DIR ...]
#
# For each SlackBuild directory:
#   1. Reads the .info file (parsed, never executed) and checks MD5SUM /
#      MD5SUM_x86_64, plus SHA256SUM / SHA256SUM_x86_64 when present, against
#      the downloaded source archives in that directory.
#   2. Verifies detached GPG signatures (*.asc, *.sig) found next to the
#      sources, if any.
#   3. Flags risky patterns in the *.SlackBuild script: missing "set -e",
#      unquoted $TMP / $PKG expansions, unsafe "rm -rf", and network fetches
#      (curl / wget) inside the build.
#
# Exit status: 0 = no failures (warnings allowed), 1 = at least one FAIL,
# 2 = usage error.

set -euo pipefail

fails=0
warns=0

pass() { printf '  [PASS] %s\n' "$*"; }
info() { printf '  [INFO] %s\n' "$*"; }
warn() { printf '  [WARN] %s\n' "$*"; warns=$((warns + 1)); }
fail() { printf '  [FAIL] %s\n' "$*"; fails=$((fails + 1)); }

usage() {
    echo "Usage: $0 SLACKBUILD_DIR [SLACKBUILD_DIR ...]" >&2
}

# Print the value of KEY from a .info file, with surrounding quotes removed.
info_value() {
    local file="$1" key="$2" line
    line=$(grep -E "^[[:space:]]*${key}=" "$file" | tail -n 1 || true)
    [ -n "$line" ] || return 0
    line="${line#*=}"
    line="${line%$'\r'}"
    case "$line" in
        \"*\") line="${line#\"}"; line="${line%\"}" ;;
        \'*\') line="${line#\'}"; line="${line%\'}" ;;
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

[ $# -ge 1 ] || { usage; exit 2; }
case "$1" in -h|--help) usage; exit 0 ;; esac

for d in "$@"; do
    audit_dir "${d%/}"
    echo
done

echo "Result: $fails failure(s), $warns warning(s)."
[ "$fails" -eq 0 ] || exit 1
exit 0
