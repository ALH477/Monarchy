"""Shared palette, geometry helpers, and Skia rendering utilities for MonarchyOS mathematical wallpapers."""
from __future__ import annotations

import math
import os
from pathlib import Path
import numpy as np
import skia
from PIL import Image

W, H = 3840, 2160
ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = Path(os.environ.get("MONARCHY_ART_OUT", ROOT / "renders"))
PREV_DIR = ROOT / "previews"
SRC_IMG_DIR = ROOT / "sources"

FONT_SERIF_SC = "/usr/share/fonts/truetype/sand-box/google/Cormorant SC/CormorantSC-Regular.ttf"
FONT_SERIF_BOLD = "/usr/share/fonts/truetype/sand-box/google/Playfair Display SC/PlayfairDisplaySC-Bold.ttf"

# MonarchyOS canonical palette (RGB tuples 0..255)
PALETTE = {
    "crimson":      (0x7A, 0x13, 0x22),
    "crimson_dark": (0x4D, 0x0B, 0x15),
    "crimson_lit":  (0x9E, 0x1E, 0x31),
    "gold":         (0xD9, 0xA9, 0x3F),
    "gold_dark":    (0xA6, 0x79, 0x20),
    "gold_bright":  (0xE8, 0xC4, 0x6A),
    "gold_pale":    (0xF2, 0xDC, 0x9B),
    "vellum":       (0xF7, 0xF2, 0xE7),
    "vellum_warm":  (0xE5, 0xDC, 0xC8),
    "near_black":   (0x12, 0x11, 0x10),
    "obsidian":     (0x0B, 0x0A, 0x09),
    "lapis":        (0x2C, 0x4A, 0x70),
    "lapis_bright": (0x3B, 0x62, 0x91),
    "lapis_deep":   (0x19, 0x2D, 0x47),
    "porphyry":     (0x5B, 0x2A, 0x4A),
    "porphyry_dk":  (0x36, 0x17, 0x2C),
    "porphyry_lit": (0x78, 0x3A, 0x62),
}


def sk_color(rgb: tuple[int, int, int], alpha: int = 255) -> int:
    return skia.Color(rgb[0], rgb[1], rgb[2], alpha)


def lerp_rgb(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, float(t)))
    return (
        int(round(c1[0] + (c2[0] - c1[0]) * t)),
        int(round(c1[1] + (c2[1] - c1[1]) * t)),
        int(round(c1[2] + (c2[2] - c1[2]) * t)),
    )


def clamp_rgb(r: float, g: float, b: float) -> tuple[int, int, int]:
    return (
        max(0, min(255, int(round(r)))),
        max(0, min(255, int(round(g)))),
        max(0, min(255, int(round(b)))),
    )


def make_paint(
    rgb: tuple[int, int, int],
    alpha: int = 255,
    style: skia.Paint.Style = skia.Paint.kFill_Style,
    stroke_width: float = 1.0,
    cap: skia.Paint.Cap = skia.Paint.kRound_Cap,
    join: skia.Paint.Join = skia.Paint.kRound_Join,
) -> skia.Paint:
    p = skia.Paint(
        Color=sk_color(rgb, alpha),
        AntiAlias=True,
        Style=style,
        StrokeWidth=stroke_width,
        StrokeCap=cap,
        StrokeJoin=join,
    )
    return p


def shapely_to_skia_path(geom) -> skia.Path:
    """Convert a Shapely Polygon, MultiPolygon, or LineString into a Skia Path."""
    path = skia.Path()
    if geom.is_empty:
        return path
    gtype = geom.geom_type
    if gtype == "Polygon":
        _add_ring(path, geom.exterior.coords)
        for interior in geom.interiors:
            _add_ring(path, interior.coords)
    elif gtype == "MultiPolygon":
        for poly in geom.geoms:
            _add_ring(path, poly.exterior.coords)
            for interior in poly.interiors:
                _add_ring(path, interior.coords)
    elif gtype == "LineString":
        coords = list(geom.coords)
        if coords:
            path.moveTo(float(coords[0][0]), float(coords[0][1]))
            for x, y in coords[1:]:
                path.lineTo(float(x), float(y))
    elif gtype == "MultiLineString":
        for ls in geom.geoms:
            coords = list(ls.coords)
            if coords:
                path.moveTo(float(coords[0][0]), float(coords[0][1]))
                for x, y in coords[1:]:
                    path.lineTo(float(x), float(y))
    return path


def _add_ring(path: skia.Path, coords) -> None:
    pts = list(coords)
    if len(pts) < 3:
        return
    path.moveTo(float(pts[0][0]), float(pts[0][1]))
    for x, y in pts[1:]:
        path.lineTo(float(x), float(y))
    path.close()


def save_surface_png(surface: skia.Surface, out_path: Path) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img = surface.makeImageSnapshot()
    data = img.encodeToData(skia.kPNG, 100)
    out_path.write_bytes(bytes(data))


def render_vector_piece(name: str, draw_fn, write_svg: bool = True) -> tuple[Path, Path | None]:
    """Render a vector piece to 4K PNG and optionally SVG using the exact same draw_fn(canvas)."""
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    PREV_DIR.mkdir(parents=True, exist_ok=True)

    surface = skia.Surface(W, H)
    with surface as canvas:
        draw_fn(canvas)
    png_path = OUT_DIR / f"{name}.png"
    save_surface_png(surface, png_path)

    svg_path = None
    if write_svg:
        svg_path = OUT_DIR / f"{name}.svg"
        stream = skia.FILEWStream(str(svg_path))
        svg_canvas = skia.SVGCanvas.Make(skia.Rect.MakeWH(W, H), stream)
        draw_fn(svg_canvas)
        del svg_canvas
        stream.flush()

    make_preview_and_crop(png_path, name)
    return png_path, svg_path


def make_preview_and_crop(png_path: Path, name: str, crop_box: tuple[int, int, int, int] | None = None) -> tuple[Path, Path]:
    """Save a 1280x720 preview and an 800x800 1:1 detail crop for visual inspection."""
    PREV_DIR.mkdir(parents=True, exist_ok=True)
    im = Image.open(png_path)
    prev = im.resize((1280, 720), Image.Resampling.LANCZOS)
    prev_path = PREV_DIR / f"{name}-preview.png"
    prev.save(prev_path)

    if crop_box is None:
        cx, cy = W // 2, H // 2
        crop_box = (cx - 400, cy - 400, cx + 400, cy + 400)
    crop = im.crop(crop_box)
    crop_path = PREV_DIR / f"{name}-crop.png"
    crop.save(crop_path)
    return prev_path, crop_path


def draw_centered_text(canvas: skia.Canvas, text: str, cx: float, cy: float, size: float, rgb: tuple[int, int, int], alpha: int = 255, font_path: str = FONT_SERIF_SC, letter_spacing: float = 0.0) -> None:
    tf = skia.Typeface.MakeFromFile(font_path)
    font = skia.Font(tf, size)
    paint = make_paint(rgb, alpha)
    if letter_spacing == 0.0:
        w = font.measureText(text)
        canvas.drawString(text, cx - w / 2.0, cy, font, paint)
    else:
        widths = [font.measureText(ch) for ch in text]
        total = sum(widths) + letter_spacing * max(0, len(text) - 1)
        x = cx - total / 2.0
        for ch, w in zip(text, widths):
            canvas.drawString(ch, x, cy, font, paint)
            x += w + letter_spacing
