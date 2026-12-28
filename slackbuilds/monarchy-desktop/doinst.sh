# Handle .new config files the Slackware way.
config() {
  NEW="$1"
  OLD="$(dirname "$NEW")/$(basename "$NEW" .new)"
  if [ ! -r "$OLD" ]; then
    # No existing file, so install the new one.
    mv "$NEW" "$OLD"
  elif [ "$(cat "$OLD" | md5sum)" = "$(cat "$NEW" | md5sum)" ]; then
    # The old and new files are the same, so there is nothing to do.
    rm "$NEW"
  fi
  # Otherwise leave the old file in place and keep the .new file for review.
}

config etc/monarchy/monarchy.conf.new
config etc/monarchy/firewall.conf.new
config etc/monarchy/demod.conf.new
config etc/monarchy/rtaudio.conf.new
config etc/monarchy/branding.conf.new
config etc/X11/xorg.conf.d/30-monarchy-touchpad.conf.new

# Refresh the hicolor icon cache so the MonarchyOS shield shows up immediately.
if [ -x /usr/bin/gtk-update-icon-cache ]; then
  /usr/bin/gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor 2>/dev/null || true
fi
