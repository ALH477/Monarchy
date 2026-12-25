#!/bin/sh
# scripts/monarchy-gen-splash.sh -- render the MonarchyOS boot splash image.
#
# Draws the shield logo (artwork/icons/monarchyos.svg) centered on a dark
# #121110 field, with the word "MonarchyOS" in a serif below it, and writes a
# binary PPM (P6, 8-bit) that BusyBox fbsplash can draw on /dev/fb0.
#
# The image is 1920x1080 by default (FML13V01 panel / HDMI). fbsplash does not
# scale: on a smaller framebuffer it draws the top-left part of the image, so
# the centered logo stays visible down to about 1280x720. Pass the real size
# if you know it.
#
# Needs rsvg-convert (librsvg) or inkscape to rasterize the SVG, and Python 3
# with Pillow to compose the picture and write the PPM. ImageMagick is not
# required.
#
# Usage: scripts/monarchy-gen-splash.sh [--output FILE.ppm] [--width W] [--height H]
#                                      [--gzip] [--png FILE.png]
#   --gzip   also write FILE.ppm.gz (fbsplash reads gzip-compressed PPMs)
#   --png    also write a PNG preview
# SPDX-License-Identifier: BSD-2-Clause
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

LOGO="$REPO_ROOT/artwork/icons/monarchyos.svg"
OUTPUT="monarchyos-splash.ppm"
WIDTH=1920
HEIGHT=1080
GZIP=no
PNG=""

usage() {
  sed -n 's/^# \{0,1\}//;/Usage:/,/--png/p' "$0" | sed -n '/^Usage:/,$p'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --output) [ $# -ge 2 ] || { echo "$0: --output needs a file" >&2; exit 2; }; OUTPUT="$2"; shift 2 ;;
    --width)  [ $# -ge 2 ] || { echo "$0: --width needs a number" >&2; exit 2; }; WIDTH="$2"; shift 2 ;;
    --height) [ $# -ge 2 ] || { echo "$0: --height needs a number" >&2; exit 2; }; HEIGHT="$2"; shift 2 ;;
    --gzip) GZIP=yes; shift ;;
    --png) [ $# -ge 2 ] || { echo "$0: --png needs a file" >&2; exit 2; }; PNG="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "$0: unknown argument: $1" >&2; exit 2 ;;
  esac
done

case "$WIDTH$HEIGHT" in
  *[!0-9]*) echo "$0: --width and --height must be integers" >&2; exit 2 ;;
esac
[ -r "$LOGO" ] || { echo "$0: logo not found: $LOGO" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "$0: python3 not found" >&2; exit 1; }
python3 -c 'import PIL' 2>/dev/null || { echo "$0: Python Pillow (PIL) not found" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Rasterize the shield at about a third of the screen height.
SHIELD_PX=$((HEIGHT * 30 / 100))
if command -v rsvg-convert >/dev/null 2>&1; then
  rsvg-convert -w "$SHIELD_PX" -h "$SHIELD_PX" "$LOGO" -o "$TMP/shield.png"
elif command -v inkscape >/dev/null 2>&1; then
  inkscape "$LOGO" -w "$SHIELD_PX" -h "$SHIELD_PX" -o "$TMP/shield.png" >/dev/null 2>&1
else
  echo "$0: neither rsvg-convert nor inkscape found" >&2
  exit 1
fi

python3 - "$TMP/shield.png" "$OUTPUT" "$WIDTH" "$HEIGHT" "$PNG" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont

shield_path, out, width, height, png = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
BG = (0x12, 0x11, 0x10)
FG = (0xF7, 0xF2, 0xE7)  # vellum

canvas = Image.new("RGB", (width, height), BG)
shield = Image.open(shield_path).convert("RGBA")
sx = (width - shield.width) // 2
sy = (height - shield.height) // 2 - height * 6 // 100
canvas.paste(shield, (sx, sy), shield)

size = max(16, height * 6 // 100)
font = None
for name in ("LiberationSerif-Regular.ttf", "DejaVuSerif.ttf", "NotoSerif-Regular.ttf",
             "FreeSerif.ttf", "Liberation Serif", "DejaVu Serif"):
    try:
        font = ImageFont.truetype(name, size)
        break
    except OSError:
        continue
if font is None:
    # Last resort: ask fontconfig for any serif.
    import subprocess
    try:
        path = subprocess.run(["fc-match", "-f", "%{file}", "serif"], capture_output=True,
                              text=True, check=True).stdout.strip()
        if path:
            font = ImageFont.truetype(path, size)
    except Exception:
        font = None

if font is not None:
    draw = ImageDraw.Draw(canvas)
    text = "MonarchyOS"
    left, top, right, bottom = draw.textbbox((0, 0), text, font=font)
    tx = (width - (right - left)) // 2 - left
    ty = sy + shield.height + height * 5 // 100 - top
    draw.text((tx, ty), text, font=font, fill=FG)
else:
    sys.stderr.write("monarchy-gen-splash.sh: no serif font found; word omitted\n")

with open(out, "wb") as f:
    f.write(b"P6\n%d %d\n255\n" % (width, height))
    f.write(canvas.tobytes())
if png:
    canvas.save(png)
PY

if [ "$GZIP" = yes ]; then
  gzip -9 -n -c "$OUTPUT" > "$OUTPUT.gz"
fi
echo "monarchy-gen-splash.sh: wrote $OUTPUT (${WIDTH}x${HEIGHT})"
