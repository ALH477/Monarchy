"""Wallpaper 1: west-east-roses — The 1054 Schism expressed in pure geometry.

Left (Latin West):  D12 Gothic rose window constructed via compass-and-straightedge
                    circle intersections (pointed-arch lancets, inscribed trefoils,
                    geometric Latin cross) in lapis glass and gold leading on near-black.
Right (Greek East): D16 Byzantine rosette laid in concentric andamento courses of
                    individual gold, porphyry, crimson, and vellum mosaic tesserae
                    with deterministic angle/specular jitter.
Seam:               1-D fractional Brownian motion (fBm) fracture separating East and West.
"""
from __future__ import annotations

import math
import numpy as np
import skia
from shapely.geometry import Point, Polygon
from shapely.ops import unary_union

from common import (
    W, H, PALETTE, sk_color, lerp_rgb, clamp_rgb, make_paint,
    shapely_to_skia_path, render_vector_piece, make_preview_and_crop,
    draw_centered_text, OUT_DIR,
)

SEED = 1054


def fbm_fracture(rng: np.random.Generator, n_pts: int = 256, x_mid: float = W / 2.0, amp: float = 34.0) -> tuple[np.ndarray, np.ndarray]:
    """Generate a 1-D fractional Brownian motion (fBm) fracture curve from y=0 to y=H.
    Sums 6 octaves of random-phase harmonics with Hurst exponent H_exp = 0.72,
    tapered slightly near the top and bottom borders.
    """
    ys = np.linspace(0.0, float(H), n_pts)
    t = ys / float(H)
    dx = np.zeros_like(t)
    hurst = 0.72
    for oct_i in range(6):
        freq = 2 ** (oct_i + 1)
        phase = rng.uniform(0.0, 2.0 * math.pi)
        weight = (0.5 ** (hurst * oct_i))
        dx += weight * np.sin(2.0 * math.pi * freq * t + phase)
    # Normalize and apply subtle random-walk drift
    dx = dx / (np.max(np.abs(dx)) + 1e-9) * amp
    # Keep ends near center
    envelope = np.sin(math.pi * t) ** 0.35
    xs = x_mid + dx * (0.25 + 0.75 * envelope)
    return xs, ys


def build_pointed_petal(cx: float, cy: float, angle: float, r_in: float, r_out: float, half_span_deg: float, arc_ratio: float = 1.65) -> Polygon:
    """Compass-and-straightedge pointed-arch petal in polar sector [angle - d, angle + d].
    Constructed as the intersection of two circles whose centers lie symmetrically
    perpendicular to the radial axis, clipped to the outer annulus [r_in, r_out].
    """
    # Build in local coordinates along +x axis, then rotate by angle
    r_mid = 0.5 * (r_in + r_out)
    half_chord = r_mid * math.sin(math.radians(half_span_deg))
    # Two circles of radius R_arc passing near (r_out, 0) and (r_in, +-half_chord)
    # Place centers at (r_in + 0.32*(r_out-r_in), +-offset)
    arch_span = 2.0 * half_chord
    r_arc = max(arch_span * arc_ratio, (r_out - r_in) * 0.78)
    # Distance from apex (r_out, 0) to center (x_c, y_c) equals r_arc
    x_c = r_in + 0.25 * (r_out - r_in)
    dx_apex = r_out - x_c
    if r_arc <= dx_apex + 1.0:
        r_arc = dx_apex + 12.0
    y_c = math.sqrt(r_arc * r_arc - dx_apex * dx_apex)

    c1 = Point(x_c, y_c).buffer(r_arc, quad_segs=48)
    c2 = Point(x_c, -y_c).buffer(r_arc, quad_segs=48)
    vesica = c1.intersection(c2)

    # Clip to radial annulus [r_in, r_out]
    outer_disk = Point(0.0, 0.0).buffer(r_out, quad_segs=64)
    inner_disk = Point(0.0, 0.0).buffer(r_in, quad_segs=64)
    annulus = outer_disk.difference(inner_disk)
    petal_local = vesica.intersection(annulus)

    if petal_local.is_empty:
        return Polygon()

    # Rotate and translate to (cx, cy)
    ca, sa = math.cos(angle), math.sin(angle)

    def xform(coords):
        return [(cx + x * ca - y * sa, cy + x * sa + y * ca) for x, y in coords]

    if petal_local.geom_type == "MultiPolygon":
        petal_local = max(petal_local.geoms, key=lambda g: g.area)
    return Polygon(xform(petal_local.exterior.coords), [xform(r.coords) for r in petal_local.interiors])


def build_trefoil(cx: float, cy: float, r_outer: float, base_angle: float) -> Polygon:
    """Compass construction of an inscribed trefoil: union of three mutually tangent
    circles of radius r_f = r_outer / (1 + 2/sqrt(3)) inscribed in a circle of radius r_outer.
    """
    r_f = r_outer / (1.0 + 2.0 / math.sqrt(3.0))
    d = r_outer - r_f
    lobes = []
    for k in range(3):
        a = base_angle + k * (2.0 * math.pi / 3.0)
        lobes.append(Point(cx + d * math.cos(a), cy + d * math.sin(a)).buffer(r_f * 1.06, quad_segs=32))
    # Add small central disk to unify
    lobes.append(Point(cx, cy).buffer(r_f * 0.65, quad_segs=24))
    return unary_union(lobes)


def build_latin_cross(cx: float, cy: float, radius: float) -> Polygon:
    """Geometrically proportioned Latin cross inscribed in a central oculus of given radius.
    Vertical shaft: 1.52*R tall, horizontal beam: 1.04*R wide, placed at 1/3 down from top.
    """
    arm_w = radius * 0.19
    top_y = cy - radius * 0.74
    bot_y = cy + radius * 0.80
    cross_y = cy - radius * 0.18
    half_x = radius * 0.54

    vert = Polygon([
        (cx - arm_w / 2, top_y), (cx + arm_w / 2, top_y),
        (cx + arm_w / 2, bot_y), (cx - arm_w / 2, bot_y),
    ])
    horiz = Polygon([
        (cx - half_x, cross_y - arm_w / 2), (cx + half_x, cross_y - arm_w / 2),
        (cx + half_x, cross_y + arm_w / 2), (cx - half_x, cross_y + arm_w / 2),
    ])
    return unary_union([vert, horiz])


def draw_west_rose(canvas: skia.Canvas, cx: float, cy: float, R: float) -> None:
    """Draw the D12 Gothic rose window on the left half."""
    # Subtle radial lapis glow behind the rose
    glow_shader = skia.GradientShader.MakeRadial(
        center=(cx, cy),
        radius=R * 1.28,
        colors=[sk_color(PALETTE["lapis_deep"], 115), sk_color(PALETTE["near_black"], 0)],
        positions=[0.0, 1.0],
    )
    p_glow = skia.Paint(Shader=glow_shader, AntiAlias=True)
    canvas.drawCircle(cx, cy, R * 1.28, p_glow)

    # Outer stone/gold frame rings
    canvas.drawCircle(cx, cy, R, make_paint(PALETTE["obsidian"]))
    canvas.drawCircle(cx, cy, R, make_paint(PALETTE["gold_dark"], 255, skia.Paint.kStroke_Style, 14.0))
    canvas.drawCircle(cx, cy, R - 16, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 4.5))
    canvas.drawCircle(cx, cy, R - 34, make_paint(PALETTE["gold_dark"], 210, skia.Paint.kStroke_Style, 3.0))

    # Deep lapis background glass inside the rose
    glass_shader = skia.GradientShader.MakeRadial(
        center=(cx, cy),
        radius=R - 34,
        colors=[sk_color(PALETTE["lapis_deep"], 255), sk_color((14, 24, 38), 255)],
        positions=[0.0, 1.0],
    )
    canvas.drawCircle(cx, cy, R - 34, skia.Paint(Shader=glass_shader, AntiAlias=True))

    # Outer bead ring: 48 small gold circles along R - 25
    for k in range(48):
        a = k * (2.0 * math.pi / 48.0)
        bx = cx + (R - 25) * math.cos(a)
        by = cy + (R - 25) * math.sin(a)
        canvas.drawCircle(bx, by, 4.0, make_paint(PALETTE["gold_bright"], 200))

    # Radii of concentric tracery zones
    r_core = R * 0.21
    r_inner_end = R * 0.49
    r_outer_start = R * 0.51
    r_outer_end = R * 0.915

    # Faint compass construction rings
    for rr in (r_core, r_inner_end, r_outer_start, r_outer_end):
        canvas.drawCircle(cx, cy, rr, make_paint(PALETTE["gold_dark"], 130, skia.Paint.kStroke_Style, 2.5))

    # --- Outer ring: 12 pointed-arch lancets + 12 spandrel oculi with trefoils ---
    n = 12
    for k in range(n):
        a = k * (2.0 * math.pi / n) - math.pi / 2.0
        petal = build_pointed_petal(cx, cy, a, r_outer_start, r_outer_end, half_span_deg=12.4, arc_ratio=1.55)
        if not petal.is_empty:
            # Stained-glass radial gradient per petal
            px_in = cx + r_outer_start * math.cos(a)
            py_in = cy + r_outer_start * math.sin(a)
            px_out = cx + r_outer_end * math.cos(a)
            py_out = cy + r_outer_end * math.sin(a)
            c_in = PALETTE["lapis_bright"] if (k % 2 == 0) else PALETTE["lapis"]
            c_out = PALETTE["lapis_deep"] if (k % 2 == 0) else PALETTE["crimson_dark"]
            sh = skia.GradientShader.MakeLinear(
                points=[(px_in, py_in), (px_out, py_out)],
                colors=[sk_color(c_in, 245), sk_color(c_out, 245)],
            )
            path = shapely_to_skia_path(petal)
            canvas.drawPath(path, skia.Paint(Shader=sh, AntiAlias=True))

            # Inner recessed glass pane (offset inward for double-mullion Gothic depth)
            inner_pane = petal.buffer(-13.0)
            if not inner_pane.is_empty:
                ip_path = shapely_to_skia_path(inner_pane)
                c_hi = PALETTE["lapis_bright"] if (k % 2 == 0) else PALETTE["crimson"]
                canvas.drawPath(ip_path, make_paint(c_hi, 120))
                canvas.drawPath(ip_path, make_paint(PALETTE["gold_dark"], 180, skia.Paint.kStroke_Style, 2.2))

            # Gold leading outline
            canvas.drawPath(path, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 6.5))

            # Inscribed trefoil near the head of each outer lancet
            r_tf_center = r_outer_start + 0.67 * (r_outer_end - r_outer_start)
            tf_cx = cx + r_tf_center * math.cos(a)
            tf_cy = cy + r_tf_center * math.sin(a)
            tf_r = R * 0.056
            tf_poly = build_trefoil(tf_cx, tf_cy, tf_r, a)
            tf_path = shapely_to_skia_path(tf_poly)
            tf_col = PALETTE["crimson"] if (k % 2 == 0) else PALETTE["lapis_bright"]
            canvas.drawPath(tf_path, make_paint(tf_col, 230))
            canvas.drawPath(tf_path, make_paint(PALETTE["gold_bright"], 255, skia.Paint.kStroke_Style, 3.6))

            # Central mullion shaft from r_outer_start to trefoil base
            m_x1 = cx + (r_outer_start + 8) * math.cos(a)
            m_y1 = cy + (r_outer_start + 8) * math.sin(a)
            m_x2 = cx + (r_tf_center - tf_r * 0.95) * math.cos(a)
            m_y2 = cy + (r_tf_center - tf_r * 0.95) * math.sin(a)
            canvas.drawLine(m_x1, m_y1, m_x2, m_y2, make_paint(PALETTE["gold"], 230, skia.Paint.kStroke_Style, 3.2))

        # Spandrel oculus halfway between petals k and k+1
        a_sp = a + math.pi / n
        r_sp = R * 0.835
        sp_cx = cx + r_sp * math.cos(a_sp)
        sp_cy = cy + r_sp * math.sin(a_sp)
        sp_r = R * 0.056
        canvas.drawCircle(sp_cx, sp_cy, sp_r, make_paint(PALETTE["crimson"], 235))
        canvas.drawCircle(sp_cx, sp_cy, sp_r, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 4.5))
        # Tiny trefoil inside spandrel oculus
        sp_tf = build_trefoil(sp_cx, sp_cy, sp_r * 0.78, a_sp + math.pi)
        sp_tf_path = shapely_to_skia_path(sp_tf)
        canvas.drawPath(sp_tf_path, make_paint(PALETTE["gold_bright"], 200, skia.Paint.kStroke_Style, 2.2))

    # --- Inner ring: 12 pointed lancets ---
    for k in range(n):
        a = k * (2.0 * math.pi / n) - math.pi / 2.0 + math.pi / n
        petal = build_pointed_petal(cx, cy, a, r_core + 10, r_inner_end, half_span_deg=10.6, arc_ratio=1.75)
        if not petal.is_empty:
            path = shapely_to_skia_path(petal)
            col = PALETTE["crimson"] if (k % 2 == 0) else PALETTE["lapis_bright"]
            canvas.drawPath(path, make_paint(col, 230))
            canvas.drawPath(path, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 5.2))
            # Small jewel circle inside each inner petal
            r_j = r_core + 0.62 * (r_inner_end - r_core)
            canvas.drawCircle(
                cx + r_j * math.cos(a), cy + r_j * math.sin(a),
                R * 0.022, make_paint(PALETTE["gold_bright"], 220),
            )

    # Ring divider moulding between inner and outer zones
    canvas.drawCircle(cx, cy, r_inner_end + 8, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 7.0))
    canvas.drawCircle(cx, cy, r_inner_end + 8, make_paint(PALETTE["obsidian"], 255, skia.Paint.kStroke_Style, 2.2))

    # --- Central Oculus with geometric Latin Cross ---
    canvas.drawCircle(cx, cy, r_core + 8, make_paint(PALETTE["obsidian"]))
    canvas.drawCircle(cx, cy, r_core, make_paint(PALETTE["lapis_deep"]))
    # Subtle 12-ray sunburst lines behind the cross
    for k in range(12):
        a = k * (2.0 * math.pi / 12.0)
        canvas.drawLine(
            cx, cy,
            cx + (r_core - 6) * math.cos(a), cy + (r_core - 6) * math.sin(a),
            make_paint(PALETTE["gold_dark"], 110, skia.Paint.kStroke_Style, 1.8),
        )
    cross_poly = build_latin_cross(cx, cy, r_core)
    cross_path = shapely_to_skia_path(cross_poly)
    canvas.drawPath(cross_path, make_paint(PALETTE["gold"], 255))
    canvas.drawPath(cross_path, make_paint(PALETTE["vellum"], 220, skia.Paint.kStroke_Style, 2.5))
    canvas.drawCircle(cx, cy, r_core, make_paint(PALETTE["gold"], 255, skia.Paint.kStroke_Style, 7.5))
    canvas.drawCircle(cx, cy, r_core + 10, make_paint(PALETTE["gold_dark"], 220, skia.Paint.kStroke_Style, 3.0))


def classify_east_rosette(r_norm: float, theta: float) -> str:
    """Exact D16 geometric classification of a point (r_norm in [0, 1], theta)
    in the 16-fold Byzantine mosaic rosette.
    """
    # Central Greek cross medallion (r_norm <= 0.22)
    if r_norm <= 0.22:
        # Geometric Greek cross: equal arms with subtle flared terminals
        x = r_norm * math.cos(theta)
        y = r_norm * math.sin(theta)
        arm_half = 0.036 + 0.095 * (max(abs(x), abs(y)) ** 2) * 3.2
        in_v = (abs(x) <= arm_half) and (abs(y) <= 0.165)
        in_h = (abs(y) <= arm_half) and (abs(x) <= 0.165)
        if in_v or in_h:
            return "vellum_gold"
        if r_norm >= 0.195:
            return "gold_bright"
        return "crimson"

    # Inner guilloche / bead ring
    if r_norm <= 0.27:
        wave = math.sin(16.0 * theta)
        return "gold_bright" if wave > -0.15 else "porphyry_dk"

    # First 16-fold star-petal band: r in (0.27, 0.56]
    # Polar rose curve r_star(theta) = 0.415 + 0.125 * cos(16 * theta)
    if r_norm <= 0.58:
        r_star = 0.425 + 0.125 * math.cos(16.0 * theta)
        r_inner_star = 0.375 + 0.075 * math.cos(16.0 * theta + math.pi)
        if abs(r_norm - r_star) < 0.022:
            return "vellum_gold"
        if r_norm < r_star:
            if r_norm < r_inner_star:
                return "crimson"
            return "gold"
        return "porphyry"

    # Middle 16-fold interlace wave ring: r in (0.58, 0.68]
    if r_norm <= 0.69:
        w1 = 0.635 + 0.038 * math.sin(16.0 * theta)
        w2 = 0.635 - 0.038 * math.sin(16.0 * theta)
        if abs(r_norm - w1) < 0.017 or abs(r_norm - w2) < 0.017:
            return "gold_bright"
        return "porphyry_dk"

    # Outer 16-fold petal arcade: r in (0.69, 0.92]
    if r_norm <= 0.93:
        # 16 pointed Byzantine scallops using |cos(8 * theta)|
        r_scallop = 0.72 + 0.185 * (abs(math.cos(8.0 * theta)) ** 0.75)
        r_inner_sc = 0.71 + 0.115 * (abs(math.cos(8.0 * theta)) ** 0.85)
        if abs(r_norm - r_scallop) < 0.020:
            return "gold_bright"
        if r_norm < r_scallop:
            if r_norm < r_inner_sc:
                return "crimson" if (int((theta + math.pi) / (math.pi / 8.0)) % 2 == 0) else "porphyry"
            return "gold"
        return "porphyry_dk"

    # Outer mosaic border ring
    if r_norm <= 0.965:
        return "gold_bright" if (int((theta + math.pi) / (math.pi / 16.0)) % 2 == 0) else "crimson"
    return "gold"


def draw_east_rosette(canvas: skia.Canvas, cx: float, cy: float, R: float, rng: np.random.Generator) -> None:
    """Draw the D16 Byzantine mosaic rosette in concentric andamento courses of individual tesserae."""
    # Subtle warm gold-porphyry ambient glow
    glow_shader = skia.GradientShader.MakeRadial(
        center=(cx, cy),
        radius=R * 1.25,
        colors=[sk_color(PALETTE["porphyry"], 130), sk_color(PALETTE["porphyry_dk"], 0)],
        positions=[0.0, 1.0],
    )
    canvas.drawCircle(cx, cy, R * 1.25, skia.Paint(Shader=glow_shader, AntiAlias=True))

    # Dark mortar backing disk
    canvas.drawCircle(cx, cy, R + 8, make_paint((26, 12, 21)))

    # Concentric andamento rings of rectangular tesserae
    tile_h = 13.5  # radial thickness
    gap = 2.6
    step_r = tile_h + gap

    # Directional light vector for gold-glass specular variation (top-left)
    light_dir = np.array([-0.55, -0.65, 0.52])
    light_dir /= np.linalg.norm(light_dir)

    base_colors = {
        "gold":        PALETTE["gold"],
        "gold_bright": PALETTE["gold_bright"],
        "vellum_gold": PALETTE["vellum"],
        "crimson":     PALETTE["crimson"],
        "porphyry":    PALETTE["porphyry"],
        "porphyry_dk": PALETTE["porphyry_dk"],
    }

    # Center keystone tessera
    canvas.drawCircle(cx, cy, 8.0, make_paint(PALETTE["vellum"]))

    r = step_r * 0.85
    ring_idx = 0
    while r < R - 2.0:
        circumference = 2.0 * math.pi * r
        tile_w = 14.5 if r > 120 else 11.5
        n_tiles = max(8, int(round(circumference / (tile_w + gap))))
        d_theta = 2.0 * math.pi / n_tiles
        # Alternate half-step brick stagger
        theta0 = (0.5 * d_theta) if (ring_idx % 2 == 1) else 0.0
        actual_w = (circumference / n_tiles) - gap

        for i in range(n_tiles):
            theta = theta0 + i * d_theta
            tx = cx + r * math.cos(theta)
            ty = cy + r * math.sin(theta)
            r_norm = r / R
            cls = classify_east_rosette(r_norm, theta)
            base = base_colors[cls]

            # Deterministic per-tessera surface tilt -> specular gold shimmer
            tilt_x = rng.normal(0.0, 0.18)
            tilt_y = rng.normal(0.0, 0.18)
            normal = np.array([tilt_x, tilt_y, 1.0])
            normal /= np.linalg.norm(normal)
            ndotl = float(np.dot(normal, light_dir))
            # Map ndotl to brightness factor
            if cls in ("gold", "gold_bright"):
                factor = 0.82 + 0.38 * max(0.0, ndotl) + rng.uniform(-0.05, 0.06)
            else:
                factor = 0.86 + 0.24 * max(0.0, ndotl) + rng.uniform(-0.04, 0.04)

            col = clamp_rgb(base[0] * factor, base[1] * factor, base[2] * factor)
            # Small angle jitter in radians
            ang_deg = math.degrees(theta) + 90.0 + float(rng.uniform(-2.4, 2.4))

            canvas.save()
            canvas.translate(tx, ty)
            canvas.rotate(ang_deg)
            rect = skia.Rect.MakeXYWH(-actual_w * 0.5, -tile_h * 0.5, actual_w, tile_h)
            canvas.drawRoundRect(rect, 1.6, 1.6, make_paint(col))
            # Subtle specular highlight edge on gold tesserae
            if cls in ("gold", "gold_bright") and factor > 1.04:
                canvas.drawLine(
                    -actual_w * 0.42, -tile_h * 0.38,
                    actual_w * 0.42, -tile_h * 0.38,
                    make_paint(PALETTE["gold_pale"], 110, skia.Paint.kStroke_Style, 1.2),
                )
            canvas.restore()

        r += step_r
        ring_idx += 1

    # Subtle outer gold mosaic fillet ring
    canvas.drawCircle(cx, cy, R + 8, make_paint(PALETTE["gold_dark"], 200, skia.Paint.kStroke_Style, 3.5))


def draw_west_east_roses(canvas: skia.Canvas) -> None:
    rng = np.random.default_rng(SEED)
    xs, ys = fbm_fracture(rng, n_pts=300, x_mid=W / 2.0, amp=36.0)

    # Build left and right half clip paths along the fBm fracture
    left_path = skia.Path()
    left_path.moveTo(0, 0)
    for x, y in zip(xs, ys):
        left_path.lineTo(float(x), float(y))
    left_path.lineTo(0, H)
    left_path.close()

    right_path = skia.Path()
    right_path.moveTo(W, 0)
    for x, y in zip(xs, ys):
        right_path.lineTo(float(x), float(y))
    right_path.lineTo(W, H)
    right_path.close()

    # Fill left ground (West: near-black with deep lapis undertone)
    canvas.save()
    canvas.clipPath(left_path, doAntiAlias=True)
    left_bg = skia.GradientShader.MakeRadial(
        center=(W * 0.25, H * 0.505),
        radius=1450,
        colors=[sk_color((22, 26, 34), 255), sk_color(PALETTE["near_black"], 255)],
    )
    canvas.drawRect(skia.Rect.MakeWH(W, H), skia.Paint(Shader=left_bg))
    draw_west_rose(canvas, cx=W * 0.25, cy=H * 0.51, R=770.0)
    canvas.restore()

    # Fill right ground (East: imperial porphyry dark gradient)
    canvas.save()
    canvas.clipPath(right_path, doAntiAlias=True)
    right_bg = skia.GradientShader.MakeRadial(
        center=(W * 0.75, H * 0.505),
        radius=1450,
        colors=[sk_color(PALETTE["porphyry_dk"], 255), sk_color((28, 12, 22), 255)],
    )
    canvas.drawRect(skia.Rect.MakeWH(W, H), skia.Paint(Shader=right_bg))
    draw_east_rosette(canvas, cx=W * 0.75, cy=H * 0.51, R=770.0, rng=rng)
    canvas.restore()

    # Draw the 1054 fBm fracture seam: dark fissure + subtle crimson/gold hairline edges
    seam_path = skia.Path()
    seam_path.moveTo(float(xs[0]), float(ys[0]))
    for x, y in zip(xs[1:], ys[1:]):
        seam_path.lineTo(float(x), float(y))

    canvas.drawPath(seam_path, make_paint(PALETTE["obsidian"], 235, skia.Paint.kStroke_Style, 9.0))
    canvas.drawPath(seam_path, make_paint(PALETTE["crimson"], 120, skia.Paint.kStroke_Style, 4.5))
    canvas.drawPath(seam_path, make_paint(PALETTE["gold"], 210, skia.Paint.kStroke_Style, 1.8))

    # Subtle dark medallion behind MLIV so the fracture pauses cleanly around the date
    mx = float(xs[-14])
    my = float(H - 82)
    pill = skia.Rect.MakeXYWH(mx - 105, my - 30, 210, 56)
    canvas.drawRoundRect(pill, 28, 28, make_paint(PALETTE["near_black"], 235))
    canvas.drawRoundRect(pill, 28, 28, make_paint(PALETTE["gold_dark"], 140, skia.Paint.kStroke_Style, 1.5))
    draw_centered_text(
        canvas, "MLIV", cx=mx, cy=float(H - 68),
        size=40.0, rgb=PALETTE["gold"], alpha=225, letter_spacing=11.0,
    )


def main() -> None:
    # Note: write_svg=False for this piece because the right half has ~14,000 individual tesserae
    # which would bloat SVG; wait — let's check size, or render raster PNG cleanly (the prompt says
    # "a raster-only output is fine for the mosaics").
    png_path, _ = render_vector_piece("west-east-roses", draw_west_east_roses, write_svg=False)
    # Also make a crop centered on the seam + both roses
    make_preview_and_crop(png_path, "west-east-roses", crop_box=(1520, 680, 2320, 1480))
    print("Wrote", png_path)


if __name__ == "__main__":
    main()
