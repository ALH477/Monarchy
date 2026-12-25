"""Wallpaper 5: sinai-voronoi — Weighted Lloyd-relaxed Voronoi mosaic of the 6th-century
Christ Pantocrator encaustic icon (Saint Catherine's Monastery, Mount Sinai).

Source data (Public Domain / PD-Art):
- Wikimedia Commons: File:Spas_vsederzhitel_sinay.jpg (6th century, unknown artist)
- Local copy: sources/sinai-pantocrator.jpg (fetched by fetch-sources.sh)

Mathematical pipeline (100% classical, zero ML):
1. Compute classical Sobel gradient magnitude + Difference-of-Gaussians detail energy
   (scipy.ndimage.sobel, gaussian_filter) to form an importance density field rho(x, y).
2. Draw N = 11,500 initial sites via deterministic 2D inverse-CDF importance sampling.
3. Run 6 iterations of density-weighted Lloyd relaxation using scipy.spatial.cKDTree
   over the working pixel grid so tesserae concentrate naturally on facial features,
   eyes, blessing hand, and Gospel book while expanding smoothly in the halo and background.
4. Construct exact Voronoi cells (scipy.spatial.Voronoi with mirrored boundary sites),
   inset each cell via Shapely negative buffer to form dark mortar joints, sample the
   exact mean encaustic RGB per cell, and apply subtle deterministic specular tilt shading.
"""
from __future__ import annotations

import math
import numpy as np
import skia
from PIL import Image
from scipy.ndimage import sobel, gaussian_filter
from scipy.spatial import cKDTree, Voronoi
from shapely.geometry import Polygon, box

from common import (
    W, H, PALETTE, sk_color, clamp_rgb, make_paint,
    shapely_to_skia_path, save_surface_png, make_preview_and_crop,
    OUT_DIR, SRC_IMG_DIR,
)

SEED = 550  # Mid-6th century, reign of Justinian I


def render_sinai_voronoi() -> None:
    rng = np.random.default_rng(SEED)
    src_path = SRC_IMG_DIR / "sinai-pantocrator.jpg"
    im = Image.open(src_path).convert("RGB")
    sw, sh = im.size

    # Crop gently to trim rough outer wooden frame edges while keeping full icon, halo, hand, Gospel
    crop_box_src = (int(sw * 0.04), int(sh * 0.03), int(sw * 0.96), int(sh * 0.95))
    im_crop = im.crop(crop_box_src)

    # Panel placement on 4K canvas: centered, generous calm wings left/right, clear top bar (>150px)
    panel_h = 1800
    aspect = im_crop.width / im_crop.height
    panel_w = int(round(panel_h * aspect))
    px0 = (W - panel_w) // 2
    py0 = int(H * 0.515 - panel_h / 2)

    # Working grid for fast exact weighted Lloyd relaxation (1/2 panel resolution)
    gw, gh = panel_w // 2, panel_h // 2
    work_im = im_crop.resize((gw, gh), Image.Resampling.LANCZOS)
    rgb_arr = np.asarray(work_im, dtype=np.float32)  # (gh, gw, 3)

    # 1. Classical importance density field rho(x, y): Sobel gradient + DoG local contrast
    lum = 0.299 * rgb_arr[:, :, 0] + 0.587 * rgb_arr[:, :, 1] + 0.114 * rgb_arr[:, :, 2]
    lum_s = gaussian_filter(lum, sigma=1.2)
    gx = sobel(lum_s, axis=1)
    gy = sobel(lum_s, axis=0)
    grad = np.hypot(gx, gy)
    grad = grad / (np.percentile(grad, 98.5) + 1e-6)
    grad = np.clip(grad, 0.0, 1.4)

    dog = np.abs(gaussian_filter(lum, sigma=1.0) - gaussian_filter(lum, sigma=4.5))
    dog = dog / (np.percentile(dog, 98.0) + 1e-6)
    dog = np.clip(dog, 0.0, 1.2)

    # Gentle geometric focus prior around the upper-center portrait (face + eyes)
    yy, xx = np.mgrid[0:gh, 0:gw]
    fx = (xx - gw * 0.50) / (gw * 0.28)
    fy = (yy - gh * 0.34) / (gh * 0.22)
    face_boost = np.exp(-0.5 * (fx * fx + fy * fy))

    rho = 0.18 + 1.65 * (grad ** 1.15) + 0.55 * dog + 1.10 * face_boost
    rho = gaussian_filter(rho, sigma=1.5)

    # 2. Deterministic 2D inverse-CDF importance sampling of N sites
    n_sites = 11500
    flat_p = rho.ravel().astype(np.float64)
    flat_p /= flat_p.sum()
    cdf = np.cumsum(flat_p)
    u = rng.uniform(0.0, 1.0, size=n_sites)
    idxs = np.searchsorted(cdf, u)
    sy = (idxs // gw).astype(np.float64) + rng.uniform(0.0, 1.0, size=n_sites)
    sx = (idxs % gw).astype(np.float64) + rng.uniform(0.0, 1.0, size=n_sites)
    sites = np.column_stack([sx, sy])  # (N, 2) in working grid coords

    # Grid pixel coordinates flattened for fast weighted Lloyd relaxation via cKDTree
    grid_pts = np.column_stack([xx.ravel().astype(np.float64) + 0.5, yy.ravel().astype(np.float64) + 0.5])
    w_flat = rho.ravel().astype(np.float64)
    r_flat = rgb_arr[:, :, 0].ravel().astype(np.float64)
    g_flat = rgb_arr[:, :, 1].ravel().astype(np.float64)
    b_flat = rgb_arr[:, :, 2].ravel().astype(np.float64)

    # 3. Weighted Lloyd relaxation (6 iterations)
    for _ in range(6):
        tree = cKDTree(sites)
        _, labels = tree.query(grid_pts, workers=-1)
        w_sum = np.bincount(labels, weights=w_flat, minlength=n_sites)
        wx = np.bincount(labels, weights=w_flat * grid_pts[:, 0], minlength=n_sites)
        wy = np.bincount(labels, weights=w_flat * grid_pts[:, 1], minlength=n_sites)
        valid = w_sum > 1e-9
        sites[valid, 0] = wx[valid] / w_sum[valid]
        sites[valid, 1] = wy[valid] / w_sum[valid]

    # Final cell color sampling (exact pixel mean per Voronoi cell)
    tree = cKDTree(sites)
    _, labels = tree.query(grid_pts, workers=-1)
    cnt = np.bincount(labels, minlength=n_sites)
    cr = np.bincount(labels, weights=r_flat, minlength=n_sites)
    cg = np.bincount(labels, weights=g_flat, minlength=n_sites)
    cb = np.bincount(labels, weights=b_flat, minlength=n_sites)
    mean_rgb = np.zeros((n_sites, 3), dtype=np.float64)
    nz = cnt > 0
    mean_rgb[nz, 0] = cr[nz] / cnt[nz]
    mean_rgb[nz, 1] = cg[nz] / cnt[nz]
    mean_rgb[nz, 2] = cb[nz] / cnt[nz]

    # 4. Exact Voronoi diagram with mirrored boundary sites so all real cells are finite
    sites_px = sites * 2.0  # Scale to full 4K panel coordinates [0..panel_w, 0..panel_h]
    mirror_l = np.column_stack([-sites_px[:, 0], sites_px[:, 1]])
    mirror_r = np.column_stack([2.0 * panel_w - sites_px[:, 0], sites_px[:, 1]])
    mirror_t = np.column_stack([sites_px[:, 0], -sites_px[:, 1]])
    mirror_b = np.column_stack([sites_px[:, 0], 2.0 * panel_h - sites_px[:, 1]])
    # Only mirror sites near borders (within 140px) to keep Voronoi fast
    near_l = mirror_l[sites_px[:, 0] < 140.0]
    near_r = mirror_r[sites_px[:, 0] > panel_w - 140.0]
    near_t = mirror_t[sites_px[:, 1] < 140.0]
    near_b = mirror_b[sites_px[:, 1] > panel_h - 140.0]
    all_sites = np.vstack([sites_px, near_l, near_r, near_t, near_b])

    vor = Voronoi(all_sites)
    clip_box = box(0.0, 0.0, float(panel_w), float(panel_h))

    # 5. Render 4K wallpaper in Skia
    surface = skia.Surface(W, H)
    light_dir = np.array([-0.45, -0.65, 0.61])
    light_dir /= np.linalg.norm(light_dir)

    with surface as canvas:
        # Calm near-black / deep-porphyry radial ground
        bg = skia.GradientShader.MakeRadial(
            center=(W / 2.0, H * 0.51),
            radius=2100.0,
            colors=[sk_color((36, 18, 28), 255), sk_color(PALETTE["near_black"], 255)],
        )
        canvas.drawRect(skia.Rect.MakeWH(W, H), skia.Paint(Shader=bg))

        # Geometric Byzantine gold double frame around the icon panel
        frame_rect_out = skia.Rect.MakeXYWH(px0 - 28, py0 - 28, panel_w + 56, panel_h + 56)
        frame_rect_mid = skia.Rect.MakeXYWH(px0 - 14, py0 - 14, panel_w + 28, panel_h + 28)
        frame_rect_in = skia.Rect.MakeXYWH(px0, py0, panel_w, panel_h)

        canvas.drawRect(frame_rect_out, make_paint(PALETTE["gold_dark"], 170, skia.Paint.kStroke_Style, 2.5))
        canvas.drawRect(frame_rect_mid, make_paint(PALETTE["gold"], 235, skia.Paint.kStroke_Style, 4.0))
        canvas.drawRect(frame_rect_in, make_paint((16, 12, 10)))

        # Corner geometric rosettes on the outer frame
        for cx_f, cy_f in [
            (px0 - 28, py0 - 28), (px0 + panel_w + 28, py0 - 28),
            (px0 - 28, py0 + panel_h + 28), (px0 + panel_w + 28, py0 + panel_h + 28),
        ]:
            canvas.drawCircle(cx_f, cy_f, 11.0, make_paint(PALETTE["near_black"]))
            canvas.drawCircle(cx_f, cy_f, 11.0, make_paint(PALETTE["gold"], 230, skia.Paint.kStroke_Style, 2.2))
            canvas.drawCircle(cx_f, cy_f, 4.5, make_paint(PALETTE["crimson"], 230))

        # Render each weighted Voronoi tessera inside the panel
        canvas.save()
        canvas.translate(float(px0), float(py0))
        canvas.clipRect(skia.Rect.MakeWH(panel_w, panel_h))

        for i in range(n_sites):
            reg_idx = vor.point_region[i]
            verts = vor.regions[reg_idx]
            if not verts or -1 in verts:
                continue
            poly = Polygon(vor.vertices[verts])
            if not poly.is_valid or poly.is_empty:
                continue
            poly = poly.intersection(clip_box)
            if poly.is_empty:
                continue
            # Inset slightly for crisp dark mosaic mortar joint (proportional to cell size, max 1.45px)
            inset = min(1.45, max(0.55, math.sqrt(poly.area) * 0.065))
            cell = poly.buffer(-inset, join_style=2)
            if cell.is_empty:
                cell = poly

            # Subtle specular tilt shimmer (authentic gold/encaustic mosaic feel)
            tx = float(rng.normal(0.0, 0.14))
            ty = float(rng.normal(0.0, 0.14))
            inv_n = 1.0 / math.sqrt(tx * tx + ty * ty + 1.0)
            ndotl = max(0.0, (tx * light_dir[0] + ty * light_dir[1] + light_dir[2]) * inv_n)
            shimmer = 0.88 + 0.22 * ndotl + float(rng.uniform(-0.025, 0.025))

            r, g, b = mean_rgb[i]
            # Slight warm richness boost to harmonize with Monarchy gold/porphyry
            col = clamp_rgb(r * shimmer * 1.04, g * shimmer * 1.01, b * shimmer * 0.96)
            path = shapely_to_skia_path(cell)
            canvas.drawPath(path, make_paint(col))

        canvas.restore()

    png_path = OUT_DIR / "sinai-voronoi.png"
    save_surface_png(surface, png_path)
    # 1:1 detail crop centered on the eyes & brow to verify fine weighted Voronoi detail
    make_preview_and_crop(png_path, "sinai-voronoi", crop_box=(1520, 420, 2320, 1220))
    print("Wrote", png_path)


def main() -> None:
    render_sinai_voronoi()


if __name__ == "__main__":
    main()
