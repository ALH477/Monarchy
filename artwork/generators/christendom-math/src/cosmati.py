"""Wallpaper 2: cosmati — Medieval Roman Cosmatesque marble pavement.

Mathematical constructions:
- Symmetric D4 quincunx: 1 central porphyry roundel + 4 satellite roundels at exact
  45-degree corners (dx = dy = 470 px).
- Exact internal-tangent guilloche strapwork (cos(alpha) = (R1 + R2) / D) rendered with
  seamless round-joined tangent arcs and explicit alternating over/under crossings.
- Regular equilateral-triangle lattice across the entire pavement field, each triangle
  recursively subdivided into a Sierpinski gasket (depth 3 in field, depth 3 in frieze),
  honoring the 12th-13th century Roman Cosmati marble workers.
- 12-fold and 8-fold geometric star-polygon tessellation rings inside the roundels.
"""
from __future__ import annotations

import math
import skia

from common import (
    W, H, PALETTE, sk_color, make_paint, render_vector_piece, make_preview_and_crop,
)

SEED = 1225


def draw_poly(canvas: skia.Canvas, pts: list[tuple[float, float]], fill_rgb: tuple[int, int, int],
              stroke_rgb: tuple[int, int, int] | None = None, stroke_w: float = 1.6, alpha: int = 255) -> None:
    path = skia.Path()
    path.moveTo(pts[0][0], pts[0][1])
    for x, y in pts[1:]:
        path.lineTo(x, y)
    path.close()
    canvas.drawPath(path, make_paint(fill_rgb, alpha))
    if stroke_rgb is not None and stroke_w > 0:
        canvas.drawPath(path, make_paint(stroke_rgb, alpha, skia.Paint.kStroke_Style, stroke_w))


def sierpinski_subdivide(
    canvas: skia.Canvas,
    p0: tuple[float, float],
    p1: tuple[float, float],
    p2: tuple[float, float],
    depth: int,
    max_depth: int,
    palette_seq: list[tuple[int, int, int]],
    leaf_rgb: tuple[int, int, int],
    mortar_rgb: tuple[int, int, int],
) -> None:
    """Recursive Sierpinski triangle subdivision."""
    if depth == 0:
        draw_poly(canvas, [p0, p1, p2], leaf_rgb, mortar_rgb, stroke_w=1.15)
        return

    m01 = (0.5 * (p0[0] + p1[0]), 0.5 * (p0[1] + p1[1]))
    m12 = (0.5 * (p1[0] + p2[0]), 0.5 * (p1[1] + p2[1]))
    m20 = (0.5 * (p2[0] + p0[0]), 0.5 * (p2[1] + p0[1]))

    level_idx = max_depth - depth
    center_rgb = palette_seq[level_idx % len(palette_seq)]
    stroke_w = max(1.1, 2.5 - 0.35 * level_idx)
    draw_poly(canvas, [m01, m12, m20], center_rgb, mortar_rgb, stroke_w=stroke_w)

    sierpinski_subdivide(canvas, p0, m01, m20, depth - 1, max_depth, palette_seq, leaf_rgb, mortar_rgb)
    sierpinski_subdivide(canvas, m01, p1, m12, depth - 1, max_depth, palette_seq, leaf_rgb, mortar_rgb)
    sierpinski_subdivide(canvas, m20, m12, p2, depth - 1, max_depth, palette_seq, leaf_rgb, mortar_rgb)


def draw_sierpinski_frieze(
    canvas: skia.Canvas,
    x0: float, y0: float, x1: float, y1: float,
    band_h: float,
    depth: int,
    palette_seq: list[tuple[int, int, int]],
    invert: bool = False,
) -> None:
    """Linear frieze of alternating equilateral Sierpinski triangles."""
    dx, dy = x1 - x0, y1 - y0
    length = math.hypot(dx, dy)
    ux, uy = dx / length, dy / length
    nx, ny = (-uy, ux) if not invert else (uy, -ux)

    s = 2.0 * band_h / math.sqrt(3.0)
    n_tris = max(1, int(round(length / s)))
    s = length / n_tris

    for i in range(n_tris):
        ax, ay = x0 + i * s * ux, y0 + i * s * uy
        bx, by = x0 + (i + 1) * s * ux, y0 + (i + 1) * s * uy
        cx, cy = 0.5 * (ax + bx) + band_h * nx, 0.5 * (ay + by) + band_h * ny
        sierpinski_subdivide(
            canvas, (ax, ay), (bx, by), (cx, cy),
            depth=depth, max_depth=depth,
            palette_seq=palette_seq,
            leaf_rgb=PALETTE["gold"] if (i % 2 == 0) else PALETTE["vellum_warm"],
            mortar_rgb=PALETTE["vellum"],
        )
        if i < n_tris - 1:
            dx_t = 0.5 * (bx + (x0 + (i + 2) * s * ux)) + band_h * nx
            dy_t = 0.5 * (by + (y0 + (i + 2) * s * uy)) + band_h * ny
            sierpinski_subdivide(
                canvas, (cx, cy), (dx_t, dy_t), (bx, by),
                depth=depth, max_depth=depth,
                palette_seq=[PALETTE["lapis"], PALETTE["crimson"], PALETTE["porphyry"], PALETTE["gold"]],
                leaf_rgb=PALETTE["porphyry_dk"],
                mortar_rgb=PALETTE["vellum"],
            )


def draw_equilateral_sierpinski_field(
    canvas: skia.Canvas,
    ix0: float, iy0: float, ix1: float, iy1: float,
    side: float = 230.0,
    depth: int = 3,
) -> None:
    """Tile the inner pavement rectangle with a regular equilateral triangular lattice,
    subdividing every triangle into a true Sierpinski gasket (clipped cleanly to the inner frame).
    """
    canvas.save()
    canvas.clipRect(skia.Rect.MakeLTRB(ix0, iy0, ix1, iy1))

    tri_h = side * math.sqrt(3.0) / 2.0
    cx = 0.5 * (ix0 + ix1)
    cy = 0.5 * (iy0 + iy1)

    n_rows = int(math.ceil((iy1 - iy0) / tri_h)) + 2
    n_cols = int(math.ceil((ix1 - ix0) / side)) + 3

    y_start = cy - (n_rows // 2) * tri_h
    pal_up = [PALETTE["crimson"], PALETTE["porphyry"], PALETTE["gold"], PALETTE["lapis"]]
    pal_dn = [PALETTE["porphyry"], PALETTE["lapis"], PALETTE["gold"], PALETTE["crimson"]]

    for r in range(n_rows + 1):
        y0 = y_start + r * tri_h
        y1 = y0 + tri_h
        x_shift = (0.5 * side) if (r % 2 == 1) else 0.0
        x_start = cx - (n_cols // 2) * side - x_shift

        for c in range(n_cols + 1):
            x0 = x_start + c * side
            x1 = x0 + side
            xm = x0 + 0.5 * side

            sierpinski_subdivide(
                canvas, (x0, y1), (x1, y1), (xm, y0),
                depth=depth, max_depth=depth,
                palette_seq=pal_up,
                leaf_rgb=PALETTE["porphyry_dk"],
                mortar_rgb=PALETTE["vellum_warm"],
            )
            sierpinski_subdivide(
                canvas, (xm, y0), (xm + side, y0), (x1, y1),
                depth=depth, max_depth=depth,
                palette_seq=pal_dn,
                leaf_rgb=PALETTE["lapis_deep"],
                mortar_rgb=PALETTE["vellum_warm"],
            )
    canvas.restore()


def draw_cosmati_roundel(
    canvas: skia.Canvas,
    cx: float, cy: float, R: float,
    core_rgb: tuple[int, int, int],
    n_fold: int,
    ring_palette: list[tuple[int, int, int]],
) -> None:
    """Cosmati marble roundel with n-fold star-triangle mosaic ring and polished stone core."""
    canvas.drawCircle(cx, cy, R + 6, make_paint(PALETTE["obsidian"]))
    canvas.drawCircle(cx, cy, R, make_paint(PALETTE["vellum"]))
    canvas.drawCircle(cx, cy, R - 10, make_paint(PALETTE["gold"]))

    r_out = R - 18
    r_mid = R * 0.72
    r_in = R * 0.52
    canvas.drawCircle(cx, cy, r_out, make_paint(PALETTE["near_black"]))

    step = 2.0 * math.pi / n_fold
    for k in range(n_fold):
        a0 = k * step
        a1 = (k + 0.5) * step
        a2 = (k + 1.0) * step

        p_in0 = (cx + r_in * math.cos(a0), cy + r_in * math.sin(a0))
        p_in2 = (cx + r_in * math.cos(a2), cy + r_in * math.sin(a2))
        p_mid1 = (cx + r_mid * math.cos(a1), cy + r_mid * math.sin(a1))
        p_out0 = (cx + r_out * math.cos(a0), cy + r_out * math.sin(a0))
        p_out1 = (cx + r_out * math.cos(a1), cy + r_out * math.sin(a1))
        p_out2 = (cx + r_out * math.cos(a2), cy + r_out * math.sin(a2))

        c_a = ring_palette[k % len(ring_palette)]
        c_b = ring_palette[(k + 1) % len(ring_palette)]
        draw_poly(canvas, [p_in0, p_mid1, p_in2], c_a, PALETTE["vellum"], 1.8)
        draw_poly(canvas, [p_in0, p_out0, p_mid1], PALETTE["gold"], PALETTE["vellum"], 1.5)
        draw_poly(canvas, [p_in2, p_mid1, p_out2], PALETTE["gold"], PALETTE["vellum"], 1.5)
        draw_poly(canvas, [p_out0, p_out1, p_mid1], c_b, PALETTE["vellum"], 1.5)
        draw_poly(canvas, [p_out1, p_out2, p_mid1], c_b, PALETTE["vellum"], 1.5)

    canvas.drawCircle(cx, cy, r_in, make_paint(PALETTE["vellum"], 255, skia.Paint.kStroke_Style, 9.0))
    canvas.drawCircle(cx, cy, r_in - 6, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 4.0))

    core_hi = tuple(min(255, int(c * 1.24)) for c in core_rgb)
    core_lo = tuple(max(0, int(c * 0.68)) for c in core_rgb)
    sh = skia.GradientShader.MakeRadial(
        center=(cx - r_in * 0.25, cy - r_in * 0.25),
        radius=r_in * 1.35,
        colors=[sk_color(core_hi), sk_color(core_rgb), sk_color(core_lo)],
        positions=[0.0, 0.55, 1.0],
    )
    canvas.drawCircle(cx, cy, r_in - 8, skia.Paint(Shader=sh, AntiAlias=True))

    r_star_out = (r_in - 16) * 0.72
    r_star_in = r_star_out * 0.44
    star_path = skia.Path()
    m = n_fold // 2
    for i in range(2 * m):
        a = i * math.pi / m - math.pi / 2.0
        rr = r_star_out if (i % 2 == 0) else r_star_in
        px, py = cx + rr * math.cos(a), cy + rr * math.sin(a)
        if i == 0:
            star_path.moveTo(px, py)
        else:
            star_path.lineTo(px, py)
    star_path.close()
    canvas.drawPath(star_path, make_paint(PALETTE["gold"], 185, skia.Paint.kStroke_Style, 2.5))
    canvas.drawCircle(cx, cy, r_star_in * 0.55, make_paint(PALETTE["gold_bright"], 215))


def draw_guilloche_ribbon_stroke(canvas: skia.Canvas, path: skia.Path, ribbon_w: float) -> None:
    """Multi-layered Cosmati marble guilloche ribbon with seamless round joins."""
    for rgb, w in [
        (PALETTE["obsidian"], ribbon_w + 10.0),
        (PALETTE["vellum"],   ribbon_w),
        (PALETTE["gold"],     ribbon_w * 0.56),
        (PALETTE["vellum"],   ribbon_w * 0.36),
        (PALETTE["crimson"],  ribbon_w * 0.16),
    ]:
        canvas.drawPath(path, make_paint(rgb, 255, skia.Paint.kStroke_Style, w, skia.Paint.kRound_Cap, skia.Paint.kRound_Join))


def build_tangent_strand_path(
    cx: float, cy: float, R1: float,
    sx: float, sy: float, R2: float,
    a_c: float, a_s: float,
    arc_lead: float = 0.22,
    sign: float = 1.0,
) -> skia.Path:
    """Smooth C1-continuous path: short circular lead-in arc on central circle R1
    -> exact internal tangent straight segment -> short circular lead-out arc on satellite R2.
    """
    path = skia.Path()
    n_arc = 14
    a_start_c = a_c - sign * arc_lead
    for i in range(n_arc + 1):
        a = a_start_c + (a_c - a_start_c) * (i / n_arc)
        px, py = cx + R1 * math.cos(a), cy + R1 * math.sin(a)
        if i == 0:
            path.moveTo(px, py)
        else:
            path.lineTo(px, py)

    a_end_s = a_s - sign * arc_lead
    for i in range(n_arc + 1):
        a = a_s + (a_end_s - a_s) * (i / n_arc)
        px, py = sx + R2 * math.cos(a), sy + R2 * math.sin(a)
        path.lineTo(px, py)
    return path


def draw_quincunx_guilloche(
    canvas: skia.Canvas,
    cx: float, cy: float,
    R_c: float,
    satellites: list[tuple[float, float]],
    R_s: float,
    ribbon_w: float = 38.0,
) -> None:
    """Exact D4-symmetric internal-tangent figure-8 guilloche bands.
    Draws all circles and tangents layer-by-layer (obsidian -> vellum -> gold -> vellum -> crimson)
    for seamless C1 joins at tangent points, then overdraws a clipped bridge patch at each of
    the 4 internal-tangent crossing points for authentic over/under weave.
    """
    R1 = R_c + ribbon_w * 0.5 + 8.0
    R2 = R_s + ribbon_w * 0.5 + 8.0

    all_paths: list[skia.Path] = []
    c_path = skia.Path()
    c_path.addCircle(cx, cy, R1)
    all_paths.append(c_path)
    for sx, sy in satellites:
        s_path = skia.Path()
        s_path.addCircle(sx, sy, R2)
        all_paths.append(s_path)

    bridges: list[tuple[skia.Path, float, float]] = []
    for idx, (sx, sy) in enumerate(satellites):
        dx, dy = sx - cx, sy - cy
        D = math.hypot(dx, dy)
        theta = math.atan2(dy, dx)
        alpha = math.acos(min(0.999, (R1 + R2) / D))

        p_plus = build_tangent_strand_path(cx, cy, R1, sx, sy, R2, theta + alpha, theta + alpha + math.pi, arc_lead=0.14, sign=+1.0)
        p_minus = build_tangent_strand_path(cx, cy, R1, sx, sy, R2, theta - alpha, theta - alpha - math.pi, arc_lead=0.14, sign=-1.0)
        all_paths.extend([p_plus, p_minus])

        # Exact crossing point of the two internal tangents lies on the center-to-satellite axis
        # at distance d_cross = D * R1 / (R1 + R2) from (cx, cy).
        d_cross = D * R1 / (R1 + R2)
        ix = cx + d_cross * math.cos(theta)
        iy = cy + d_cross * math.sin(theta)
        top_strand = p_minus if (idx % 2 == 0) else p_plus
        bridges.append((top_strand, ix, iy))

    layers = [
        (PALETTE["obsidian"], ribbon_w + 10.0),
        (PALETTE["vellum"],   ribbon_w),
        (PALETTE["gold"],     ribbon_w * 0.56),
        (PALETTE["vellum"],   ribbon_w * 0.36),
        (PALETTE["crimson"],  ribbon_w * 0.16),
    ]
    for rgb, w in layers:
        paint = make_paint(rgb, 255, skia.Paint.kStroke_Style, w, skia.Paint.kButt_Cap, skia.Paint.kRound_Join)
        for path in all_paths:
            canvas.drawPath(path, paint)

    for top_strand, ix, iy in bridges:
        canvas.save()
        clip_p = skia.Path()
        clip_p.addCircle(ix, iy, ribbon_w * 1.45)
        canvas.clipPath(clip_p, doAntiAlias=True)
        for rgb, w in layers:
            canvas.drawPath(top_strand, make_paint(rgb, 255, skia.Paint.kStroke_Style, w, skia.Paint.kButt_Cap, skia.Paint.kRound_Join))
        canvas.restore()


def draw_cosmati(canvas: skia.Canvas) -> None:
    bg = skia.GradientShader.MakeRadial(
        center=(W / 2.0, H / 2.0),
        radius=2100.0,
        colors=[sk_color((26, 22, 20), 255), sk_color(PALETTE["near_black"], 255)],
    )
    canvas.drawRect(skia.Rect.MakeWH(W, H), skia.Paint(Shader=bg))

    cx, cy = W / 2.0, H * 0.515
    panel_w, panel_h = 2040.0, 1800.0
    px0, py0 = cx - panel_w / 2.0, cy - panel_h / 2.0
    px1, py1 = cx + panel_w / 2.0, cy + panel_h / 2.0

    canvas.drawRect(skia.Rect.MakeLTRB(px0 - 18, py0 - 18, px1 + 18, py1 + 18), make_paint(PALETTE["gold_dark"]))
    canvas.drawRect(skia.Rect.MakeLTRB(px0 - 10, py0 - 10, px1 + 10, py1 + 10), make_paint(PALETTE["vellum"]))
    canvas.drawRect(skia.Rect.MakeLTRB(px0, py0, px1, py1), make_paint(PALETTE["obsidian"]))

    frieze_h = 110.0
    frieze_pal = [PALETTE["crimson"], PALETTE["porphyry"], PALETTE["gold"], PALETTE["lapis"]]
    draw_sierpinski_frieze(canvas, px0 + frieze_h, py0, px1 - frieze_h, py0, frieze_h, 3, frieze_pal, invert=False)
    draw_sierpinski_frieze(canvas, px1 - frieze_h, py1, px0 + frieze_h, py1, frieze_h, 3, frieze_pal, invert=False)
    draw_sierpinski_frieze(canvas, px0, py1 - frieze_h, px0, py0 + frieze_h, frieze_h, 3, frieze_pal, invert=False)
    draw_sierpinski_frieze(canvas, px1, py0 + frieze_h, px1, py1 - frieze_h, frieze_h, 3, frieze_pal, invert=False)

    for (kx, ky) in [(px0, py0), (px1 - frieze_h, py0), (px0, py1 - frieze_h), (px1 - frieze_h, py1 - frieze_h)]:
        canvas.drawRect(skia.Rect.MakeXYWH(kx, ky, frieze_h, frieze_h), make_paint(PALETTE["porphyry_dk"]))
        canvas.drawRect(skia.Rect.MakeXYWH(kx, ky, frieze_h, frieze_h), make_paint(PALETTE["vellum"], 255, skia.Paint.kStroke_Style, 4.0))
        mx, my = kx + frieze_h / 2.0, ky + frieze_h / 2.0
        r_d = frieze_h * 0.42
        draw_poly(canvas, [(mx, my - r_d), (mx + r_d, my), (mx, my + r_d), (mx - r_d, my)], PALETTE["crimson"], PALETTE["gold"], 3.0)
        canvas.drawCircle(mx, my, r_d * 0.32, make_paint(PALETTE["gold_bright"]))

    ix0, iy0 = px0 + frieze_h + 12, py0 + frieze_h + 12
    ix1, iy1 = px1 - frieze_h - 12, py1 - frieze_h - 12
    canvas.drawRect(skia.Rect.MakeLTRB(ix0 - 12, iy0 - 12, ix1 + 12, iy1 + 12), make_paint(PALETTE["vellum"]))
    draw_equilateral_sierpinski_field(canvas, ix0, iy0, ix1, iy1, side=230.0, depth=3)

    # Exact D4 45-degree square quincunx (dx == dy == 470)
    R_c = 278.0
    R_s = 186.0
    d_sat = 470.0
    satellites = [
        (cx - d_sat, cy - d_sat),
        (cx + d_sat, cy - d_sat),
        (cx + d_sat, cy + d_sat),
        (cx - d_sat, cy + d_sat),
    ]

    draw_quincunx_guilloche(canvas, cx, cy, R_c, satellites, R_s, ribbon_w=38.0)

    draw_cosmati_roundel(
        canvas, cx, cy, R_c,
        core_rgb=PALETTE["porphyry"],
        n_fold=12,
        ring_palette=[PALETTE["crimson"], PALETTE["lapis"], PALETTE["porphyry"]],
    )

    sat_cores = [PALETTE["crimson"], PALETTE["lapis"], PALETTE["crimson"], PALETTE["lapis"]]
    for (sx, sy), core_c in zip(satellites, sat_cores):
        draw_cosmati_roundel(
            canvas, sx, sy, R_s,
            core_rgb=core_c,
            n_fold=8,
            ring_palette=[PALETTE["porphyry"], PALETTE["crimson"], PALETTE["lapis"]],
        )

    canvas.drawRect(
        skia.Rect.MakeLTRB(px0 - 46, py0 - 46, px1 + 46, py1 + 46),
        make_paint(PALETTE["gold_dark"], 110, skia.Paint.kStroke_Style, 2.0),
    )


def main() -> None:
    png_path, svg_path = render_vector_piece("cosmati", draw_cosmati, write_svg=True)
    make_preview_and_crop(png_path, "cosmati", crop_box=(1920, 620, 2720, 1420))
    print("Wrote", png_path, "and", svg_path)


if __name__ == "__main__":
    main()
