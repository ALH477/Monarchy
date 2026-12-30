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
#                                      [--partner FILE.png] [--placement below|side]
#                                      [--url TEXT]
#   --gzip       also write FILE.ppm.gz (fbsplash reads gzip-compressed PPMs)
#   --png        also write a PNG preview
#   --partner    partner logo (RGBA PNG, dark strokes recolored to vellum)
#   --placement  below (default): partner row + URL under the wordmark
#                side: partner mark beside the wordmark, URL bottom-right
#   --url        official URL printed under the wordmark (default: RegnumOS.com)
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
PARTNER=""
PLACEMENT="below"
URL_TEXT="RegnumOS.com"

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
    --partner) [ $# -ge 2 ] || { echo "$0: --partner needs a file" >&2; exit 2; }; PARTNER="$2"; shift 2 ;;
    --placement) [ $# -ge 2 ] || { echo "$0: --placement needs below or side" >&2; exit 2; }; PLACEMENT="$2"; shift 2 ;;
    --url) [ $# -ge 2 ] || { echo "$0: --url needs text" >&2; exit 2; }; URL_TEXT="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "$0: unknown argument: $1" >&2; exit 2 ;;
  esac
done

case "$WIDTH$HEIGHT" in
  *[!0-9]*) echo "$0: --width and --height must be integers" >&2; exit 2 ;;
esac
case "$PLACEMENT" in below|side) ;; *) echo "$0: --placement must be below or side" >&2; exit 2 ;; esac
[ -r "$LOGO" ] || { echo "$0: logo not found: $LOGO" >&2; exit 1; }
if [ -n "$PARTNER" ] && [ ! -r "$PARTNER" ]; then
  echo "$0: partner logo not found: $PARTNER (continuing without it)" >&2
  PARTNER=""
fi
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

python3 - "$TMP/shield.png" "$OUTPUT" "$WIDTH" "$HEIGHT" "$PNG" "$PARTNER" "$PLACEMENT" "$URL_TEXT" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont

(shield_path, out, width, height, png, partner_path, placement, url_text) = sys.argv[1:9]
width = int(width); height = int(height)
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

def load_serif(px):
    for name in ("LiberationSerif-Regular.ttf", "DejaVuSerif.ttf", "NotoSerif-Regular.ttf",
                 "FreeSerif.ttf", "Liberation Serif", "DejaVu Serif"):
        try:
            return ImageFont.truetype(name, px)
        except OSError:
            continue
    import subprocess
    try:
        path = subprocess.run(["fc-match", "-f", "%{file}", "serif"], capture_output=True,
                              text=True, check=True).stdout.strip()
        if path:
            return ImageFont.truetype(path, px)
    except Exception:
        pass
    return None

font = load_serif(size)

def recolor_partner(im):
    """Lift dark strokes into vellum on the dark field, keeping the mark's
    own shading hierarchy. Pure black (lum 0) stays dark so the artwork's
    black slab melts into the background. Alpha is untouched (soft edges)."""
    px = im.load()
    w, h = im.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            lum = (r * 299 + g * 587 + b * 114) // 1000
            if lum == 0:
                continue
            lum2 = int(255 * ((lum / 255.0) ** 0.45))
            px[x, y] = (
                min(255, FG[0] * lum2 // 255),
                min(255, FG[1] * lum2 // 255),
                min(255, FG[2] * lum2 // 255),
                a,
            )
    return im

word_top = sy + shield.height + height * 5 // 100
word_bottom = word_top + height * 6 // 100

if font is not None:
    draw = ImageDraw.Draw(canvas)
    text = "MonarchyOS"
    left, top, right, bottom = draw.textbbox((0, 0), text, font=font)
    tx = (width - (right - left)) // 2 - left
    ty = word_top - top
    draw.text((tx, ty), text, font=font, fill=FG)
    word_left = tx + left
    word_right = tx + right
else:
    sys.stderr.write("monarchy-gen-splash.sh: no serif font found; word omitted\n")
    word_left = width // 2
    word_right = width // 2

canvas = canvas.convert("RGBA")

partner = None
if partner_path:
    try:
        partner = Image.open(partner_path).convert("RGBA")
        partner = recolor_partner(partner)
    except Exception as e:
        sys.stderr.write("monarchy-gen-splash.sh: partner logo unreadable: %s\n" % e)
        partner = None

p_h = max(8, height * 6 // 100)
p_w = max(8, int(round(p_h * (partner.width / partner.height)))) if partner is not None else 0

if partner is not None:
    p_small = partner.resize((p_w, p_h), Image.LANCZOS)
    if placement == "side":
        # Beside the shield, vertically centered on it.
        px0 = min(width - p_w - width * 2 // 100, sx + shield.width + width * 4 // 100)
        py0 = sy + (shield.height - p_h) // 2
    else:
        # Below the wordmark, leaving the progress bar band (~79% height) clear.
        px0 = (width - p_w) // 2
        py0 = word_bottom + height * 8 // 100
    py0 = max(0, min(height - p_h, py0))
    canvas.alpha_composite(p_small, (px0, py0))

if url_text:
    url_font = load_serif(max(10, height * 28 // 1000))
    if url_font is not None:
        draw = ImageDraw.Draw(canvas)
        ul, ut, ur, ub = draw.textbbox((0, 0), url_text, font=url_font)
        if placement == "side":
            ux = width - (ur - ul) - width * 3 // 100 - ul
            uy = height - (ub - ut) - height * 3 // 100 - ut
        else:
            ux = (width - (ur - ul)) // 2 - ul
            if partner is not None:
                uy = py0 + p_h + height * 2 // 100 - ut
            else:
                uy = word_bottom + height * 3 // 100 - ut
        draw.text((ux, uy), url_text, font=url_font, fill=FG)

canvas = canvas.convert("RGB")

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
