#!/bin/sh
# ~/.xinitrc -- Monarchy X11 session startup
#
# Plain POSIX shell, zero hidden daemons. Edit directly to customize.
# Default session is Openbox. To select dwm instead, write "dwm" to
# ~/.config/monarchy/session (or /etc/monarchy/session), or copy
# /etc/X11/xinit/xinitrc.monarchy-dwm to ~/.xinitrc.

# 0. Optional session override (openbox default; dwm opt-in).

# 0. Cornerstone: refuse to start the session without "Ave Christus Rex".
_cs_lib="${MONARCHY_CORNERSTONE_LIB:-/usr/lib/monarchy/cornerstone.sh}"
if [ ! -r "$_cs_lib" ]; then
  _cs_dir="$(cd "$(dirname "$0")" && pwd)"
  for _cs_c in "${_cs_dir}/../../scripts/monarchy-cornerstone.sh"                "${_cs_dir}/../scripts/monarchy-cornerstone.sh"; do
    if [ -r "$_cs_c" ]; then
      _cs_lib="$_cs_c"
      MONARCHY_REPO_ROOT="$(cd "$(dirname "$_cs_c")/.." && pwd)"
      export MONARCHY_REPO_ROOT
      break
    fi
  done
fi
if [ ! -r "$_cs_lib" ]; then
  echo "$0: cornerstone broken: cornerstone library missing (${_cs_lib})" >&2
  echo "The stone the builders rejected has become the cornerstone." >&2
  exit 1
fi
# shellcheck disable=SC1090
. "$_cs_lib"
monarchy_cornerstone_check "$0" || exit 1
MONARCHY_SESSION="openbox"
for monarchy_sess_file in "${XDG_CONFIG_HOME:-$HOME/.config}/monarchy/session" /etc/monarchy/session; do
  if [ -r "$monarchy_sess_file" ]; then
    read -r monarchy_sess_val < "$monarchy_sess_file" || true
    case "$monarchy_sess_val" in
      openbox|dwm) MONARCHY_SESSION="$monarchy_sess_val"; break ;;
    esac
  fi
done
if [ "$MONARCHY_SESSION" = "dwm" ] && command -v dwm >/dev/null 2>&1 && [ -x /etc/X11/xinit/xinitrc.monarchy-dwm ]; then
  exec /etc/X11/xinit/xinitrc.monarchy-dwm
fi

# 1. Load HiDPI / font / terminal resources.
if [ -r "$HOME/.Xresources" ]; then
  xrdb -merge "$HOME/.Xresources"
fi

# 2. Wallpaper (feh + Monarchy SVG) or solid canvas background, plus pointer.
# The choice made by `monarchy wallpaper set <name>` is one name in
# ~/.config/monarchy/wallpaper; the default is monarchy-wallpaper.svg.
MONARCHY_WALLPAPER="/usr/share/backgrounds/monarchy/monarchy-wallpaper.svg"
MONARCHY_WALLPAPER_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/monarchy/wallpaper"
if [ -r "$MONARCHY_WALLPAPER_CONF" ]; then
  read -r monarchy_wp_name < "$MONARCHY_WALLPAPER_CONF" || true
  case "$monarchy_wp_name" in
    ''|*[!a-z0-9-]*) ;;
    *)
      for monarchy_wp_file in "/usr/share/backgrounds/monarchy/$monarchy_wp_name.png" \
                             "/usr/share/backgrounds/monarchy/$monarchy_wp_name.svg"; do
        if [ -r "$monarchy_wp_file" ]; then
          MONARCHY_WALLPAPER="$monarchy_wp_file"
          break
        fi
      done
      ;;
  esac
fi
if command -v feh >/dev/null 2>&1 && [ -r "$MONARCHY_WALLPAPER" ]; then
  feh --no-fehbg --bg-fill "$MONARCHY_WALLPAPER"
elif command -v xsetroot >/dev/null 2>&1; then
  xsetroot -solid "#121110"
fi
if command -v xsetroot >/dev/null 2>&1; then
  xsetroot -cursor_name left_ptr
fi

# 3. Read screensaver settings from /etc/monarchy/monarchy.conf safely
#    (line-by-line parsing; never execute config files).
MONARCHY_SCREENSAVER_EFFECT="corona"
MONARCHY_SCREENSAVER_IDLE_MIN="10"
if [ -r /etc/monarchy/monarchy.conf ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      MONARCHY_SCREENSAVER_EFFECT="*")
        val="${line#MONARCHY_SCREENSAVER_EFFECT=\"}"
        val="${val%%\"*}"
        [ -n "$val" ] && MONARCHY_SCREENSAVER_EFFECT="$val"
        ;;
      MONARCHY_SCREENSAVER_IDLE_MIN="*")
        val="${line#MONARCHY_SCREENSAVER_IDLE_MIN=\"}"
        val="${val%%\"*}"
        case "$val" in
          ''|*[!0-9]*) ;;
          *) MONARCHY_SCREENSAVER_IDLE_MIN="$val" ;;
        esac
        ;;
    esac
  done < /etc/monarchy/monarchy.conf
fi

# 4. Start the Crown Bar (tint2).
if command -v tint2 >/dev/null 2>&1; then
  tint2 &
fi

# 5. Wire X11 idle timeout to the Exsecutor screensaver.
if command -v xautolock >/dev/null 2>&1 && command -v monarchy-screensaver >/dev/null 2>&1; then
  if [ "$MONARCHY_SCREENSAVER_IDLE_MIN" -gt 0 ] 2>/dev/null; then
    xautolock -time "$MONARCHY_SCREENSAVER_IDLE_MIN" \
      -locker "monarchy-screensaver $MONARCHY_SCREENSAVER_EFFECT" &
  fi
fi

# 6. Quiet notifications (optional; skipped when dunst is not installed).
if command -v dunst >/dev/null 2>&1; then
  dunst &
fi

# 7. Hand over to Openbox.
exec openbox-session
