#!/usr/bin/env bash
# tests/install-path-test.sh -- regression tests for the Monarchy install path.
#
# Uses temporary roots only; never touches the running system.
#   1. monarchy-setup.sh --non-interactive applies hostname, timezone, keymap.
#   2. installer/monarchy-postinstall.sh --apply afterwards keeps the values
#      chosen by setup (hostname, ALLOW_TCP_PORTS, monarchy.conf) and writes
#      the shipped defaults as *.new instead of overwriting.
#   3. monarchy-desktop.SlackBuild stages the CLI, wizard, and desktop files.
#   4. Tagfiles for base,security,x11-minimal,desktop-deps install the
#      libraries X and the desktop need.
#
# Exit status: 0 all passed, 1 otherwise.

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
check() {
    local desc="$1"
    shift
    if "$@"; then
        printf '  PASS  %s\n' "$desc"
        pass=$((pass + 1))
    else
        printf '  FAIL  %s\n' "$desc"
        fail=$((fail + 1))
    fi
}
is_link_to() { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]; }

echo "== setup wizard applies hostname, timezone, and keymap"
R="$WORK/root"
mkdir -p "$R/usr/share/zoneinfo/Europe" "$R/etc"
: > "$R/usr/share/zoneinfo/Europe/Berlin"
"$REPO_ROOT/scripts/monarchy-setup.sh" --non-interactive --root "$R" \
    --hostname crown --timezone Europe/Berlin --keymap de-latin1 --allow-tcp 22 \
    > "$WORK/setup.log"
check "/etc/HOSTNAME is crown" test "$(cat "$R/etc/HOSTNAME")" = crown
check "/etc/localtime -> /usr/share/zoneinfo/Europe/Berlin" \
    is_link_to "$R/etc/localtime" /usr/share/zoneinfo/Europe/Berlin
check "/etc/rc.d/rc.keymap loads de-latin1" grep -qx '  /usr/bin/loadkeys de-latin1' "$R/etc/rc.d/rc.keymap"
check "/etc/rc.d/rc.keymap is executable" test -x "$R/etc/rc.d/rc.keymap"
check "setup accepts effect plasma from monarchy-screensaver --list" \
    "$REPO_ROOT/scripts/monarchy-setup.sh" --non-interactive --dry-run --root "$R" --screensaver plasma

echo "== postinstall --apply keeps the setup choices"
cp "$R/etc/monarchy/monarchy.conf" "$WORK/monarchy.conf.before"
cp "$R/etc/monarchy/firewall.conf" "$WORK/firewall.conf.before"
"$REPO_ROOT/installer/monarchy-postinstall.sh" --apply --root "$R" > "$WORK/post.log"
check "monarchy.conf unchanged" cmp -s "$WORK/monarchy.conf.before" "$R/etc/monarchy/monarchy.conf"
check "firewall.conf unchanged" cmp -s "$WORK/firewall.conf.before" "$R/etc/monarchy/firewall.conf"
check "ALLOW_TCP_PORTS is still 22" grep -qx 'ALLOW_TCP_PORTS="22"' "$R/etc/monarchy/firewall.conf"
check "MONARCHY_HOSTNAME is still crown" grep -qx 'MONARCHY_HOSTNAME="crown"' "$R/etc/monarchy/monarchy.conf"
check "/etc/HOSTNAME is still crown" test "$(cat "$R/etc/HOSTNAME")" = crown
check "timezone still Europe/Berlin" is_link_to "$R/etc/localtime" /usr/share/zoneinfo/Europe/Berlin
check "shipped firewall.conf saved as .new" cmp -s "$REPO_ROOT/etc/monarchy/firewall.conf" "$R/etc/monarchy/firewall.conf.new"
check "shipped monarchy.conf saved as .new" cmp -s "$REPO_ROOT/etc/monarchy/monarchy.conf" "$R/etc/monarchy/monarchy.conf.new"
check "hardening files installed" test -x "$R/etc/rc.d/rc.firewall"
check "desktop defaults installed into /etc/skel" test -f "$R/etc/skel/.config/openbox/rc.xml"
"$REPO_ROOT/installer/monarchy-postinstall.sh" --apply --root "$R" > "$WORK/post2.log"
check "second postinstall keeps ALLOW_TCP_PORTS=22" grep -qx 'ALLOW_TCP_PORTS="22"' "$R/etc/monarchy/firewall.conf"
check "second postinstall keeps /etc/HOSTNAME=crown" test "$(cat "$R/etc/HOSTNAME")" = crown
check "second postinstall makes no backups" test ! -e "$R/var/backups/monarchy"

echo "== monarchy-harden.sh --apply keeps admin-owned firewall.conf"
"$REPO_ROOT/scripts/monarchy-harden.sh" --apply --root "$R" > /dev/null
check "harden keeps ALLOW_TCP_PORTS=22" grep -qx 'ALLOW_TCP_PORTS="22"' "$R/etc/monarchy/firewall.conf"

echo "== fresh postinstall still installs defaults"
F="$WORK/fresh"
"$REPO_ROOT/installer/monarchy-postinstall.sh" --apply --root "$F" > /dev/null
check "fresh monarchy.conf installed" cmp -s "$REPO_ROOT/etc/monarchy/monarchy.conf" "$F/etc/monarchy/monarchy.conf"
check "fresh firewall.conf installed" cmp -s "$REPO_ROOT/etc/monarchy/firewall.conf" "$F/etc/monarchy/firewall.conf"
check "fresh /etc/HOSTNAME is monarchy" test "$(cat "$F/etc/HOSTNAME")" = monarchy

echo "== monarchy-desktop SlackBuild staging"
P="$WORK/pkgroot"
TMP="$P" NO_MAKEPKG=1 "$REPO_ROOT/slackbuilds/monarchy-desktop/monarchy-desktop.SlackBuild" > "$WORK/sb.log"
K="$P/package-monarchy-desktop"
check "/usr/bin/monarchy staged" test -x "$K/usr/bin/monarchy"
check "/usr/sbin/monarchy-setup staged" test -x "$K/usr/sbin/monarchy-setup"
check "/usr/bin/monarchy-launcher staged" test -x "$K/usr/bin/monarchy-launcher"
check "/usr/share/monarchy/desktop staged" test -f "$K/usr/share/monarchy/desktop/openbox/rc.xml"
check "/etc/skel/.xinitrc staged" test -x "$K/etc/skel/.xinitrc"
check "monarchy.conf staged as .new" test -f "$K/etc/monarchy/monarchy.conf.new"
check "doinst.sh staged" test -f "$K/install/doinst.sh"
check "slack-desc has 11 lines" test "$(grep -c '^monarchy-desktop:' "$K/install/slack-desc")" = 11
# Simulate the installed layout: CLI in /usr/bin, wizard in /usr/sbin.
I="$WORK/installed"
mkdir -p "$I"
cp -a "$K/." "$I/"
# desktop check exits 1 on an empty root; what matters is that it found the assets.
check "installed monarchy finds desktop assets" sh -c "'$I/usr/bin/monarchy' desktop check --root '$WORK/inst-root' 2>&1 | grep -q 'Monarchy desktop (check)'"
check "installed monarchy setup runs the wizard" "$I/usr/bin/monarchy" setup --non-interactive --dry-run --root "$WORK/inst-root"

echo "== tagfile closure"
T="$WORK/tagfiles"
"$REPO_ROOT/installer/monarchy-gen-tagfiles.sh" --sets base,security,x11-minimal,desktop-deps --output-dir "$T" > /dev/null
for p in libX11:x libxcb:x pixman:x mesa:x font-misc-misc:x encodings:x aaa_terminfo:a kernel-firmware:a \
         glibc-zoneinfo:a efibootmgr:a elilo:a slackpkg:ap alsa-utils:ap alsa-lib:l pango:l cairo:l glib2:l \
         wpa_supplicant:n iw:n; do
    check "${p%%:*} is ADD" grep -qx "${p%%:*}:ADD" "$T/${p##*:}/tagfile"
done
"$REPO_ROOT/installer/monarchy-gen-tagfiles.sh" --output-dir "$T-default" > /dev/null
check "default sets still skip X (libX11 SKP)" grep -qx 'libX11:SKP' "$T-default/x/tagfile"

echo
echo "install-path-test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
