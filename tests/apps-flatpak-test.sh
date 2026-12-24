#!/usr/bin/env bash
# tests/apps-flatpak-test.sh -- tests for "monarchy app" and "monarchy flatpak".
#
# Uses a temporary HOME only; never touches the real home or system.
#   1. app add of a dummy executable Foo.AppImage creates
#      ~/Applications/Foo.AppImage (executable) and a .desktop entry.
#   2. app list shows it, app run starts it with arguments, app remove
#      deletes the file, the entry, and the icon.
#   3. app add refuses http:// URLs, bad names, and missing files.
#   4. flatpak status works when flatpak is not installed; enable without a
#      terminal needs --yes and never builds anything; with a stub flatpak,
#      enable adds Flathub with --user and disable removes it.
#
# Exit status: 0 all passed, 1 otherwise.

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
M="$REPO_ROOT/scripts/monarchy"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

export HOME="$WORK/home"
mkdir -p "$HOME"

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

is_executable() { [[ -x "$1" ]]; }
fails() { ! "$@" >/dev/null 2>&1; }
not_exists() { [[ ! -e "$1" ]]; }

# A PATH without flatpak, so status is tested as on a stock system.
NOFP="$WORK/nofp"
mkdir -p "$NOFP"
for b in bash sh env mktemp cp mv chmod sha256sum awk head od tr sed du basename mkdir rm grep cat dirname ls id sort uname hostname; do
    if p=$(command -v "$b" 2>/dev/null); then ln -sf "$p" "$NOFP/$b"; fi
done

echo "== monarchy app"
printf '#!/bin/sh\necho "foo ran: $*"\n' > "$WORK/Foo.AppImage"

"$M" app list > "$WORK/list0.txt"
check "list on empty home explains how to add" grep -q 'No AppImages' "$WORK/list0.txt"

"$M" app add "$WORK/Foo.AppImage" > "$WORK/add.txt"
check "add creates ~/Applications/Foo.AppImage" test -f "$HOME/Applications/Foo.AppImage"
check "installed AppImage is executable" is_executable "$HOME/Applications/Foo.AppImage"
check "add creates monarchy-app-Foo.desktop" test -f "$HOME/.local/share/applications/monarchy-app-Foo.desktop"
check "desktop entry runs the installed file" grep -qx "Exec=\"$HOME/Applications/Foo.AppImage\"" "$HOME/.local/share/applications/monarchy-app-Foo.desktop"
check "desktop entry has Type=Application" grep -qx 'Type=Application' "$HOME/.local/share/applications/monarchy-app-Foo.desktop"
check "add prints the SHA256" grep -q "^SHA256:    $(sha256sum "$WORK/Foo.AppImage" | awk '{print $1}')" "$WORK/add.txt"
check "add does not run the app" bash -c "! grep -q 'foo ran' '$WORK/add.txt'"
check "fallback icon for a file without an icon" grep -qx 'Icon=application-x-executable' "$HOME/.local/share/applications/monarchy-app-Foo.desktop"
if command -v desktop-file-validate >/dev/null 2>&1; then
    check "desktop entry validates" desktop-file-validate "$HOME/.local/share/applications/monarchy-app-Foo.desktop"
fi

"$M" app list > "$WORK/list1.txt"
check "list shows Foo" grep -q '^  Foo ' "$WORK/list1.txt"
check "list shows the menu entry" grep -q 'menu entry' "$WORK/list1.txt"

check "run passes arguments" bash -c "'$M' app run Foo a b | grep -qx 'foo ran: a b'"
check "second add of the same name is refused" fails "$M" app add "$WORK/Foo.AppImage"

"$M" app remove Foo > /dev/null
check "remove deletes ~/Applications/Foo.AppImage" not_exists "$HOME/Applications/Foo.AppImage"
check "remove deletes the desktop entry" not_exists "$HOME/.local/share/applications/monarchy-app-Foo.desktop"
check "remove of a missing app fails" fails "$M" app remove Foo

check "http:// URL is refused" fails "$M" app add http://example.com/Bar.AppImage
check "path traversal in --name is refused" fails "$M" app add "$WORK/Foo.AppImage" --name ../evil
check "missing file is refused" fails "$M" app add "$WORK/missing.AppImage"
check "nothing was installed by refused adds" bash -c "! ls '$HOME'/Applications/*.AppImage >/dev/null 2>&1"

"$M" app add "$WORK/Foo.AppImage" --name My_Tool > /dev/null
check "--name chooses the app name" test -f "$HOME/Applications/My_Tool.AppImage"
"$M" app remove My_Tool.AppImage > /dev/null
check "remove accepts the .AppImage suffix" not_exists "$HOME/Applications/My_Tool.AppImage"

echo "== monarchy flatpak"
PATH="$NOFP" "$M" flatpak status > "$WORK/fp-status.txt"
check "status works without flatpak" grep -q 'flatpak:  not installed' "$WORK/fp-status.txt"
check "status shows the SBo chain" grep -q 'xdg-desktop-portal-gtk' "$WORK/fp-status.txt"
check "enable without a terminal or --yes refuses" fails env PATH="$NOFP" "$M" flatpak enable < /dev/null
PATH="$NOFP" "$M" flatpak enable --yes < /dev/null > "$WORK/fp-enable.txt"
check "enable --yes without flatpak changes nothing and explains" grep -q 'nothing was changed' "$WORK/fp-enable.txt"
PATH="$NOFP" "$M" flatpak disable --yes < /dev/null > "$WORK/fp-disable.txt"
check "disable explains removepkg" grep -q 'removepkg flatpak' "$WORK/fp-disable.txt"

# Stub flatpak: records its arguments and tracks user remotes in a file.
STUB="$WORK/stub"
mkdir -p "$STUB"
cat > "$STUB/flatpak" <<'STUBEOF'
#!/bin/sh
echo "$*" >> "$HOME/.stub-flatpak.log"
case "$1 $2" in
    "remote-add --user")
        grep -qx flathub "$HOME/.stub-remotes" 2>/dev/null || echo flathub >> "$HOME/.stub-remotes" ;;
    "remotes --user")
        [ -f "$HOME/.stub-remotes" ] && cat "$HOME/.stub-remotes" ;;
    "remote-delete --user")
        : > "$HOME/.stub-remotes" ;;
esac
exit 0
STUBEOF
chmod 755 "$STUB/flatpak"

PATH="$STUB:$NOFP" "$M" flatpak enable --yes < /dev/null > /dev/null
check "enable with flatpak adds Flathub for the user only" \
    grep -qx 'remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo' "$HOME/.stub-flatpak.log"
check "enable never adds a system remote" bash -c "! grep -v -- '--user' '$HOME/.stub-flatpak.log' | grep -q 'remote-add'"
PATH="$STUB:$NOFP" "$M" flatpak status > "$WORK/fp-status2.txt"
check "status reports Flathub enabled" grep -q 'Flathub:  enabled for your user' "$WORK/fp-status2.txt"
PATH="$STUB:$NOFP" "$M" flatpak disable --yes < /dev/null > /dev/null
check "disable removes the user Flathub remote" grep -qx 'remote-delete --user flathub' "$HOME/.stub-flatpak.log"

echo "== help"
check "help lists app" bash -c "'$M' help | grep -q '^  app '"
check "help lists flatpak" bash -c "'$M' help | grep -q '^  flatpak '"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
