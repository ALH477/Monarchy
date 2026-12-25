"""Regenerate all MonarchyOS mathematical wallpapers and build the 1920px contact sheet."""
from __future__ import annotations

import time
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

import west_east_roses
import cosmati
import andamento
import dome_and_arch
import sinai_voronoi
from common import OUT_DIR, FONT_SERIF_SC

ROOT = Path(__file__).resolve().parent.parent
SHEET_PATH = ROOT / "sheet.png"

PIECES = [
    ("west-east-roses", "West–East Roses (D12 Gothic / D16 Mosaic)", "Pure construction · seed 1054"),
    ("cosmati",         "Cosmati Pavement (Quincunx & Sierpinski)",  "Pure construction · seed 1225 · PNG + SVG"),
    ("andamento",       "Andamento (Streamline Gold Mosaic)",        "Pure construction · seed 537"),
    ("dome-and-arch",   "Dome & Arch (3D Pendentives & Tracery)",    "Pure construction · seed 1054 · PNG + SVG"),
    ("sinai-voronoi",   "Sinai Pantocrator (Weighted Voronoi)",      "PD source-driven (6th c. Sinai icon) · seed 550"),
]


def build_contact_sheet() -> Path:
    """Assemble a crisp 1920-wide contact sheet (3x2 grid with header/legend cell)."""
    sheet_w = 1920
    cols, rows = 3, 2
    pad = 24
    label_h = 54
    header_h = 74

    cell_w = (sheet_w - pad * (cols + 1)) // cols  # 608 px
    thumb_h = int(round(cell_w * 9 / 16))          # 342 px
    cell_h = thumb_h + label_h
    sheet_h = header_h + rows * cell_h + pad * (rows + 1)

    sheet = Image.new("RGB", (sheet_w, sheet_h), (18, 17, 16))
    draw = ImageDraw.Draw(sheet)

    font_title = ImageFont.truetype(FONT_SERIF_SC, 32)
    font_name = ImageFont.truetype(FONT_SERIF_SC, 20)
    font_sub = ImageFont.truetype("/usr/share/fonts/truetype/sand-box/google/IBM Plex Serif/IBMPlexSerif-Medium.ttf", 14)

    # Header bar
    draw.text((pad, 20), "MONARCHYOS · MATHEMATICAL CHRISTENDOM WALLPAPER SET (4K)", fill=(217, 169, 63), font=font_title)
    draw.line([(pad, header_h - 8), (sheet_w - pad, header_h - 8)], fill=(120, 90, 32), width=1)

    for idx, (slug, title, meta) in enumerate(PIECES):
        r = idx // cols
        c = idx % cols
        x0 = pad + c * (cell_w + pad)
        y0 = header_h + pad + r * (cell_h + pad)

        img_path = OUT_DIR / f"{slug}.png"
        im = Image.open(img_path).resize((cell_w, thumb_h), Image.Resampling.LANCZOS)
        sheet.paste(im, (x0, y0))
        draw.rectangle([x0 - 1, y0 - 1, x0 + cell_w, y0 + thumb_h], outline=(110, 86, 36), width=1)

        draw.text((x0 + 2, y0 + thumb_h + 7), title, fill=(247, 242, 231), font=font_name)
        meta_col = (232, 196, 106) if "PD source" in meta else (180, 165, 140)
        draw.text((x0 + 2, y0 + thumb_h + 31), meta, fill=meta_col, font=font_sub)

    # 6th cell: clean legend / colophon card
    x0 = pad + 2 * (cell_w + pad)
    y0 = header_h + pad + 1 * (cell_h + pad)
    draw.rectangle([x0, y0, x0 + cell_w, y0 + thumb_h], fill=(24, 21, 19), outline=(110, 86, 36), width=1)
    lines = [
        ("METHODOLOGY", (217, 169, 63), font_name),
        ("", (0, 0, 0), font_sub),
        ("• Zero ML / zero generative image models.", (247, 242, 231), font_sub),
        ("• Zero hand-traced figurative coordinates.", (247, 242, 231), font_sub),
        ("• Pure Python: numpy, scipy, shapely,", (210, 198, 178), font_sub),
        ("  scikit-image, pillow, skia-python.", (210, 198, 178), font_sub),
        ("• Deterministic fixed RNG seeds.", (210, 198, 178), font_sub),
        ("", (0, 0, 0), font_sub),
        ("SOURCE IMAGERY", (217, 169, 63), font_name),
        ("• 4 pieces: 100% mathematical construction.", (210, 198, 178), font_sub),
        ("• sinai-voronoi: weighted Lloyd Voronoi", (232, 196, 106), font_sub),
        ("  plotted off 6th-c. Sinai Christ Pantocrator", (232, 196, 106), font_sub),
        ("  (Wikimedia Commons, PD-Art / Public Domain).", (232, 196, 106), font_sub),
    ]
    ty = y0 + 26
    for text, col, fnt in lines:
        if text:
            draw.text((x0 + 26, ty), text, fill=col, font=fnt)
            ty += 24 if fnt == font_sub else 28
        else:
            ty += 10

    sheet.save(SHEET_PATH)
    print("Wrote contact sheet:", SHEET_PATH, sheet.size)
    return SHEET_PATH


def main() -> None:
    t0 = time.time()
    for mod in (west_east_roses, cosmati, andamento, dome_and_arch, sinai_voronoi):
        t1 = time.time()
        mod.main()
        print(f"  {mod.__name__}: {time.time() - t1:.2f}s")
    build_contact_sheet()
    print(f"All pieces regenerated in {time.time() - t0:.2f}s")


if __name__ == "__main__":
    main()
