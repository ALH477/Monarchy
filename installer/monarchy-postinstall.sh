#!/usr/bin/env bash
# monarchy-postinstall.sh -- first-boot / chroot setup of a fresh Slackware root.
#
# Usage:
#   monarchy-postinstall.sh --dry-run [--root DIR] [--config FILE]
#   monarchy-postinstall.sh --apply   [--root DIR] [--config FILE]
#
# --dry-run      Show what --apply would change, without writing anything.
# --apply        Make the changes. Idempotent: a second run changes nothing.
# --root DIR     Target root (default: /). Inside the Slackware installer this
#                is /mnt; for tests use a temporary directory.
# --config FILE  Monarchy settings file to install as <root>/etc/monarchy/monarchy.conf
#                (default: etc/monarchy/monarchy.conf in this repository).
#                An existing <root>/etc/monarchy/monarchy.conf is never
#                overwritten: if it differs, it is kept and the new version is
#                written next to it as monarchy.conf.new (Slackware .new
#                convention). The hostname is then taken from the kept file.
#
# What it does:
#   1. Runs scripts/monarchy-harden.sh (--dry-run or --apply) against --root.
#   2. Installs <root>/etc/monarchy/monarchy.conf if it is missing. An existing
#      different file is kept, and the new version is written as
#      monarchy.conf.new.
#   3. If MONARCHY_HOSTNAME is set in the config that is now in effect, writes
#      it to <root>/etc/HOSTNAME.
#   4. Appends the Monarchy boot block to <root>/etc/rc.d/rc.local, between
#      "# BEGIN MONARCHY" and "# END MONARCHY" markers, and makes rc.local
#      executable. If the markers are already present the block is left as is.
#   5. Installs the desktop system files and the default user files into
#      <root>/etc/skel, the same way `monarchy desktop install` and the
#      monarchy-desktop package do.
#   6. Prints a verification checklist (LUKS2/initrd, bootloader, SSH lockout).
#
# The config is parsed line by line and never executed.
# Exit status: 0 ok, 1 a step failed or the config is invalid, 2 usage error.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

MODE=""
ROOT="/"
CONFIG="$REPO_ROOT/etc/monarchy/monarchy.conf"

BEGIN_MARK="# BEGIN MONARCHY"
END_MARK="# END MONARCHY"

usage() {
    sed -n '2,27p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

die() {
    echo "monarchy-postinstall: $*" >&2
    exit 2
}

fail() {
    echo "monarchy-postinstall: $*" >&2
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run|--apply)
            [ -z "$MODE" ] || die "choose only one of --dry-run, --apply"
            MODE="${1#--}"
            ;;
        --root)
            [ $# -ge 2 ] || die "--root needs a directory"
            ROOT="$2"
            shift
            ;;
        --root=*) ROOT="${1#--root=}" ;;
        --config)
            [ $# -ge 2 ] || die "--config needs a file"
            CONFIG="$2"
            shift
            ;;
        --config=*) CONFIG="${1#--config=}" ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1 (see --help)" ;;
    esac
    shift
done

[ -n "$MODE" ] || { usage >&2; exit 2; }
[ -n "$ROOT" ] || die "--root must not be empty"
ROOT="${ROOT%/}"
[ -n "$ROOT" ] || ROOT="/"
[ -f "$CONFIG" ] || die "config not found: $CONFIG"
[ -x "$REPO_ROOT/scripts/monarchy-harden.sh" ] || \
    die "missing $REPO_ROOT/scripts/monarchy-harden.sh"

if [ "$ROOT" != "/" ] && [ ! -d "$ROOT" ]; then
    if [ "$MODE" = "apply" ]; then
        mkdir -p "$ROOT"
    fi
fi
if [ "$MODE" = "apply" ] && [ ! -d "$ROOT" ]; then
    fail "root directory does not exist: $ROOT"
fi

dest_path() {
    if [ "$ROOT" = "/" ]; then printf '/%s' "$1"; else printf '%s/%s' "$ROOT" "$1"; fi
}

# Read MONARCHY_HOSTNAME from a KEY="value" config ($1), without executing it.
# Sets HOSTNAME_VALUE.
read_hostname() {
    local file="$1"
    HOSTNAME_VALUE=""
    lineno=0
    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        trimmed="${line#"${line%%[![:space:]]*}"}"
        case "$trimmed" in
            ''|'#'*) continue ;;
        esac
        case "$trimmed" in
            *=*) ;;
            *) fail "$file:$lineno: expected KEY=\"value\"" ;;
        esac
        key="${trimmed%%=*}"
        key="${key%"${key##*[![:space:]]}"}"
        val="${trimmed#*=}"
        val="${val#"${val%%[![:space:]]*}"}"
        # Drop a trailing comment after a closing quote: KEY="value"   # comment
        quoted_then_comment='^("[^"]*")[[:space:]]+#.*$'
        if [[ "$val" =~ $quoted_then_comment ]]; then
            val="${BASH_REMATCH[1]}"
        fi
        val="${val%"${val##*[![:space:]]}"}"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || fail "$file:$lineno: invalid key name '$key'"
        case "$val" in
            \"*\")
                val="${val#\"}"
                val="${val%%\"*}"
                ;;
            *) fail "$file:$lineno: value of $key must be in double quotes" ;;
        esac
        if [ "$key" = "MONARCHY_HOSTNAME" ]; then
            HOSTNAME_VALUE="$val"
        fi
    done < "$file"

    if [ -n "$HOSTNAME_VALUE" ]; then
        [[ "$HOSTNAME_VALUE" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || \
            fail "$file: MONARCHY_HOSTNAME contains characters not allowed in a host name: $HOSTNAME_VALUE"
        [ "${#HOSTNAME_VALUE}" -le 64 ] || fail "$file: MONARCHY_HOSTNAME is longer than 64 characters"
    fi
}

read_hostname "$CONFIG"
pre_conf="$(dest_path etc/monarchy/monarchy.conf)"
if [ -f "$pre_conf" ] && ! cmp -s "$CONFIG" "$pre_conf"; then
    read_hostname "$pre_conf"
fi

# Check the rc.local markers before changing anything, so a broken file
# stops the run instead of leaving it half done.
rc_local_pre="$(dest_path etc/rc.d/rc.local)"
if [ -f "$rc_local_pre" ]; then
    pre_begins=$(grep -c -x -F "$BEGIN_MARK" "$rc_local_pre" || true)
    pre_ends=$(grep -c -x -F "$END_MARK" "$rc_local_pre" || true)
    if [ "$pre_begins" -gt 1 ] || [ "$pre_ends" -gt 1 ] || [ "$pre_begins" -ne "$pre_ends" ]; then
        fail "$rc_local_pre has unbalanced or repeated Monarchy markers ($pre_begins BEGIN, $pre_ends END); fix it by hand"
    fi
fi

echo "Monarchy post-install -- mode: $MODE, root: $ROOT"
echo "Config: $CONFIG"
echo

# --- 1. security baseline ---------------------------------------------------
echo "== 1. Security baseline (scripts/monarchy-harden.sh)"
if [ "$MODE" = "apply" ]; then
    "$REPO_ROOT/scripts/monarchy-harden.sh" --apply --root "$ROOT"
else
    "$REPO_ROOT/scripts/monarchy-harden.sh" --dry-run --root "$ROOT"
fi
echo

# --- backups ----------------------------------------------------------------
BACKUP_DIR=""
backup_file() {
    local src="$1" rel="$2" bdir n=1
    if [ "$MODE" = "dry-run" ]; then
        echo "         backup: would copy $src to <root>/var/backups/monarchy/<timestamp>/$rel"
        return 0
    fi
    if [ -z "$BACKUP_DIR" ]; then
        bdir="$(dest_path var/backups/monarchy)/$(date +%Y%m%d-%H%M%S)"
        while [ -e "$bdir" ]; do
            bdir="$(dest_path var/backups/monarchy)/$(date +%Y%m%d-%H%M%S).$n"
            n=$((n + 1))
        done
        mkdir -p "$bdir"
        chmod 0700 "$(dest_path var/backups/monarchy)" "$bdir"
        BACKUP_DIR="$bdir"
    fi
    mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
    cp -p "$src" "$BACKUP_DIR/$rel"
    echo "         backup: $BACKUP_DIR/$rel"
}

changed=0

# --- 2. monarchy.conf (mandatory Exsecutor judge gate) ----------------------
_cc=""
if [ -n "${MONARCHY_JUDGE_DIR:-}" ] && [ -x "${MONARCHY_JUDGE_DIR}/monarchy-confcheck" ]; then
    _cc="${MONARCHY_JUDGE_DIR}/monarchy-confcheck"
elif command -v monarchy-confcheck >/dev/null 2>&1; then
    _cc="$(command -v monarchy-confcheck)"
elif [ -x "$REPO_ROOT/tools/monarchy-confcheck/build/monarchy-confcheck" ]; then
    _cc="$REPO_ROOT/tools/monarchy-confcheck/build/monarchy-confcheck"
else
    die "REFUSED: mandatory judge 'monarchy-confcheck' not found; will not install unjudged $CONFIG"
fi
if ! _cc_out="$("$_cc" < "$CONFIG" 2>&1)"; then
    die "monarchy-confcheck rejected $CONFIG: $_cc_out"
fi
echo "== 2. /etc/monarchy/monarchy.conf"
conf_dst="$(dest_path etc/monarchy/monarchy.conf)"
conf_new="$conf_dst.new"
EFFECTIVE_CONFIG="$CONFIG"
if [ -f "$conf_dst" ] && cmp -s "$CONFIG" "$conf_dst"; then
    echo "  [ OK ]      etc/monarchy/monarchy.conf already matches"
elif [ -f "$conf_dst" ]; then
    # Admin-owned: keep what setup (or the administrator) wrote.
    EFFECTIVE_CONFIG="$conf_dst"
    if [ -f "$conf_new" ] && cmp -s "$CONFIG" "$conf_new"; then
        echo "  [ KEPT ]    etc/monarchy/monarchy.conf differs; monarchy.conf.new already written"
    else
        echo "  [ NEW ]     etc/monarchy/monarchy.conf differs; leaving it, writing monarchy.conf.new"
        if [ "$MODE" = "apply" ]; then
            install -m 0644 "$CONFIG" "$conf_new"
        fi
        changed=$((changed + 1))
    fi
elif [ -e "$conf_dst" ]; then
    fail "$conf_dst exists but is not a regular file"
else
    echo "  [ INSTALL ] etc/monarchy/monarchy.conf"
    if [ "$MODE" = "apply" ]; then
        mkdir -p "$(dirname "$conf_dst")"
        install -m 0644 "$CONFIG" "$conf_dst"
        rm -f "$conf_new"
    fi
    changed=$((changed + 1))
fi
echo

read_hostname "$EFFECTIVE_CONFIG"

# --- 3. hostname ------------------------------------------------------------
echo "== 3. /etc/HOSTNAME"
host_dst="$(dest_path etc/HOSTNAME)"
if [ -z "$HOSTNAME_VALUE" ]; then
    echo "  [ SKIP ]    MONARCHY_HOSTNAME is not set in the config"
elif [ -f "$host_dst" ] && [ "$(cat "$host_dst")" = "$HOSTNAME_VALUE" ]; then
    echo "  [ OK ]      etc/HOSTNAME is already $HOSTNAME_VALUE"
else
    if [ -e "$host_dst" ]; then
        echo "  [ UPDATE ]  etc/HOSTNAME -> $HOSTNAME_VALUE"
        backup_file "$host_dst" etc/HOSTNAME
    else
        echo "  [ INSTALL ] etc/HOSTNAME -> $HOSTNAME_VALUE"
    fi
    if [ "$MODE" = "apply" ]; then
        mkdir -p "$(dirname "$host_dst")"
        printf '%s\n' "$HOSTNAME_VALUE" > "$host_dst"
        chmod 0644 "$host_dst"
    fi
    changed=$((changed + 1))
fi
echo

# --- 4. rc.local boot block -------------------------------------------------
echo "== 4. /etc/rc.d/rc.local boot block"
rc_local="$(dest_path etc/rc.d/rc.local)"

boot_block() {
    echo "$BEGIN_MARK"
    echo "# Added by installer/monarchy-postinstall.sh. Runs at the end of boot."
    echo "# Apply Monarchy kernel and network hardening sysctls."
    echo "if [ -x /etc/rc.d/rc.sysctl-monarchy ]; then"
    echo "    /etc/rc.d/rc.sysctl-monarchy start"
    echo "fi"
    echo "# Start the Monarchy nftables firewall (owns only table \"inet monarchy\")."
    echo "if [ -x /etc/rc.d/rc.firewall ]; then"
    echo "    /etc/rc.d/rc.firewall start"
    echo "fi"
    echo "$END_MARK"
}

begins=0
ends=0
if [ -f "$rc_local" ]; then
    begins=$(grep -c -x -F "$BEGIN_MARK" "$rc_local" || true)
    ends=$(grep -c -x -F "$END_MARK" "$rc_local" || true)
fi

if [ "$begins" -gt 1 ] || [ "$ends" -gt 1 ] || [ "$begins" -ne "$ends" ]; then
    fail "$rc_local has unbalanced or repeated Monarchy markers ($begins BEGIN, $ends END); fix it by hand"
elif [ "$begins" -eq 1 ]; then
    echo "  [ OK ]      rc.local already contains the Monarchy boot block"
    if [ ! -x "$rc_local" ]; then
        echo "  [ CHMOD ]   rc.local -> 755 (Slackware runs it only if executable)"
        if [ "$MODE" = "apply" ]; then chmod 0755 "$rc_local"; fi
        changed=$((changed + 1))
    fi
else
    if [ -e "$rc_local" ]; then
        echo "  [ APPEND ]  Monarchy boot block to rc.local"
    else
        echo "  [ CREATE ]  rc.local with the Monarchy boot block"
    fi
    if [ "$MODE" = "apply" ]; then
        mkdir -p "$(dirname "$rc_local")"
        if [ -e "$rc_local" ]; then
            backup_file "$rc_local" etc/rc.d/rc.local
            # Make sure the existing content ends with a newline.
            if [ -s "$rc_local" ] && [ -n "$(tail -c 1 "$rc_local")" ]; then
                echo >> "$rc_local"
            fi
        else
            printf '#!/bin/sh\n#\n# /etc/rc.d/rc.local: local system initialization script.\n#\n' > "$rc_local"
        fi
        boot_block >> "$rc_local"
        chmod 0755 "$rc_local"
    fi
    changed=$((changed + 1))
fi
echo

# --- 5. desktop system files and /etc/skel ----------------------------------
# Same placement as `monarchy desktop install` and the monarchy-desktop
# package. Existing files are backed up before they are replaced.
echo "== 5. Desktop system files and /etc/skel"
if [ -d "$REPO_ROOT/desktop" ] && [ -x "$REPO_ROOT/scripts/monarchy" ]; then
    SKEL="$(dest_path etc/skel)"
    desk_args=(desktop install --root "$ROOT" --user-home "$SKEL")
    if [ "$MODE" = "dry-run" ]; then
        echo "  [ PLAN ]    would run: monarchy desktop install --root $ROOT --user-home $SKEL"
        "$REPO_ROOT/scripts/monarchy" desktop check --root "$ROOT" --user-home "$SKEL" || true
    else
        [ -d "$SKEL" ] || mkdir -p "$SKEL"
        "$REPO_ROOT/scripts/monarchy" "${desk_args[@]}"
    fi
else
    echo "  [ SKIP ]    desktop assets or scripts/monarchy not found in $REPO_ROOT"
fi
echo

# --- summary and checklist --------------------------------------------------
if [ "$MODE" = "dry-run" ]; then
    echo "Summary (dry run, nothing written): $changed post-install steps would change."
else
    echo "Summary: $changed post-install steps changed."
    [ -n "$BACKUP_DIR" ] && echo "Backups of replaced files: $BACKUP_DIR"
fi

cat <<EOF

Verification checklist (do these by hand before relying on the system):

  Disk encryption and initrd
  [ ] Root is on LUKS2:            cryptsetup luksDump /dev/<partition>   (Version: 2)
  [ ] initrd contains the LUKS support and matches the installed kernel:
                                   ls -l /boot/initrd.gz; cat /boot/initrd-tree/init  (if unpacked)
  [ ] Booting asks for the LUKS passphrase and reaches the login prompt.

  Bootloader
  [ ] BIOS: /etc/lilo.conf points at the right root (and initrd); ran: lilo -v
  [ ] UEFI: the EFI entry exists:  efibootmgr -v
  [ ] Kernel command line is what you expect:  cat /proc/cmdline

  Services at boot
  [ ] rc.local is executable:      ls -l /etc/rc.d/rc.local
  [ ] After reboot, sysctls:       /etc/rc.d/rc.sysctl-monarchy status
  [ ] After reboot, firewall:      /etc/rc.d/rc.firewall status

  SSH lockout (only if you use SSH)
  [ ] Your public key is in ~/.ssh/authorized_keys for the login user.
  [ ] sshd_config includes the drop-in:  grep '^Include' /etc/ssh/sshd_config
  [ ] Effective settings:          sshd -T | grep -Ei 'passwordauthentication|permitrootlogin|kbdinteractiveauthentication'
  [ ] Keep the current session open, log in with the key from a SECOND session,
      and only then disable password login / close the first session.
EOF
