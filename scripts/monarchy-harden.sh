#!/usr/bin/env bash
# monarchy-harden.sh — audit or install the Monarchy security baseline.
#
# Usage:
#   monarchy-harden.sh --check   [--root DIR]
#   monarchy-harden.sh --dry-run [--root DIR]
#   monarchy-harden.sh --apply   [--root DIR]
#
# --check    Report whether each baseline file is installed with the expected
#            content and permissions. Exit 0 if fully compliant, 1 otherwise.
# --dry-run  Show what --apply would change, without writing anything.
# --apply    Install missing or changed files. Any existing file that would be
#            overwritten is first copied to
#            <root>/var/backups/monarchy/<timestamp>/. Idempotent: files that
#            already match are left untouched and not backed up.
#            Exception: admin-owned configuration (/etc/monarchy/firewall.conf)
#            is only installed when missing. If it exists and differs, it is
#            kept and the shipped version is written next to it as
#            firewall.conf.new (Slackware .new convention).
# --root DIR Target root (default: $MONARCHY_ROOT or /). Use a temp dir to test.
#
# The script never edits sshd_config, rc.local, or starts services; it prints
# the manual follow-up steps instead.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

MODE=""
ROOT="${MONARCHY_ROOT:-/}"

usage() {
    sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
    echo "monarchy-harden: $*" >&2
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --check|--dry-run|--apply)
            [ -z "$MODE" ] || die "choose only one of --check, --dry-run, --apply"
            MODE="${1#--}"
            ;;
        --root)
            [ $# -ge 2 ] || die "--root needs a directory"
            ROOT="$2"
            shift
            ;;
        --root=*) ROOT="${1#--root=}" ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see --help)" ;;
    esac
    shift
done

[ -n "$MODE" ] || { usage >&2; exit 2; }
[ -n "$ROOT" ] || die "--root must not be empty"
ROOT="${ROOT%/}"
[ -n "$ROOT" ] || ROOT="/"

if [ ! -d "$ROOT" ]; then
    if [ "$MODE" = "apply" ]; then
        mkdir -p "$ROOT"
    elif [ "$MODE" = "check" ]; then
        die "root directory does not exist: $ROOT"
    fi
    # --dry-run on a missing root simply reports every file as missing.
fi

# Baseline manifest: source path (relative to repo) | destination (relative to root) | mode |
# policy: enforce = keep the shipped content; keep = admin-owned, install only if missing
MANIFEST=(
    "etc/monarchy/firewall.conf|etc/monarchy/firewall.conf|644|keep"
    "etc/rc.d/rc.firewall|etc/rc.d/rc.firewall|755|enforce"
    "etc/sysctl.d/99-monarchy-security.conf|etc/sysctl.d/99-monarchy-security.conf|644|enforce"
    "etc/rc.d/rc.sysctl-monarchy|etc/rc.d/rc.sysctl-monarchy|755|enforce"
    "etc/ssh/sshd_config.d/99-monarchy.conf|etc/ssh/sshd_config.d/99-monarchy.conf|644|enforce"
    "etc/rc.d/rc.sshd-monarchy|etc/rc.d/rc.sshd-monarchy|755|enforce"
    "etc/doas.conf.example|etc/doas.conf.example|600|enforce"
    "etc/security/limits.d/99-monarchy-audio.conf|etc/security/limits.d/99-monarchy-audio.conf|644|enforce"
    "scripts/monarchy-judge-lib.sh|usr/libexec/monarchy/judge-lib.sh|755|enforce"
)

find_harden_judge() {
    local j="$1"
    if [ -n "${MONARCHY_JUDGE_DIR:-}" ] && [ -x "${MONARCHY_JUDGE_DIR}/${j}" ]; then
        printf '%s' "${MONARCHY_JUDGE_DIR}/${j}"; return 0
    fi
    if command -v "$j" >/dev/null 2>&1; then
        command -v "$j"; return 0
    fi
    for d in "$SRC_ROOT/tools/monarchy-judges/build" "$SRC_ROOT/tools/monarchy-fwcheck/build" "$SRC_ROOT/tools/monarchy-confcheck/build"; do
        if [ -x "$d/$j" ]; then printf '%s' "$d/$j"; return 0; fi
    done
    return 1
}

judge_for_rel() {
    case "$1" in
        etc/monarchy/firewall.conf)                printf 'monarchy-fwcheck' ;;
        etc/sysctl.d/99-monarchy-security.conf)    printf 'monarchy-sysctlcheck' ;;
        etc/ssh/sshd_config.d/99-monarchy.conf)    printf 'monarchy-sshdcheck' ;;
        etc/doas.conf.example)                     printf 'monarchy-doascheck' ;;
        etc/security/limits.d/99-monarchy-audio.conf) printf 'monarchy-limitscheck' ;;
        *)                                         printf '' ;;
    esac
}

# Mandatory pre-flight judge check on every security-relevant baseline config
for entry in "${MANIFEST[@]}"; do
    _rel="${entry%%|*}"
    _j="$(judge_for_rel "$_rel")"
    if [ -n "$_j" ]; then
        _jbin="$(find_harden_judge "$_j" || true)"
        [ -n "$_jbin" ] || die "mandatory judge '$_j' not found (build tools/monarchy-judges and tools/monarchy-fwcheck first)"
        if ! _jout="$("$_jbin" < "$SRC_ROOT/$_rel" 2>&1)"; then
            die "judge '$_j' rejected $SRC_ROOT/$_rel: $_jout"
        fi
    fi
done

for entry in "${MANIFEST[@]}"; do
    [ -f "$SRC_ROOT/${entry%%|*}" ] || die "baseline source missing: $SRC_ROOT/${entry%%|*}"
done

dest_path() {
    if [ "$ROOT" = "/" ]; then printf '/%s' "$1"; else printf '%s/%s' "$ROOT" "$1"; fi
}

file_mode() {
    stat -c '%a' "$1"
}

BACKUP_DIR=""
backup_file() {
    local dst="$1" rel="$2" bdir
    if [ -z "$BACKUP_DIR" ]; then
        bdir="$(dest_path var/backups/monarchy)/$(date +%Y%m%d-%H%M%S)"
        local n=1
        while [ -e "$bdir" ]; do
            bdir="$(dest_path var/backups/monarchy)/$(date +%Y%m%d-%H%M%S).$n"
            n=$((n + 1))
        done
        mkdir -p "$bdir"
        chmod 0700 "$(dest_path var/backups/monarchy)" "$bdir"
        BACKUP_DIR="$bdir"
    fi
    mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
    cp -p "$dst" "$BACKUP_DIR/$rel"
    echo "         backup: $BACKUP_DIR/$rel"
}

ok=0
changed=0
problems=0

echo "Monarchy security baseline — mode: $MODE, root: $ROOT"
echo "Source: $SRC_ROOT"
echo

for entry in "${MANIFEST[@]}"; do
    src="$SRC_ROOT/${entry%%|*}"
    IFS='|' read -r _ rel want_mode policy <<< "$entry"
    dst="$(dest_path "$rel")"
    new="$dst.new"

    if [ ! -e "$dst" ]; then
        state="missing"
    elif [ ! -f "$dst" ]; then
        state="not-a-file"
    elif ! cmp -s "$src" "$dst"; then
        state="differs"
    elif [ "$(file_mode "$dst")" != "$want_mode" ]; then
        state="mode"
    else
        state="ok"
    fi

    case "$MODE" in
        check)
            if [ "$state" = "differs" ] && [ "$policy" = "keep" ]; then
                printf '  [ KEPT ]    %-45s admin-owned, differs from shipped default
' "$rel"
                ok=$((ok + 1))
            elif [ "$state" = "ok" ]; then
                printf '  [ OK ]      %-45s %s\n' "$rel" "$want_mode"
                ok=$((ok + 1))
            else
                have_mode="-"
                [ -f "$dst" ] && have_mode="$(file_mode "$dst")"
                printf '  [ %-9s] %-45s mode %s (want %s)\n' "$state" "$rel" "$have_mode" "$want_mode"
                problems=$((problems + 1))
            fi
            ;;
        dry-run|apply)
            case "$state" in
                ok)
                    printf '  [ OK ]      %-45s up to date\n' "$rel"
                    ok=$((ok + 1))
                    ;;
                not-a-file)
                    printf '  [ ERROR ]   %-45s exists but is not a regular file\n' "$rel"
                    problems=$((problems + 1))
                    ;;
                mode)
                    printf '  [ FIX MODE ] %-44s %s -> %s\n' "$rel" "$(file_mode "$dst")" "$want_mode"
                    if [ "$MODE" = "apply" ]; then chmod "$want_mode" "$dst"; fi
                    changed=$((changed + 1))
                    ;;
                differs)
                    if [ "$policy" = "keep" ]; then
                        # Admin-owned config: never overwrite it.
                        if [ -f "$new" ] && cmp -s "$src" "$new"; then
                            printf '  [ KEPT ]    %-45s differs; %s already written\n' "$rel" "$(basename "$new")"
                            ok=$((ok + 1))
                        else
                            printf '  [ NEW ]     %-45s differs; leaving it, writing %s\n' "$rel" "$(basename "$new")"
                            if [ "$MODE" = "apply" ]; then
                                install -m "$want_mode" "$src" "$new"
                            fi
                            changed=$((changed + 1))
                        fi
                    else
                        printf '  [ UPDATE ]  %-45s mode %s\n' "$rel" "$want_mode"
                        if [ "$MODE" = "apply" ]; then
                            backup_file "$dst" "$rel"
                            mkdir -p "$(dirname "$dst")"
                            install -m "$want_mode" "$src" "$dst"
                        fi
                        changed=$((changed + 1))
                    fi
                    ;;
                missing)
                    printf '  [ INSTALL ] %-45s mode %s\n' "$rel" "$want_mode"
                    if [ "$MODE" = "apply" ]; then
                        mkdir -p "$(dirname "$dst")"
                        install -m "$want_mode" "$src" "$dst"
                        if [ "$policy" = "keep" ] && [ -e "$new" ]; then rm -f "$new"; fi
                    fi
                    changed=$((changed + 1))
                    ;;
            esac
            ;;
    esac
done

echo
case "$MODE" in
    check)
        echo "Summary: $ok compliant, $problems need attention."
        ;;
    dry-run)
        echo "Summary (dry run, nothing written): $ok up to date, $changed would change, $problems errors."
        ;;
    apply)
        echo "Summary: $ok already up to date, $changed changed, $problems errors."
        [ -n "$BACKUP_DIR" ] && echo "Backups of replaced files: $BACKUP_DIR"
        ;;
esac

# Advisory checks on a live system or staged root. Never change anything here.
echo
echo "Advisories:"
sshd_config="$(dest_path etc/ssh/sshd_config)"
if [ -f "$sshd_config" ]; then
    if grep -Eq '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/\*\.conf' "$sshd_config"; then
        echo "  - sshd_config includes /etc/ssh/sshd_config.d/*.conf."
    else
        echo "  - sshd_config has no 'Include /etc/ssh/sshd_config.d/*.conf'; add it at the TOP"
        echo "    of $sshd_config or the SSH hardening drop-in will not be read."
    fi
else
    echo "  - $sshd_config not found (OpenSSH server not installed here?)."
fi
doas_conf="$(dest_path etc/doas.conf)"
if [ -f "$doas_conf" ]; then
    echo "  - $doas_conf present (mode $(file_mode "$doas_conf"); should be 600, root-owned)."
    if _dj="$(find_harden_judge monarchy-doascheck || true)" && [ -n "$_dj" ]; then
        if ! _dout="$("$_dj" < "$doas_conf" 2>&1)"; then
            echo "  - [FAIL] monarchy-doascheck rejected $doas_conf: $_dout" >&2
            problems=$((problems + 1))
        fi
    fi
else
    echo "  - No $doas_conf. To enable doas: install -o root -g root -m 0600 $(dest_path etc/doas.conf.example) $doas_conf"
fi
echo "  - Start at boot by adding to /etc/rc.d/rc.local:"
echo "      [ -x /etc/rc.d/rc.sysctl-monarchy ] && /etc/rc.d/rc.sysctl-monarchy start"
echo "      [ -x /etc/rc.d/rc.firewall ] && /etc/rc.d/rc.firewall start"
echo "  - Before disabling SSH passwords, confirm your key login works (see docs/SECURITY.md)."

if [ "$problems" -gt 0 ]; then exit 1; fi
exit 0
