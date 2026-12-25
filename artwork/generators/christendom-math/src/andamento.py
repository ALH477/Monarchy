"""Wallpaper 3: andamento — Abstract Byzantine gold mosaic following a streamline field.

Mathematical constructions:
- Geometrically constructed Greek cross (equal arms, flared pattee terminals formed by
  exact circular-arc subtraction via Shapely) at the center.
- Interior of the cross: concentric negative-offset courses of porphyry and crimson
  glass tesserae framed by vellum and bright gold border courses.
- Exterior gold mosaic sea: smooth blended scalar field F(x, y) combining the Euclidean
  signed distance from the cross (blurred harmonically with scipy.ndimage.gaussian_filter)
  and a 4-fold symmetric sinusoidal swirl perturbation. Level-set contours extracted with
  skimage.measure.find_contours at exact course spacing provide non-intersecting andamento
  streamlines along which rectangular gold-leaf tesserae are placed with tangent alignment,
  spatial collision culling, deterministic tilt jitter, and directional specular shading.
"""
from __future__ import annotations

import math
import numpy as np
import skia
from scipy.ndimage import distance_transform_edt, gaussian_filter
from skimage.measure import find_contours
from shapely.geometry import Point, Polygon
from shapely.ops import unary_union

from common import (
    W, H, PALETTE, sk_color, clamp_rgb, make_paint,
    save_surface_png, make_preview_and_crop, OUT_DIR,
)

SEED = 537  # Year Hagia Sophia was consecrated (537 AD)


def build_greek_cross(cx: float, cy: float, half_span: float = 540.0, arm_half_w: float = 122.0) -> Polygon:
    """Construct a geometric Byzantine Greek cross with equal arms and subtle circular-arc
    flared terminals (cross pattee / Byzantine apse cross).
    """
    w_outer = arm_half_w * 1.48
    vert = Polygon([
        (cx - w_outer, cy - half_span), (cx + w_outer, cy - half_span),
        (cx + w_outer, cy + half_span), (cx - w_outer, cy + half_span),
    ])
    horiz = Polygon([
        (cx - half_span, cy - w_outer), (cx + half_span, cy - w_outer),
        (cx + half_span, cy + w_outer), (cx - half_span, cy + w_outer),
    ])
    cross = unary_union([vert, horiz])

    r_fillet = half_span * 0.72
    off = arm_half_w * 0.98 + r_fillet
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            carve = Point(cx + sx * off, cy + sy * off).buffer(r_fillet, quad_segs=64)
            cross = cross.difference(carve)

    bound_disk = Point(cx, cy).buffer(half_span * 1.035, quad_segs=96)
    return cross.intersection(bound_disk)


def sample_polyline_by_arclength(pts: np.ndarray, step: float, offset0: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """Resample an Nx2 polyline at uniform arc-length intervals 'step'.
    Returns (positions Mx2, tangent_angles M).
    """
    if len(pts) < 2:
        return np.empty((0, 2)), np.empty((0,))
    diffs = np.diff(pts, axis=0)
    seg_lens = np.hypot(diffs[:, 0], diffs[:, 1])
    cum = np.concatenate(([0.0], np.cumsum(seg_lens)))
    total = cum[-1]
    if total < step:
        return np.empty((0, 2)), np.empty((0,))

    s_vals = np.arange(offset0, total - 0.3 * step, step)
    if len(s_vals) == 0:
        return np.empty((0, 2)), np.empty((0,))

    idx = np.searchsorted(cum, s_vals, side="right") - 1
    idx = np.clip(idx, 0, len(seg_lens) - 1)
    denom = np.maximum(seg_lens[idx], 1e-9)
    t = (s_vals - cum[idx]) / denom
    pos = pts[idx] + diffs[idx] * t[:, None]
    ang = np.arctan2(diffs[idx, 1], diffs[idx, 0])
    return pos, ang


def draw_tessera(
    canvas: skia.Canvas,
    x: float, y: float,
    angle_rad: float,
    w: float, h: float,
    base_rgb: tuple[int, int, int],
    is_gold: bool,
    rng: np.random.Generator,
    light_dir: np.ndarray,
    vignette_scale: float = 1.0,
) -> None:
    """Draw a single glass mosaic tessera with deterministic surface-tilt specular shading."""
    tilt_x = float(rng.normal(0.0, 0.21))
    tilt_y = float(rng.normal(0.0, 0.21))
    nx, ny, nz = tilt_x, tilt_y, 1.0
    inv_n = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
    ndotl = max(0.0, (nx * light_dir[0] + ny * light_dir[1] + nz * light_dir[2]) * inv_n)

    if is_gold:
        factor = (0.76 + 0.46 * ndotl + float(rng.uniform(-0.06, 0.07))) * vignette_scale
    else:
        factor = (0.82 + 0.28 * ndotl + float(rng.uniform(-0.04, 0.05))) * vignette_scale

    col = clamp_rgb(base_rgb[0] * factor, base_rgb[1] * factor, base_rgb[2] * factor)
    ang_deg = math.degrees(angle_rad) + float(rng.uniform(-2.6, 2.6))

    canvas.save()
    canvas.translate(float(x), float(y))
    canvas.rotate(ang_deg)
    rect = skia.Rect.MakeXYWH(-w * 0.5, -h * 0.5, w, h)
    canvas.drawRoundRect(rect, 1.8, 1.8, make_paint(col))
    if is_gold and factor > 1.05:
        canvas.drawLine(
            -w * 0.40, -h * 0.36, w * 0.40, -h * 0.36,
            make_paint(PALETTE["gold_pale"], 120, skia.Paint.kStroke_Style, 1.3),
        )
    canvas.restore()


def render_andamento() -> None:
    rng = np.random.default_rng(SEED)
    cx, cy = W / 2.0, H * 0.515

    cross = build_greek_cross(cx, cy, half_span=540.0, arm_half_w=120.0)

    scale = 4
    gw, gh = W // scale, H // scale
    mask_surf = skia.Surface(gw, gh)
    with mask_surf as mc:
        mc.clear(skia.Color(0, 0, 0, 255))
        mc.scale(1.0 / scale, 1.0 / scale)
        path = skia.Path()
        coords = list(cross.exterior.coords)
        path.moveTo(coords[0][0], coords[0][1])
        for x, y in coords[1:]:
            path.lineTo(x, y)
        path.close()
        mc.drawPath(path, skia.Paint(Color=skia.Color(255, 255, 255, 255), AntiAlias=False))
    mask_arr = np.asarray(mask_surf.makeImageSnapshot())[:, :, 0] > 127

    dist_out = distance_transform_edt(~mask_arr) * scale
    dist_in = distance_transform_edt(mask_arr) * scale

    yy, xx = np.mgrid[0:gh, 0:gw]
    px = xx * scale
    py = yy * scale
    dx = px - cx
    dy = py - cy
    rr = np.hypot(dx, dy) + 1e-6
    theta = np.arctan2(dy, dx)

    dist_smooth = gaussian_filter(dist_out, sigma=18.0)
    blend = np.clip((dist_out - 110.0) / 360.0, 0.0, 1.0)
    swirl = (
        68.0 * np.sin(4.0 * theta + rr / 290.0)
        + 34.0 * np.cos(8.0 * theta - rr / 210.0)
        + 42.0 * np.sin(px / 260.0) * np.cos(py / 240.0)
    )
    field_out = (1.0 - blend) * dist_out + blend * (dist_smooth + swirl)

    surface = skia.Surface(W, H)
    light_dir = np.array([-0.50, -0.68, 0.54])
    light_dir /= np.linalg.norm(light_dir)

    tile_w = 15.5
    tile_h = 14.0
    gap = 3.2
    course_step = tile_h + gap
    along_step = tile_w + gap

    occ_cell = 11.0
    occ_w = int(W / occ_cell) + 2
    occ_h = int(H / occ_cell) + 2
    occupied = np.zeros((occ_h, occ_w), dtype=bool)

    def try_occupy(x: float, y: float) -> bool:
        if x < -10 or x > W + 10 or y < -10 or y > H + 10:
            return False
        gx = int(x / occ_cell)
        gy = int(y / occ_cell)
        if gx < 1 or gx >= occ_w - 1 or gy < 1 or gy >= occ_h - 1:
            return False
        if occupied[gy, gx]:
            return False
        occupied[gy, gx] = True
        return True

    def vignette_at(x: float, y: float) -> float:
        nx = (x - cx) / (W * 0.56)
        ny = (y - cy) / (H * 0.60)
        r2 = nx * nx + ny * ny
        v = max(0.42, 1.0 - 0.36 * (r2 ** 1.15))
        if y < 90.0:
            v *= 0.55 + 0.45 * (y / 90.0)
        return v

    with surface as canvas:
        canvas.clear(sk_color((24, 17, 14)))

        max_level = float(np.max(field_out)) + 60.0
        levels = np.arange(course_step * 0.55, max_level, course_step)
        gold_shades = [PALETTE["gold"], PALETTE["gold_bright"], (0xC9, 0x95, 0x2E), (0xE0, 0xB6, 0x52)]

        for li, lv in enumerate(levels):
            contours = find_contours(field_out, level=float(lv))
            stagger = (0.5 * along_step) if (li % 2 == 1) else 0.0
            for c_arr in contours:
                pts = np.column_stack([c_arr[:, 1] * scale, c_arr[:, 0] * scale])
                pos, ang = sample_polyline_by_arclength(pts, along_step, offset0=stagger)
                for (px_i, py_i), a_i in zip(pos, ang):
                    gx_m = min(gw - 1, max(0, int(px_i / scale)))
                    gy_m = min(gh - 1, max(0, int(py_i / scale)))
                    if mask_arr[gy_m, gx_m]:
                        continue
                    if not try_occupy(px_i, py_i):
                        continue
                    if li == 0:
                        base = PALETTE["gold_bright"]
                    elif li == 1:
                        base = PALETTE["vellum_warm"]
                    else:
                        base = gold_shades[int(rng.integers(0, len(gold_shades)))]
                    draw_tessera(
                        canvas, px_i, py_i, a_i, tile_w, tile_h,
                        base, is_gold=True, rng=rng, light_dir=light_dir,
                        vignette_scale=vignette_at(px_i, py_i),
                    )

        max_in = float(np.max(dist_in))
        in_levels = np.arange(course_step * 0.50, max_in - 4.0, course_step)
        for li, lv in enumerate(in_levels):
            contours = find_contours(dist_in, level=float(lv))
            stagger = (0.5 * along_step) if (li % 2 == 1) else 0.0
            for c_arr in contours:
                pts = np.column_stack([c_arr[:, 1] * scale, c_arr[:, 0] * scale])
                pos, ang = sample_polyline_by_arclength(pts, along_step, offset0=stagger)
                for (px_i, py_i), a_i in zip(pos, ang):
                    if not try_occupy(px_i, py_i):
                        continue
                    if li == 0:
                        base, is_g = PALETTE["vellum"], False
                    elif li == 1:
                        base, is_g = PALETTE["gold_bright"], True
                    elif li <= 4:
                        base, is_g = PALETTE["porphyry"], False
                    elif li == 5:
                        base, is_g = PALETTE["gold"], True
                    else:
                        base, is_g = PALETTE["crimson"], False
                    draw_tessera(
                        canvas, px_i, py_i, a_i, tile_w * 0.96, tile_h * 0.96,
                        base, is_gold=is_g, rng=rng, light_dir=light_dir,
                        vignette_scale=1.0,
                    )

        canvas.drawCircle(cx, cy, 18.0, make_paint(PALETTE["gold_bright"]))
        canvas.drawCircle(cx, cy, 10.0, make_paint(PALETTE["vellum"]))

    png_path = OUT_DIR / "andamento.png"
    save_surface_png(surface, png_path)
    make_preview_and_crop(png_path, "andamento", crop_box=(1920, 620, 2720, 1420))
    print("Wrote", png_path)


def main() -> None:
    render_andamento()


if __name__ == "__main__":
    main()
