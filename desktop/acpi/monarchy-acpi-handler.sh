#!/usr/bin/env bash
# /etc/acpi/monarchy-acpi-handler.sh -- Monarchy ACPI & hotkey handler
#
# Handles laptop brightness keys, audio keys, and lid-close suspend.
# Invoked either directly (from Openbox keybinds) or from /etc/acpi/acpi_handler.sh.

set -euo pipefail

BACKLIGHT_ROOT="${MONARCHY_BACKLIGHT_ROOT:-/sys/class/backlight}"

usage() {
  cat <<'EOF'
Usage: monarchy-acpi-handler.sh <action | acpi-event-args...>

Direct actions:
  brightness-up     Increase backlight by 10%
  brightness-down   Decrease backlight by 10% (clamped to >= 1%)
  volume-up         Delegate to 'monarchy audio up'
  volume-down       Delegate to 'monarchy audio down'
  volume-mute       Delegate to 'monarchy audio mute'
  lid-close         Suspend the machine (loginctl / pm-suspend / sysfs)
  -h, --help        Show this help

Also accepts standard Slackware acpid event arguments:
  video/brightnessup, video/brightnessdown,
  button/volumeup, button/volumedown, button/mute,
  button/lid ... close
EOF
}

adjust_brightness() {
  local dir="$1"
  local dev=""
  local candidate
  for candidate in "$BACKLIGHT_ROOT"/*; do
    if [[ -d "$candidate" && -r "$candidate/max_brightness" && -w "$candidate/brightness" ]]; then
      dev="$candidate"
      break
    fi
  done

  if [[ -z "$dev" ]]; then
    printf 'monarchy-acpi-handler: no writable backlight device under %s\n' "$BACKLIGHT_ROOT" >&2
    return 1
  fi

  local cur max step min_val next
  cur="$(cat "$dev/brightness")"
  max="$(cat "$dev/max_brightness")"

  if [[ ! "$cur" =~ ^[0-9]+$ || ! "$max" =~ ^[0-9]+$ || "$max" -le 0 ]]; then
    printf 'monarchy-acpi-handler: invalid backlight values in %s\n' "$dev" >&2
    return 1
  fi

  step=$(( (max + 9) / 10 ))
  if [[ "$step" -lt 1 ]]; then
    step=1
  fi
  min_val=$(( max / 100 ))
  if [[ "$min_val" -lt 1 ]]; then
    min_val=1
  fi

  if [[ "$dir" == "up" ]]; then
    next=$(( cur + step ))
    if [[ "$next" -gt "$max" ]]; then
      next="$max"
    fi
  else
    next=$(( cur - step ))
    if [[ "$next" -lt "$min_val" ]]; then
      next="$min_val"
    fi
  fi

  printf '%d\n' "$next" > "$dev/brightness"
}

handle_lid_close() {
  if command -v loginctl >/dev/null 2>&1; then
    exec loginctl suspend
  elif command -v pm-suspend >/dev/null 2>&1; then
    exec pm-suspend
  elif [[ -w /sys/power/state ]]; then
    printf 'mem\n' > /sys/power/state
  else
    printf 'monarchy-acpi-handler: no suspend method available (need loginctl, pm-suspend, or root /sys/power/state)\n' >&2
    return 1
  fi
}

main() {
  if [[ "$#" -lt 1 ]]; then
    usage >&2
    exit 2
  fi

  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    brightness-up|video/brightnessup*)
      adjust_brightness up
      ;;
    brightness-down|video/brightnessdown*)
      adjust_brightness down
      ;;
    volume-up|button/volumeup*)
      exec monarchy audio up
      ;;
    volume-down|button/volumedown*)
      exec monarchy audio down
      ;;
    volume-mute|button/mute*)
      exec monarchy audio mute
      ;;
    lid-close)
      handle_lid_close
      ;;
    button/lid*)
      # Slackware acpid passes: button/lid LID close
      if [[ "${3:-}" == "close" || "${2:-}" == "close" ]]; then
        handle_lid_close
      fi
      ;;
    *)
      printf 'monarchy-acpi-handler: unhandled event: %s\n' "$*" >&2
      exit 1
      ;;
  esac
}

main "$@"
