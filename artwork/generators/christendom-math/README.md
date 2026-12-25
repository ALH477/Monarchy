# MonarchyOS — Mathematical Christendom Wallpaper Set

A 4K (`3840×2160`) desktop wallpaper set expressing the tension between the Latin West and the Greek/Byzantine East (the 1054 Great Schism) strictly through **mathematical constructions** in Python — compass-and-straightedge geometry, dihedral symmetry groups, recursive fractals, signed-distance streamline fields, 3D perspective projections, and weighted Voronoi tessellation. No machine-learning image models and no hand-plotted figurative coordinates were used.

Contact sheet: [`sheet.png`](./sheet.png) (1920 px wide).

## Libraries & Versions
Pinned in `requirements.txt` (tested with Python 3.13.5):
- `numpy` 2.5.5
- `scipy` 1.18.1
- `shapely` 2.2.0
- `scikit-image` 0.26.0
- `pillow` 13.0.0
- `skia-python` 144.1

## Regenerating Everything
```bash
python3 -m venv venv && venv/bin/pip install -r requirements.txt
./fetch-sources.sh        # downloads and sha256-verifies the PD Sinai scan
venv/bin/python src/make_all.py   # writes renders/ (byte-identical to desktop/wallpaper/)
```
All RNG seeds are fixed, so every run reproduces the exact same images deterministically.

---

## Pieces

### 1. `west-east-roses` (`renders/west-east-roses.png`)
- **Type:** Pure mathematical construction · **Seed:** `1054`
- **Mathematics:** A diptych split by a 1-D fractional Brownian motion (fBm, 6 harmonic octaves, Hurst exponent $H = 0.72$) fracture. On the left, a $D_{12}$ Gothic rose window built via compass-and-straightedge circle intersections (`shapely`) for pointed-arch lancets, mutually tangent inscribed trefoils ($r_f = R / (1 + 2/sqrt{3})$), and a proportioned Latin cross. On the right, a $D_{16}$ Byzantine rosette whose color regions are classified analytically by polar rose and scallop curves and laid in concentric *andamento* courses of individual glass tesserae with deterministic normal-tilt specular shading.
- **Historical basis:** High Gothic wheel/rose tracery (Chartres, Notre-Dame de Paris) held in tension across the 1054 (`MLIV`) schism seam against Byzantine imperial porphyry and gold glass mosaic rosettes.

### 2. `cosmati` (`renders/cosmati.png`, `renders/cosmati.svg`)
- **Type:** Pure mathematical construction · **Seed:** `1225`
- **Mathematics:** A $D_4$-symmetric quincunx (one central roundel + four satellite roundels at exact $45^circ$ corners) linked by a continuous figure-8 guilloche whose straight segments are exact internal tangents computed analytically from $cosalpha = (R_1 + R_2)/D$, with C1 circular lead-ins and explicit alternating over/under crossing bridges. The entire inner field and outer border friezes are tiled with regular equilateral triangles recursively subdivided into depth-3 Sierpinski gaskets.
- **Historical basis:** 12th–13th century Roman Cosmatesque *opus sectile* marble pavements (Santa Maria in Cosmedin, San Lorenzo fuori le Mura, Westminster Abbey), where medieval Roman stonecutters constructed recursive Sierpinski triangle tilings seven centuries before Wacław Sierpiński.

### 3. `andamento` (`renders/andamento.png`)
- **Type:** Pure mathematical construction · **Seed:** `537`
- **Mathematics:** A geometric Greek *cross pattee* (equal arms with concave circular-arc fillets computed via `shapely` boolean difference) drives a Euclidean signed-distance field (`scipy.ndimage.distance_transform_edt`). Outside the cross, the distance field is harmonically smoothed (`gaussian_filter`) and blended with a 4-fold/8-fold sinusoidal swirl; level-set contours extracted with `skimage.measure.find_contours` at exact course spacing guide the tangent placement of rectangular gold-leaf tesserae with spatial occupancy culling and directional 3D specular shading.
- **Historical basis:** The Byzantine mosaic technique of *andamento* — laying glass-and-gold-leaf *smalti* tesserae in flowing visual currents around sacred forms (as in the 6th-century vaults of Ravenna and Hagia Sophia, consecrated 537 AD) so candlelight catches tilted gold facets.

### 4. `dome-and-arch` (`renders/dome-and-arch.png`, `renders/dome-and-arch.svg`)
- **Type:** Pure mathematical construction · **Seed:** `1054`
- **Mathematics:** On the left, five nested equilateral Gothic pointed arches (two circular arcs of radius $R = 	ext{span}$ centered at opposite springing points) enclose a bar-tracery window whose spandrel oculus radius is solved analytically by Apollonius tangency ($r_o = S/6, h_o = 2S/3$) and filled with four mutually tangent quatrefoil circles ($r_q = r_{	ext{in}}/(1+sqrt{2})$). On the right, a true 3D perspective projection renders a hemispherical dome (32 meridian ribs, latitude rings, 24-window clerestory ring) resting on four exact spherical-triangle pendentives (the intersection of a sphere of radius $Rsqrt{2}$ with a square bay and horizontal tangent plane) with camera-depth hidden-line cueing.
- **Historical basis:** The structural antithesis of Western verticality (equilateral pointed arch and bar tracery, *ad triangulum*) and Eastern cosmic centrality (the pendentive dome floating on a ring of light, perfected by Anthemius of Tralles and Isidore of Miletus at Hagia Sophia).

### 5. `sinai-voronoi` (`renders/sinai-voronoi.png`)
- **Type:** Public-domain source-driven mathematical art · **Seed:** `550` · **Source:** `sources/sinai-pantocrator.jpg` (see [`SOURCES.md`](./SOURCES.md))
- **Mathematics:** Classical Sobel gradient magnitude and Difference-of-Gaussians detail energy (`scipy.ndimage`) define an importance density field $
ho(x, y)$ over the 6th-century icon. $11{,}500$ initial sites are drawn by 2D inverse-CDF sampling and relaxed through 6 iterations of density-weighted Lloyd relaxation (`scipy.spatial.cKDTree`), then converted to exact clipped Voronoi polygons (`scipy.spatial.Voronoi`), inset via `shapely` for dark mortar joints, colored by exact per-cell mean RGB, and shaded with subtle tilt shimmer.
- **Historical basis:** The 6th-century *Christ Pantocrator* encaustic icon at Saint Catherine's Monastery, Mount Sinai — famous for its deliberate left/right facial asymmetry (mercy and judgment), echoing the broader theme of sacred tension.
