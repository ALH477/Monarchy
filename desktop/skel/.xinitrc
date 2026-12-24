#!/bin/sh
# ~/.xinitrc -- Monarchy X11 session startup
#
# Plain POSIX shell, zero hidden daemons. Edit directly to customize.

# 1. Load HiDPI / font / terminal resources.
if [ -r "$HOME/.Xresources" ]; then
  xrdb -merge "$HOME/.Xresources"
fi

# 2. Wallpaper (feh + Monarchy SVG) or solid canvas background, plus pointer.
MONARCHY_WALLPAPER="/usr/share/backgrounds/monarchy/monarchy-wallpaper.svg"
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
    xautolock -time "$MONARCHY_SCREENSAVER_IDLE_MIN"       -locker "monarchy-screensaver $MONARCHY_SCREENSAVER_EFFECT" &
  fi
fi

# 6. Quiet notifications (optional; skipped when dunst is not installed).
if command -v dunst >/dev/null 2>&1; then
  dunst &
fi

# 7. Hand over to Openbox.
exec openbox-session
