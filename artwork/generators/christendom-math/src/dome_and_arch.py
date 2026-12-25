"""Wallpaper 4: dome-and-arch — Minimal gold architectural line geometry on near-black.

Left (Latin West):  Nested equilateral Gothic pointed arches (each constructed strictly
                    as two circular arcs of radius R = span centered at opposite springing
                    points), faint compass construction circles, and an inscribed Gothic
                    bar-tracery lancet window (two subordinate lancets + tangent oculus
                    solved analytically + inscribed quatrefoil).
Right (Greek East): True 3D perspective projection of a Byzantine hemispherical dome
                    (32 meridian ribs, latitude parallels, 24-window clerestory drum ring)
                    resting on four exact spherical-triangle pendentives (intersection of
                    sphere of radius R*sqrt(2) with a square plan and horizontal tangent
                    planes) and four great semicircular arches, with depth-cued hidden lines.
"""
from __future__ import annotations

import math
import numpy as np
import skia

from common import (
    W, H, PALETTE, sk_color, make_paint, render_vector_piece, make_preview_and_crop,
    draw_centered_text,
)

SEED = 1054


def equilateral_arch_path(cx: float, y_spring: float, span: float, y_base: float | None = None, n_pts: int = 80) -> skia.Path:
    """Equilateral pointed arch: two circular arcs of radius R = span centered at
    the opposite springing points (cx - span/2, y_spring) and (cx + span/2, y_spring),
    meeting at the apex (cx, y_spring - span * sqrt(3) / 2).
    """
    half = span * 0.5
    R = span
    x_left = cx - half
    x_right = cx + half

    path = skia.Path()
    if y_base is not None:
        path.moveTo(x_left, y_base)
        path.lineTo(x_left, y_spring)
    else:
        path.moveTo(x_left, y_spring)

    # Left arc: centered at (x_right, y_spring), angle from pi (left springing) to 2*pi/3 (apex)
    for i in range(1, n_pts + 1):
        a = math.pi - (math.pi / 3.0) * (i / n_pts)
        path.lineTo(x_right + R * math.cos(a), y_spring - R * math.sin(a))

    # Right arc: centered at (x_left, y_spring), angle from pi/3 (apex) to 0 (right springing)
    for i in range(1, n_pts + 1):
        a = (math.pi / 3.0) * (1.0 - i / n_pts)
        path.lineTo(x_left + R * math.cos(a), y_spring - R * math.sin(a))

    if y_base is not None:
        path.lineTo(x_right, y_base)
    return path


def draw_west_gothic(canvas: skia.Canvas, cx: float, y_base: float) -> None:
    """Draw the nested equilateral Gothic arches, compass construction lines, and bar-tracery window."""
    y_spring = y_base - 600.0
    outer_span = 920.0

    # Faint compass construction circles for the outermost equilateral arch
    # Centered at (cx - outer_span/2, y_spring) and (cx + outer_span/2, y_spring), radius = outer_span
    dash = skia.DashPathEffect.Make([10.0, 12.0], 0.0)
    p_const = make_paint(PALETTE["lapis_bright"], 62, skia.Paint.kStroke_Style, 1.4)
    p_const.setPathEffect(dash)
    canvas.drawCircle(cx - outer_span * 0.5, y_spring, outer_span, p_const)
    canvas.drawCircle(cx + outer_span * 0.5, y_spring, outer_span, p_const)

    # Vertical symmetry axis and springing-line construction hairlines
    p_axis = make_paint(PALETTE["gold_dark"], 55, skia.Paint.kStroke_Style, 1.2)
    p_axis.setPathEffect(dash)
    apex_y = y_spring - outer_span * math.sqrt(3.0) / 2.0
    canvas.drawLine(cx, apex_y - 90, cx, y_base + 50, p_axis)
    canvas.drawLine(cx - outer_span * 0.62, y_spring, cx + outer_span * 0.62, y_spring, p_axis)

    # Small compass center crosshairs at the two springing points
    for sx in (cx - outer_span * 0.5, cx + outer_span * 0.5):
        canvas.drawCircle(sx, y_spring, 5.0, make_paint(PALETTE["gold"], 180, skia.Paint.kStroke_Style, 1.6))

    # Nested sequence of 5 receding equilateral arches (Gothic portal/archivolt mouldings)
    spans = [outer_span, outer_span * 0.89, outer_span * 0.78, outer_span * 0.67, outer_span * 0.56]
    widths = [4.0, 2.8, 2.2, 2.0, 3.2]
    alphas = [245, 200, 165, 145, 235]

    for sp, sw, al in zip(spans, widths, alphas):
        arch = equilateral_arch_path(cx, y_spring, sp, y_base=y_base)
        canvas.drawPath(arch, make_paint(PALETTE["gold"], al, skia.Paint.kStroke_Style, sw))

    # Subtle capital moldings at springing line
    for side in (-1.0, 1.0):
        x_in = cx + side * spans[-1] * 0.5
        x_out = cx + side * spans[0] * 0.5
        canvas.drawLine(x_in - side * 12, y_spring, x_out + side * 14, y_spring, make_paint(PALETTE["gold_bright"], 210, skia.Paint.kStroke_Style, 2.6))
        canvas.drawLine(x_in - side * 8, y_spring + 14, x_out + side * 10, y_spring + 14, make_paint(PALETTE["gold_dark"], 170, skia.Paint.kStroke_Style, 1.6))

    # --- Inner Bar-Tracery Window inside the innermost arch (span S = spans[-1]) ---
    S = spans[-1]
    sub_span = S * 0.5  # Two subordinate equilateral lancets side-by-side
    for side in (-1.0, 1.0):
        scx = cx + side * (sub_span * 0.5)
        sub_arch = equilateral_arch_path(scx, y_spring, sub_span, y_base=y_base)
        canvas.drawPath(sub_arch, make_paint(PALETTE["gold_bright"], 225, skia.Paint.kStroke_Style, 2.4))
        # Inner bevel line of each lancet
        sub_in = equilateral_arch_path(scx, y_spring, sub_span - 24.0, y_base=y_base - 12)
        canvas.drawPath(sub_in, make_paint(PALETTE["gold_dark"], 160, skia.Paint.kStroke_Style, 1.3))

        # Inscribed trefoil cusp near the head of each subordinate lancet
        tf_cy = y_spring - sub_span * 0.44
        tf_r = sub_span * 0.16
        r_lobe = tf_r / (1.0 + 2.0 / math.sqrt(3.0))
        d_lobe = tf_r - r_lobe
        for k in range(3):
            a = -math.pi / 2.0 + k * (2.0 * math.pi / 3.0)
            canvas.drawCircle(
                scx + d_lobe * math.cos(a), tf_cy + d_lobe * math.sin(a),
                r_lobe, make_paint(PALETTE["gold"], 195, skia.Paint.kStroke_Style, 1.7),
            )

    # Central mullion shaft
    canvas.drawLine(cx, y_spring, cx, y_base, make_paint(PALETTE["gold_bright"], 230, skia.Paint.kStroke_Style, 2.6))

    # --- Analytical Apollonius-tangent Oculus in the spandrel above the two lancets ---
    # Outer arch right-side circle: center at (cx - S/2, y_spring), radius R_o = S.
    # Inner right lancet outer circle: center at (cx, y_spring), radius R_i = S/2.
    # Find circle on symmetry axis (cx, y_spring - h_o) with radius r_o tangent internally to outer arch
    # and externally to both subordinate lancets:
    #   (1) Distance to (cx - S/2, y_spring) = S - r_o   =>  (S/2)^2 + h_o^2 = (S - r_o)^2
    #   (2) Distance to (cx, y_spring)       = S/2 + r_o =>  h_o = S/2 + r_o
    # Solving (1) & (2):
    #   S^2/4 + (S/2 + r_o)^2 = (S - r_o)^2
    #   S^2/4 + S^2/4 + S*r_o + r_o^2 = S^2 - 2*S*r_o + r_o^2
    #   3*S*r_o = S^2/2   =>   r_o = S / 6,   h_o = 2*S / 3 !
    # (Classic medieval master-mason exact theorem: the oculus radius is exactly 1/6 of the span!)
    r_o = S / 6.0
    h_o = (2.0 * S) / 3.0
    oc_y = y_spring - h_o

    canvas.drawCircle(cx, oc_y, r_o, make_paint(PALETTE["gold_bright"], 245, skia.Paint.kStroke_Style, 3.0))
    canvas.drawCircle(cx, oc_y, r_o - 9.0, make_paint(PALETTE["gold_dark"], 180, skia.Paint.kStroke_Style, 1.4))

    # Inscribed Quatrefoil inside the oculus: 4 mutually tangent circles of radius r_q = r_in / (1 + sqrt(2))
    r_in_q = r_o - 11.0
    r_q = r_in_q / (1.0 + math.sqrt(2.0))
    d_q = r_in_q - r_q
    for k in range(4):
        a = k * (math.pi / 2.0) + math.pi / 4.0
        canvas.drawCircle(
            cx + d_q * math.cos(a), oc_y + d_q * math.sin(a),
            r_q, make_paint(PALETTE["gold"], 225, skia.Paint.kStroke_Style, 2.0),
        )
    canvas.drawCircle(cx, oc_y, d_q - r_q * 0.45, make_paint(PALETTE["vellum"], 160, skia.Paint.kStroke_Style, 1.4))

    # Subtle gothic pointed-arch base plinth lines
    canvas.drawLine(cx - outer_span * 0.56, y_base, cx + outer_span * 0.56, y_base, make_paint(PALETTE["gold"], 220, skia.Paint.kStroke_Style, 3.0))


def project_3d(pts: np.ndarray, cx: float, cy_origin: float, pitch_deg: float = 11.0, yaw_deg: float = 22.0, cam_dist: float = 3400.0) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """True 3D perspective projection of Nx3 world points (x right, y depth, z up)
    to 2D screen coordinates (sx, sy) and camera-space depth z_cam (for hidden-line cueing).
    """
    yaw = math.radians(yaw_deg)
    pitch = math.radians(pitch_deg)
    cy, sy = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)

    x, y, z = pts[:, 0], pts[:, 1], pts[:, 2]
    # Rotate around vertical z-axis by yaw
    x1 = x * cy - y * sy
    y1 = x * sy + y * cy
    z1 = z
    # Pitch camera upward (tilt world around x-axis)
    y2 = y1 * cp + z1 * sp
    z2 = -y1 * sp + z1 * cp

    # Perspective divide (camera sits at y = -cam_dist looking toward +y)
    depth = cam_dist + y2
    scale = cam_dist / np.maximum(depth, 100.0)
    sx = cx + x1 * scale
    sy_scr = cy_origin - z2 * scale
    return sx, sy_scr, y2


def draw_3d_curve(
    canvas: skia.Canvas,
    pts: np.ndarray,
    cx: float, cy_origin: float,
    front_rgb: tuple[int, int, int],
    back_rgb: tuple[int, int, int],
    stroke_w: float,
    front_alpha: int = 235,
    back_alpha: int = 58,
    yaw_deg: float = 22.0,
    pitch_deg: float = 11.0,
) -> None:
    """Draw a 3D polyline with per-segment depth cueing (front segments bright, back segments muted)."""
    sx, sy, depth = project_3d(pts, cx, cy_origin, pitch_deg=pitch_deg, yaw_deg=yaw_deg)
    for i in range(len(pts) - 1):
        d_mid = 0.5 * (depth[i] + depth[i + 1])
        is_front = d_mid <= 15.0
        rgb = front_rgb if is_front else back_rgb
        alpha = front_alpha if is_front else back_alpha
        w = stroke_w if is_front else max(0.85, stroke_w * 0.62)
        canvas.drawLine(float(sx[i]), float(sy[i]), float(sx[i + 1]), float(sy[i + 1]),
                        make_paint(rgb, alpha, skia.Paint.kStroke_Style, w))


def draw_east_dome(canvas: skia.Canvas, cx: float, y_base: float) -> None:
    """Draw the 3D-projected Byzantine hemispherical dome on four spherical-triangle pendentives."""
    R = 455.0          # Dome hemisphere radius
    # Square bay half-side a = R / sqrt(2) so the dome's base circle of radius R is inscribed
    # in the square bay's circumscribed sphere of radius R_p = R * sqrt(2)!
    # Wait: for a dome of radius R inscribed in a square of side 2a, a = R, and the pendentive
    # sphere has radius R_p = a * sqrt(2) = R * sqrt(2), so at the base of the dome (z = R):
    # horizontal slice of sphere R_p has radius sqrt(R_p^2 - z^2) = R when z = R!
    # And the four vertical walls x = +-R, y = +-R intersect the sphere R_p in four great
    # semicircular arches of radius R centered at (+-R, 0, 0) and (0, +-R, 0)!
    # That's the EXACT mathematical geometry of Hagia Sophia's pendentives!
    R_p = R * math.sqrt(2.0)
    z_drum_base = R            # Top of pendentives = base of dome drum
    z_pier_bot = -340.0        # Ground horizon level in 3D world coords
    # Map z = z_pier_bot to y_base on screen
    cy_origin = y_base + z_pier_bot

    yaw_deg = 24.0
    pitch_deg = 10.5

    # Faint 2D compass reference circle behind the dome
    dash = skia.DashPathEffect.Make([10.0, 12.0], 0.0)
    p_ref = make_paint(PALETTE["porphyry_lit"], 65, skia.Paint.kStroke_Style, 1.4)
    p_ref.setPathEffect(dash)
    _, dome_cy_scr, _ = project_3d(np.array([[0.0, 0.0, z_drum_base]]), cx, cy_origin, pitch_deg, yaw_deg)
    canvas.drawCircle(cx, float(dome_cy_scr[0]), R * 1.03, p_ref)
    canvas.drawLine(cx, float(dome_cy_scr[0]) - R - 110, cx, y_base + 50, p_ref)

    # 1. Four vertical corner piers from z_pier_bot to z = 0 (springing of great arches)
    corners = [(-R, -R), (R, -R), (R, R), (-R, R)]
    for x0, y0 in corners:
        pier = np.array([[x0, y0, z_pier_bot], [x0, y0, 0.0]])
        draw_3d_curve(canvas, pier, cx, cy_origin, PALETTE["gold"], PALETTE["gold_dark"], 2.8, 225, 110, yaw_deg, pitch_deg)
        # Double pier fluting line slightly inset
        pier_in = np.array([[x0 * 0.94, y0 * 0.94, z_pier_bot], [x0 * 0.94, y0 * 0.94, 0.0]])
        draw_3d_curve(canvas, pier_in, cx, cy_origin, PALETTE["gold_dark"], PALETTE["porphyry"], 1.4, 155, 45, yaw_deg, pitch_deg)

    # Square plan base lines at ground level
    for i in range(4):
        x0, y0 = corners[i]
        x1, y1 = corners[(i + 1) % 4]
        seg = np.array([[x0, y0, z_pier_bot], [x1, y1, z_pier_bot]])
        draw_3d_curve(canvas, seg, cx, cy_origin, PALETTE["gold_dark"], PALETTE["gold_dark"], 1.6, 165, 82, yaw_deg, pitch_deg)

    # 2. Four great semicircular arches supporting the pendentives (radius R, z in [0, R])
    t_arch = np.linspace(0.0, math.pi, 64)
    great_arches = [
        np.column_stack([R * np.cos(t_arch), np.full_like(t_arch, -R), R * np.sin(t_arch)]),  # front
        np.column_stack([R * np.cos(t_arch), np.full_like(t_arch,  R), R * np.sin(t_arch)]),  # back
        np.column_stack([np.full_like(t_arch, -R), R * np.cos(t_arch), R * np.sin(t_arch)]),  # left
        np.column_stack([np.full_like(t_arch,  R), R * np.cos(t_arch), R * np.sin(t_arch)]),  # right
    ]
    for arch_pts in great_arches:
        draw_3d_curve(canvas, arch_pts, cx, cy_origin, PALETTE["gold_bright"], PALETTE["gold_dark"], 3.2, 240, 115, yaw_deg, pitch_deg)

    # 3. Four exact spherical-triangle pendentives:
    # Points (x, y, z) on sphere x^2 + y^2 + z^2 = R_p^2 = 2*R^2 with |x| <= R, |y| <= R, z in [0, R].
    # Render horizontal latitude arcs across each spherical triangle!
    for z_lat in np.linspace(0.14 * R, 0.92 * R, 7):
        r_slice = math.sqrt(R_p * R_p - z_lat * z_lat)  # > R
        # In each quadrant corner, angle phi where r_slice*cos(phi) <= R and r_slice*sin(phi) <= R
        phi_min = math.acos(min(1.0, R / r_slice))
        phi_max = math.asin(min(1.0, R / r_slice))
        if phi_max > phi_min + 0.01:
            for q in range(4):
                phis = np.linspace(phi_min, phi_max, 24) + q * (math.pi / 2.0)
                pts = np.column_stack([r_slice * np.cos(phis), r_slice * np.sin(phis), np.full_like(phis, z_lat)])
                draw_3d_curve(canvas, pts, cx, cy_origin, PALETTE["gold_dark"], PALETTE["porphyry"], 1.35, 165, 42, yaw_deg, pitch_deg)

    # 4. Hemispherical Dome: z = z_drum_base + R * cos(theta), r = R * sin(theta)
    # 32 meridian ribs
    thetas = np.linspace(0.06, math.pi / 2.0, 56)
    for k in range(32):
        phi = k * (2.0 * math.pi / 32.0)
        pts = np.column_stack([
            R * np.sin(thetas) * math.cos(phi),
            R * np.sin(thetas) * math.sin(phi),
            z_drum_base + R * np.cos(thetas),
        ])
        sw = 2.4 if (k % 4 == 0) else 1.35
        al = 235 if (k % 4 == 0) else 170
        draw_3d_curve(canvas, pts, cx, cy_origin, PALETTE["gold"], PALETTE["gold_dark"], sw, al, 78, yaw_deg, pitch_deg)

    # 8 latitude parallel rings + bold cornice ring at base of dome
    phis_full = np.linspace(0.0, 2.0 * math.pi, 128)
    lat_angles = [0.06, 0.24, 0.44, 0.66, 0.88, 1.10, 1.28, math.pi / 2.0]
    for idx, th in enumerate(lat_angles):
        rr = R * math.sin(th)
        zz = z_drum_base + R * math.cos(th)
        pts = np.column_stack([rr * np.cos(phis_full), rr * np.sin(phis_full), np.full_like(phis_full, zz)])
        is_cornice = (idx == len(lat_angles) - 1) or (idx == 0)
        sw = 3.4 if is_cornice else 1.45
        rgb = PALETTE["gold_bright"] if is_cornice else PALETTE["gold_dark"]
        draw_3d_curve(canvas, pts, cx, cy_origin, rgb, PALETTE["gold_dark"], sw, 245 if is_cornice else 165, 92, yaw_deg, pitch_deg)

    # 5. Clerestory Window Ring (24 arched windows around the base of the dome, Hagia Sophia motif)
    n_win = 24
    th_bot = math.pi / 2.0 - 0.02
    th_top = math.pi / 2.0 - 0.24
    dphi = (2.0 * math.pi / n_win) * 0.34
    for k in range(n_win):
        phi_c = (k + 0.5) * (2.0 * math.pi / n_win)
        # Window arch outline in (phi, theta) space mapped onto the sphere
        u = np.linspace(-1.0, 1.0, 16)
        phi_w = phi_c + dphi * u
        # Semicircular head in theta
        th_w = th_top + (th_bot - th_top) * 0.38 * (1.0 - np.sqrt(np.maximum(0.0, 1.0 - u * u)))
        # Combine left jamb -> arch -> right jamb
        phis_j = np.concatenate([[phi_c - dphi], phi_w, [phi_c + dphi]])
        ths_j = np.concatenate([[th_bot], th_w, [th_bot]])
        pts = np.column_stack([
            R * np.sin(ths_j) * np.cos(phis_j),
            R * np.sin(ths_j) * np.sin(phis_j),
            z_drum_base + R * np.cos(ths_j),
        ])
        draw_3d_curve(canvas, pts, cx, cy_origin, PALETTE["vellum"], PALETTE["gold_dark"], 1.9, 220, 72, yaw_deg, pitch_deg)

    # 6. Small geometric Greek cross finial at the exact apex of the dome (z = z_drum_base + R)
    ax, ay, _ = project_3d(np.array([[0.0, 0.0, z_drum_base + R]]), cx, cy_origin, pitch_deg, yaw_deg)
    fx, fy = float(ax[0]), float(ay[0])
    canvas.drawLine(fx, fy, fx, fy - 76, make_paint(PALETTE["gold_bright"], 240, skia.Paint.kStroke_Style, 3.0))
    canvas.drawLine(fx - 26, fy - 46, fx + 26, fy - 46, make_paint(PALETTE["gold_bright"], 240, skia.Paint.kStroke_Style, 3.0))
    canvas.drawCircle(fx, fy - 46, 5.5, make_paint(PALETTE["vellum"], 220))


def draw_dome_and_arch(canvas: skia.Canvas) -> None:
    # Minimal calm near-black ground with barely perceptible warmth at center
    bg = skia.GradientShader.MakeRadial(
        center=(W / 2.0, H * 0.55),
        radius=2200.0,
        colors=[sk_color((24, 21, 19), 255), sk_color(PALETTE["near_black"], 255)],
    )
    canvas.drawRect(skia.Rect.MakeWH(W, H), skia.Paint(Shader=bg))

    y_base = 1710.0

    # Shared horizon line across the composition
    canvas.drawLine(240.0, y_base, W - 240.0, y_base, make_paint(PALETTE["gold_dark"], 180, skia.Paint.kStroke_Style, 2.0))
    # Subtle center division tick on the horizon
    canvas.drawLine(W / 2.0, y_base - 22, W / 2.0, y_base + 22, make_paint(PALETTE["gold"], 180, skia.Paint.kStroke_Style, 1.8))

    # Left: Gothic equilateral arches + compass tracery
    draw_west_gothic(canvas, cx=W * 0.27, y_base=y_base)

    # Right: Byzantine hemispherical dome on spherical-triangle pendentives
    draw_east_dome(canvas, cx=W * 0.73, y_base=y_base)

    # Subtle minimal "MLIV" below the center horizon tick
    draw_centered_text(
        canvas, "MLIV", cx=W / 2.0, cy=y_base + 92.0,
        size=34.0, rgb=PALETTE["gold_dark"], alpha=185, letter_spacing=12.0,
    )


def main() -> None:
    png_path, svg_path = render_vector_piece("dome-and-arch", draw_dome_and_arch, write_svg=True)
    # 1:1 crop of the Byzantine dome + pendentives & clerestory windows
    make_preview_and_crop(png_path, "dome-and-arch", crop_box=(2400, 620, 3200, 1420))
    print("Wrote", png_path, "and", svg_path)


if __name__ == "__main__":
    main()
