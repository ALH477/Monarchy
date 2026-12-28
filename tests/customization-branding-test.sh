#!/usr/bin/env bash
# tests/customization-branding-test.sh -- customization layer and branding tests.
#
# Uses temporary HOME directories and config copies only; never touches the
# running system. Covers:
#   1. monarchy-feast: Computus Easter dates, fixed and movable feasts,
#      ordinary days, invalid dates.
#   2. branding.conf cornerstone inscription, rc.banner motto and feast lines,
#      monarchy motto, monarchy --version colophon.
#   3. monarchy session, theme, audio profile (judge-validated), keys, menu,
#      dwm edit, backup/restore (including path-traversal rejection).
#   4. extlinux.conf boot menu title still passes monarchy-cmdlinecheck.
#   5. Install paths ship branding.conf, mottoes, themes, and monarchy-feast.
#
# Exit status: 0 all passed, 1 otherwise.
# SPDX-License-Identifier: BSD-2-Clause

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
M="$REPO_ROOT/scripts/monarchy"
FEAST="$REPO_ROOT/scripts/monarchy-feast"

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

feast_is() {
    local date="$1" want="$2" got
    got="$("$FEAST" --date "$date" --name 2>/dev/null)" || true
    [[ "$got" == "$want" ]]
}

feast_ordinary() {
    local rc=0
    "$FEAST" --date "$1" >/dev/null 2>&1 || rc=$?
    [[ "$rc" -eq 1 ]]
}

echo "== 1. monarchy-feast (Computus and feasts)"
check "Easter 2024-03-31" feast_is 2024-03-31 Easter
check "Easter 2025-04-20" feast_is 2025-04-20 Easter
check "Easter 2026-04-05" feast_is 2026-04-05 Easter
check "Easter 2027-03-28" feast_is 2027-03-28 Easter
check "Easter greeting" sh -c "'$FEAST' --date 2026-04-05 | grep -q 'Christus resurrexit'"
check "Christmas 2026-12-25" feast_is 2026-12-25 Christmas
check "Epiphany 2026-01-06" feast_is 2026-01-06 Epiphany
check "Palm Sunday 2026-03-29" feast_is 2026-03-29 'Palm Sunday'
check "Good Friday 2026-04-03" feast_is 2026-04-03 'Good Friday'
check "Ascension 2026-05-14" feast_is 2026-05-14 Ascension
check "Pentecost 2026-05-24" feast_is 2026-05-24 Pentecost
check "Assumption 2026-08-15" feast_is 2026-08-15 Assumption
check "All Saints 2026-11-01" feast_is 2026-11-01 'All Saints'
check "Christ the King 2026-11-22" feast_is 2026-11-22 'Christ the King'
check "Christ the King 2025-11-23" feast_is 2025-11-23 'Christ the King'
check "ordinary day 2026-06-15" feast_ordinary 2026-06-15
check "ordinary day 2026-11-23" feast_ordinary 2026-11-23
rc=0; "$FEAST" --date 2026-02-30 >/dev/null 2>&1 || rc=$?
check "invalid date 2026-02-30 rejected" test "$rc" -eq 2
rc=0; "$FEAST" --date nonsense >/dev/null 2>&1 || rc=$?
check "malformed date rejected" test "$rc" -eq 2
check "feast helper runs under dash" sh -c "dash -n '$FEAST'"

echo "== 2. branding"
export HOME="$WORK/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
mkdir -p "$HOME"
export MONARCHY_BRANDING_CONF="$WORK/branding.conf"
cp "$REPO_ROOT/etc/monarchy/branding.conf" "$MONARCHY_BRANDING_CONF"
check "branding.conf inscribes BRANDING_MOTTO=Ave Christus Rex" grep -qx 'BRANDING_MOTTO="Ave Christus Rex"' "$REPO_ROOT/etc/monarchy/branding.conf"
check "branding.conf has no off switch" test "$(grep -c '^BRANDING_MOTTO=' "$REPO_ROOT/etc/monarchy/branding.conf")" -eq 1
check "canonical cornerstone file is Ave Christus Rex" grep -qx 'Ave Christus Rex' "$REPO_ROOT/share/monarchy/cornerstone"
check "motto ledger has Ave Christus Rex" grep -qx 'Ave Christus Rex' "$REPO_ROOT/share/monarchy/mottoes.txt"
check "monarchy motto prints Ave Christus Rex" sh -c "'$M' motto | grep -qx 'Ave Christus Rex'"
check "monarchy motto exits 0 on ordinary day" sh -c "out=\$('$M' motto show --date 2026-06-15) && printf '%s\n' \"\$out\" | grep -qx 'Ave Christus Rex'"
check "monarchy motto exits 0 on feast day" sh -c "out=\$('$M' motto show --date 2026-04-05) && printf '%s\n' \"\$out\" | grep -qx 'Ave Christus Rex' && printf '%s\n' \"\$out\" | grep -q 'Christus resurrexit'"
check "monarchy motto feast --date Easter" sh -c "'$M' motto feast --date 2026-04-05 | grep -q 'Christus resurrexit'"
check "monarchy motto list has 8 mottoes" test "$("$M" motto list | wc -l)" -eq 8
"$M" motto list > "$WORK/mottoes.list"
"$M" motto random > "$WORK/motto.random"
check "monarchy motto random is from the ledger" grep -qxFf "$WORK/mottoes.list" "$WORK/motto.random"
check "monarchy --version has colophon" sh -c "'$M' --version | grep -q 'Finis coronat opus — Ave Christus Rex'"

banner_issue() {
    local out="$WORK/issue.$1"
    MONARCHY_BOARD_CONF="$REPO_ROOT/etc/monarchy/board.conf" \
    MONARCHY_JUDGE_DIR="$REPO_ROOT/tools/monarchy-judges/build" \
    MONARCHY_LKG_DIR="$WORK/lkg" \
    MONARCHY_ISSUE_FILE="$out" \
    MONARCHY_DATE="$2" \
    sh "$REPO_ROOT/etc/rc.d/rc.banner" >/dev/null 2>&1 || return 1
    printf '%s\n' "$out"
}
if [[ -x "$REPO_ROOT/tools/monarchy-judges/build/monarchy-boardcheck" ]]; then
    issue="$(banner_issue on 2026-04-05)"
    check "rc.banner writes Ave Christus Rex to /etc/issue" grep -q 'Ave Christus Rex' "$issue"
    check "rc.banner writes Easter greeting on Easter" grep -q 'Christus resurrexit' "$issue"
    check "rc.banner keeps SSH line" grep -q 'SSH:' "$issue"
    issue="$(banner_issue ordinary 2026-06-15)"
    check "rc.banner has no feast greeting on ordinary day" sh -c "! grep -q 'resurrexit\\|Gloria in excelsis' '$issue'"
    sed -i 's/^BRANDING_FEAST_GREETING="on"/BRANDING_FEAST_GREETING="off"/' "$MONARCHY_BRANDING_CONF"
    issue="$(banner_issue nofeast 2026-04-05)"
    check "BRANDING_FEAST_GREETING=off keeps Ave Christus Rex" grep -q 'Ave Christus Rex' "$issue"
    check "BRANDING_FEAST_GREETING=off omits feast greeting" sh -c "! grep -q 'resurrexit' '$issue'"
    cp "$REPO_ROOT/etc/monarchy/branding.conf" "$MONARCHY_BRANDING_CONF"
    sed -i 's/^BRANDING_MOTTO_MODE="fixed"/BRANDING_MOTTO_MODE="rotate"/' "$MONARCHY_BRANDING_CONF"
    issue="$(banner_issue rotate 2026-06-15)"
    check "rc.banner rotate mode shows a ledger motto" sh -c "sed -n '4p' '$issue' | sed 's/^ *//' | grep -qxFf '$REPO_ROOT/share/monarchy/mottoes.txt'"
    cp "$REPO_ROOT/etc/monarchy/branding.conf" "$MONARCHY_BRANDING_CONF"
else
    printf '  SKIP  rc.banner checks (build tools/monarchy-judges first)\n'
fi

echo "== 3. customization commands"
check "session defaults to openbox" sh -c "'$M' session show | grep -q '^openbox'"
"$M" session dwm >/dev/null 2>&1
check "session dwm writes ~/.config/monarchy/session" grep -qx dwm "$HOME/.config/monarchy/session"
"$M" session openbox >/dev/null
check "session openbox writes ~/.config/monarchy/session" grep -qx openbox "$HOME/.config/monarchy/session"
rc=0; "$M" session kde >/dev/null 2>&1 || rc=$?
check "session rejects unknown session" test "$rc" -ne 0
if [[ "$(id -u)" -ne 0 ]]; then
    rc=0; "$M" session dwm --system >/dev/null 2>&1 || rc=$?
    check "session --system refused for non-root" test "$rc" -ne 0
fi

check "theme list has 4 themes" test "$("$M" theme list | wc -l)" -eq 4
check "theme show defaults to sable-gold" test "$("$M" theme show)" = sable-gold
cp "$REPO_ROOT/desktop/skel/.Xresources" "$HOME/.Xresources"
"$M" theme set parchment >/dev/null
check "theme set writes ~/.config/monarchy/theme" grep -qx parchment "$HOME/.config/monarchy/theme"
check "theme set writes managed Xresources block" grep -q '^\*\.background:   #F4EFE4$' "$HOME/.Xresources"
check "theme set keeps Xft.dpi" grep -q '^Xft\.dpi:' "$HOME/.Xresources"
check "theme set recolors Openbox theme" grep -q 'window.active.border.color: #9A7420' "$HOME/.themes/Monarchy/openbox-3/themerc"
check "theme set recolors tint2" grep -q 'border_color = #9A7420' "$HOME/.config/tint2/tint2rc"
check "theme set writes dmenu colors" grep -q 'DMENU_NB="#EBE4D4"' "$HOME/.config/monarchy/dmenu.colors"
"$M" theme set porphyry >/dev/null
check "theme block is replaced, not duplicated" test "$(grep -c 'monarchy theme >>>' "$HOME/.Xresources")" -eq 1
"$M" theme set sable-gold >/dev/null
check "sable-gold restores shipped Openbox theme" cmp -s "$REPO_ROOT/desktop/openbox/themes/Monarchy/openbox-3/themerc" "$HOME/.themes/Monarchy/openbox-3/themerc"
rc=0; "$M" theme set 'nope;id' >/dev/null 2>&1 || rc=$?
check "theme rejects unknown theme" test "$rc" -ne 0

export MONARCHY_AUDIO_CONF="$WORK/audio.conf"
cp "$REPO_ROOT/etc/monarchy/audio.conf" "$MONARCHY_AUDIO_CONF"
check "audio profile defaults to studio" sh -c "'$M' audio profile | grep -q 'studio'"
"$M" audio profile ultra >/dev/null
check "audio profile ultra sets 32x2" grep -qx 'AUDIO_PERIOD="32"' "$MONARCHY_AUDIO_CONF"
"$M" audio profile relaxed >/dev/null
check "audio profile relaxed sets 256x2" grep -qx 'AUDIO_PERIOD="256"' "$MONARCHY_AUDIO_CONF"
"$M" audio profile studio >/dev/null
check "audio profile studio sets 64x2" grep -qx 'AUDIO_PERIOD="64"' "$MONARCHY_AUDIO_CONF"
check "audio profile keeps other keys" grep -qx 'AUDIO_JACK_PRIO="70"' "$MONARCHY_AUDIO_CONF"
if [[ -x "$REPO_ROOT/tools/monarchy-judges/build/monarchy-audiocheck" ]]; then
    check "profiled audio.conf passes monarchy-audiocheck" sh -c "'$REPO_ROOT/tools/monarchy-judges/build/monarchy-audiocheck' < '$MONARCHY_AUDIO_CONF' >/dev/null"
    # A judge that rejects everything must leave audio.conf untouched.
    mkdir -p "$WORK/badjudge"
    printf '#!/bin/sh\necho rejected >&2\nexit 1\n' > "$WORK/badjudge/monarchy-audiocheck"
    chmod 755 "$WORK/badjudge/monarchy-audiocheck"
    cp "$MONARCHY_AUDIO_CONF" "$WORK/audio.before"
    rc=0; MONARCHY_JUDGE_DIR="$WORK/badjudge" "$M" audio profile ultra >/dev/null 2>&1 || rc=$?
    check "audio profile refused when judge rejects" test "$rc" -ne 0
    check "audio.conf unchanged after judge rejection" cmp -s "$WORK/audio.before" "$MONARCHY_AUDIO_CONF"
    # Hide every judge location: copy the CLI into a tree without tools/.
    mkdir -p "$WORK/noj/scripts" "$WORK/noj/desktop" "$WORK/noj/etc"
    cp "$M" "$WORK/noj/scripts/monarchy"
    rc=0; MONARCHY_JUDGE_DIR="$WORK/missing" PATH="/usr/bin:/bin" "$WORK/noj/scripts/monarchy" audio profile ultra >/dev/null 2>&1 || rc=$?
    check "audio profile refused when judge is missing" test "$rc" -ne 0
    check "audio.conf unchanged when judge is missing" cmp -s "$WORK/audio.before" "$MONARCHY_AUDIO_CONF"
fi
rc=0; "$M" audio profile bogus >/dev/null 2>&1 || rc=$?
check "audio profile rejects unknown profile" test "$rc" -ne 0

check "keys lists Openbox and dwm" sh -c "'$M' keys | grep -q Openbox && '$M' keys | grep -q dwm"
check "keys documents Super+M menu" sh -c "'$M' keys | grep -q 'Super+M'"
printf '10\n' | "$M" menu >/dev/null 2>&1
check "menu numbered hub exits on Quit" true
printf '3\n2\n10\n' | "$M" menu >/dev/null 2>&1 || true
check "menu sets session from numbered choices" grep -qx dwm "$HOME/.config/monarchy/session"

"$M" dwm edit >/dev/null
check "dwm edit copies config.h" cmp -s "$REPO_ROOT/slackbuilds/monarchy-dwm/config.h" "$HOME/.config/monarchy/dwm/config.h"
check "dwm rebuild without source explains how" sh -c "'$M' dwm rebuild | grep -q 'source tarball not found'"

"$M" session dwm >/dev/null 2>&1
"$M" backup "$WORK/backup.tar.gz" >/dev/null
check "backup archive created" test -s "$WORK/backup.tar.gz"
rm -f "$HOME/.config/monarchy/session"
"$M" restore "$WORK/backup.tar.gz" >/dev/null
check "restore brings back user session" grep -qx dwm "$HOME/.config/monarchy/session"
mkdir -p "$WORK/evil/etc/monarchy"
echo pwned > "$WORK/evil/etc/monarchy/x"
tar -czf "$WORK/trav.tar.gz" -C "$WORK/evil" --transform 's|etc/monarchy/x|etc/monarchy/../../../pwned|' etc/monarchy/x
rc=0; "$M" restore "$WORK/trav.tar.gz" >/dev/null 2>&1 || rc=$?
check "restore rejects path traversal" test "$rc" -ne 0
check "path traversal wrote nothing" test ! -e "$WORK/pwned"
ln -sf /etc/passwd "$WORK/evil/etc/monarchy/link"
tar -czf "$WORK/link.tar.gz" -C "$WORK/evil" etc
rc=0; "$M" restore "$WORK/link.tar.gz" >/dev/null 2>&1 || rc=$?
check "restore rejects symlinks" test "$rc" -ne 0
tar -czf "$WORK/abs.tar.gz" -P -C / etc/hostname
rc=0; "$M" restore "$WORK/abs.tar.gz" >/dev/null 2>&1 || rc=$?
check "restore rejects absolute paths" test "$rc" -ne 0

echo "== 4. extlinux.conf and monarchy-cmdlinecheck"
check "extlinux menu title carries Ave Christus Rex" grep -q '^menu title .*Ave Christus Rex' "$REPO_ROOT/boards/framework13-riscv/extlinux.conf"
CMDLINE_JUDGE="$REPO_ROOT/tools/monarchy-judges/build/monarchy-cmdlinecheck"
if [[ -x "$CMDLINE_JUDGE" ]]; then
    check "extlinux.conf passes monarchy-cmdlinecheck" sh -c "'$CMDLINE_JUDGE' < '$REPO_ROOT/boards/framework13-riscv/extlinux.conf' >/dev/null"
else
    printf '  SKIP  monarchy-cmdlinecheck not built\n'
fi

echo "== 5. keybinds and install paths"
check "Openbox Super+M opens monarchy menu" sh -c "grep -A3 'keybind key=\"W-m\"' '$REPO_ROOT/desktop/openbox/rc.xml' | grep -q 'monarchy menu'"
check "Openbox Super+Shift+? opens monarchy keys" sh -c "grep -A3 'keybind key=\"W-S-slash\"' '$REPO_ROOT/desktop/openbox/rc.xml' | grep -q 'monarchy keys'"
check "dwm binds Super+M to monarchy menu" grep -q 'XK_m, .*menucmd' "$REPO_ROOT/slackbuilds/monarchy-dwm/config.h"
check "dwm binds Super+Shift+/ to monarchy keys" grep -q 'XK_slash, .*keyscmd' "$REPO_ROOT/slackbuilds/monarchy-dwm/config.h"
R="$WORK/root"
"$M" desktop install --root "$R" --user-home "$R/home/u" >/dev/null
check "desktop install ships branding.conf" test -f "$R/etc/monarchy/branding.conf"
check "desktop install ships mottoes.txt" test -f "$R/usr/share/monarchy/mottoes.txt"
check "desktop install ships monarchy-feast" test -x "$R/usr/bin/monarchy-feast"
check "desktop install ships 4 themes" test "$(find "$R/usr/share/monarchy/themes" -name '*.theme' | wc -l)" -eq 4
check "desktop install ships dwm config.h" test -f "$R/usr/share/monarchy/dwm/config.h"
echo 'BRANDING_MOTTO="off"' > "$R/etc/monarchy/branding.conf"
"$M" desktop install --root "$R" --user-home "$R/home/u" >/dev/null
check "desktop install keeps admin branding.conf" grep -qx 'BRANDING_MOTTO="off"' "$R/etc/monarchy/branding.conf"
check "desktop install writes branding.conf.new" test -f "$R/etc/monarchy/branding.conf.new"
check "desktop check passes after install" "$M" desktop check --root "$R" --user-home "$R/home/u" >/dev/null
check "image builder installs branding.conf" grep -q 'branding.conf' "$REPO_ROOT/image/monarchy-sd-image.sh"
check "image builder installs monarchy-feast" grep -q 'scripts/monarchy-feast' "$REPO_ROOT/image/monarchy-sd-image.sh"

echo "== 6. cornerstone: removing Christ's name breaks Monarchy"
CS="$WORK/cs"
mkdir -p "$CS/usr/share/monarchy" "$CS/usr/lib/monarchy" "$CS/etc/monarchy" "$CS/bin"
cp "$REPO_ROOT/share/monarchy/cornerstone" "$CS/usr/share/monarchy/cornerstone"
cp "$REPO_ROOT/share/monarchy/mottoes.txt" "$CS/usr/share/monarchy/mottoes.txt"
cp "$REPO_ROOT/etc/monarchy/branding.conf" "$CS/etc/monarchy/branding.conf"
cp "$REPO_ROOT/scripts/monarchy-cornerstone.sh" "$CS/usr/lib/monarchy/cornerstone.sh"
printf '#!/bin/sh\necho STUB-OPENBOX\n' > "$CS/bin/openbox-session"
printf '#!/bin/sh\necho STUB-DWM\n' > "$CS/bin/dwm"
chmod 755 "$CS/bin/openbox-session" "$CS/bin/dwm"

cs_reset() {
    cp "$REPO_ROOT/share/monarchy/cornerstone" "$CS/usr/share/monarchy/cornerstone"
    cp "$REPO_ROOT/share/monarchy/mottoes.txt" "$CS/usr/share/monarchy/mottoes.txt"
    cp "$REPO_ROOT/etc/monarchy/branding.conf" "$CS/etc/monarchy/branding.conf"
}
# Run a command against the staged root; prints its exit status.
cs_rc() {
    local rc=0
    MONARCHY_ROOT="$CS" MONARCHY_BRANDING_CONF="" MONARCHY_MOTTOES="" "$@" >/dev/null 2>"$WORK/cs.err" || rc=$?
    printf '%s\n' "$rc"
}
cs_banner() {
    MONARCHY_ROOT="$CS" MONARCHY_BRANDING_CONF="" MONARCHY_MOTTOES="" \
    MONARCHY_BOARD_CONF="$REPO_ROOT/etc/monarchy/board.conf" \
    MONARCHY_JUDGE_DIR="$REPO_ROOT/tools/monarchy-judges/build" \
    MONARCHY_LKG_DIR="$WORK/lkg" MONARCHY_ISSUE_FILE="$WORK/issue.cs" \
    sh "$REPO_ROOT/etc/rc.d/rc.banner"
}
cs_xinit_openbox() { MONARCHY_ROOT="$CS" MONARCHY_BRANDING_CONF="" MONARCHY_MOTTOES="" PATH="$CS/bin:$PATH" HOME="$WORK/home" sh "$REPO_ROOT/desktop/skel/.xinitrc"; }
cs_xinit_dwm() { MONARCHY_ROOT="$CS" MONARCHY_BRANDING_CONF="" MONARCHY_MOTTOES="" PATH="$CS/bin:$PATH" HOME="$WORK/home" sh "$REPO_ROOT/desktop/dwm/xinitrc.monarchy-dwm"; }

check "staged root: cornerstone holds" test "$(cs_rc sh "$REPO_ROOT/scripts/monarchy-cornerstone.sh")" -eq 0
check "staged root: monarchy theme works" test "$(cs_rc "$M" theme list)" -eq 0
check "staged root: Openbox session starts" sh -c "MONARCHY_ROOT='$CS' MONARCHY_BRANDING_CONF= MONARCHY_MOTTOES= PATH='$CS/bin:$PATH' HOME='$WORK/home' sh '$REPO_ROOT/desktop/skel/.xinitrc' | grep -q STUB-OPENBOX"

# Each breakage: name, and a shell snippet that clears Christ's name.
break_case() {
    local name="$1"
    cs_reset
    eval "$2"
    local rc
    rc="$(cs_rc "$M" theme list)"
    check "$name: monarchy theme fails" test "$rc" -ne 0
    check "$name: error cites the cornerstone" grep -q 'stone the builders rejected' "$WORK/cs.err"
    for cmd in "session show" "motto" "--version" "keys" "status" "menu" "dwm rebuild" "backup $WORK/cs-backup.tar.gz"; do
        # shellcheck disable=SC2086
        rc="$(cs_rc "$M" $cmd)"
        check "$name: monarchy $cmd fails" test "$rc" -ne 0
    done
    rc=0; cs_banner >/dev/null 2>"$WORK/cs.err" || rc=$?
    check "$name: rc.banner fails" test "$rc" -ne 0
    check "$name: rc.banner cites the cornerstone" grep -q 'stone the builders rejected' "$WORK/cs.err"
    rc="$(cs_rc cs_xinit_openbox)"
    check "$name: Openbox .xinitrc refuses" test "$rc" -ne 0
    rc="$(cs_rc cs_xinit_dwm)"
    check "$name: xinitrc.monarchy-dwm refuses" test "$rc" -ne 0
    rc="$(cs_rc sh "$REPO_ROOT/etc/rc.d/rc.rtaudio" start)"
    check "$name: rc.rtaudio start refuses" test "$rc" -ne 0
    rc="$(cs_rc sh "$REPO_ROOT/etc/rc.d/rc.audio" start)"
    check "$name: rc.audio start refuses" test "$rc" -ne 0
}

break_case "BRANDING_MOTTO=off" "sed -i 's/^BRANDING_MOTTO=.*/BRANDING_MOTTO=\"off\"/' '$CS/etc/monarchy/branding.conf'"
break_case "BRANDING_MOTTO blank" "sed -i 's/^BRANDING_MOTTO=.*/BRANDING_MOTTO=\"\"/' '$CS/etc/monarchy/branding.conf'"
break_case "BRANDING_MOTTO replaced" "sed -i 's/^BRANDING_MOTTO=.*/BRANDING_MOTTO=\"Ave Caesar Rex\"/' '$CS/etc/monarchy/branding.conf'"
break_case "BRANDING_MOTTO line deleted" "sed -i '/^BRANDING_MOTTO=/d' '$CS/etc/monarchy/branding.conf'"
break_case "branding.conf deleted" "rm -f '$CS/etc/monarchy/branding.conf'"
break_case "ledger lost Ave Christus Rex" "sed -i '/^Ave Christus Rex$/d' '$CS/usr/share/monarchy/mottoes.txt'"
break_case "cornerstone file altered" "echo 'Ave Caesar Rex' > '$CS/usr/share/monarchy/cornerstone'"
break_case "cornerstone file deleted" "rm -f '$CS/usr/share/monarchy/cornerstone'"

cs_reset
check "restored root: monarchy theme works again" test "$(cs_rc "$M" theme list)" -eq 0
check "restored root: rc.banner works again" eval 'cs_banner >/dev/null 2>&1'

CMDLINE_JUDGE="$REPO_ROOT/tools/monarchy-judges/build/monarchy-cmdlinecheck"
if [[ -x "$CMDLINE_JUDGE" ]]; then
    sed 's/ -- Ave Christus Rex$//' "$REPO_ROOT/boards/framework13-riscv/extlinux.conf" > "$WORK/extlinux.stripped"
    rc=0; "$CMDLINE_JUDGE" < "$WORK/extlinux.stripped" >/dev/null 2>&1 || rc=$?
    check "cmdlinecheck rejects extlinux.conf with Ave Christus Rex stripped" test "$rc" -eq 1
    sed 's/Ave Christus Rex/Ave Caesar Rex/' "$REPO_ROOT/boards/framework13-riscv/extlinux.conf" > "$WORK/extlinux.replaced"
    rc=0; "$CMDLINE_JUDGE" < "$WORK/extlinux.replaced" >/dev/null 2>&1 || rc=$?
    check "cmdlinecheck rejects extlinux.conf with Christ's name replaced" test "$rc" -eq 1
fi
check "dwm config.h carries the compile-time cornerstone" grep -q '^#define MONARCHY_CORNERSTONE "Ave Christus Rex"' "$REPO_ROOT/slackbuilds/monarchy-dwm/config.h"

echo
printf 'customization-branding-test: %d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
