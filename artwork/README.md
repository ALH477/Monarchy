# MonarchyOS artwork

The MonarchyOS icon set, provided by the project owner. The shield
(`icons/monarchyos.svg`) is the main logo.

## Palette

| Name | Hex | Use |
|---|---|---|
| Crimson | `#7A1322` | Shield field of the main logo; marks on the reversed logo; alternate marks |
| Gold | `#D9A93F` | Cross and terminal prompt on the main logo; boot splash progress bar |
| Vellum | `#F7F2E7` | Shield field of the reversed logo; "MonarchyOS" word on the boot splash |

The desktop theme keeps its own calmer heraldic calibration (Or `#C6A14A`,
Gules `#8E2424`); the logo palette above is for the brand marks themselves.

## Marks

| File | What it is | When to use it |
|---|---|---|
| `icons/monarchyos.svg` | **Main logo.** Crimson shield, gold cross, gold terminal-prompt chevron and underscore. | README, boot splash, app icons, anywhere the logo is shown at 32px or larger. |
| `icons/monarchyos-small.svg` | The shield and cross without the prompt. | Small sizes (16-24px) where the prompt strokes blur, e.g. favicons or tiny panel icons. |
| `icons/monarchyos-reversed.svg` | Vellum shield with crimson cross and prompt. | When the crimson shield would sink into a dark crimson or busy background, or for light-on-dark print. |
| `icons/monarchyos-symbolic.svg` | Monochrome `#2e3436` shield, drawn as four quadrants. | Symbolic/themed contexts that recolor icons (GTK symbolic icons, monochrome trays). |
| `icons/monarchyos-crown.svg` | Alternate mark: a crimson crown with a cross. | Secondary decoration only; not the logo. |
| `icons/monarchyos-chirho.svg` | Alternate mark: a crimson Chi-Rho with a crown. | Secondary decoration only; not the logo. |
| `icons/hicolor/<size>/apps/monarchyos.png` | Raster exports of the main logo at 16, 22, 24, 32, 48, 64, 128, 256 and 512px. | Installed into `/usr/share/icons/hicolor` for the desktop (tint2, Openbox, dunst, `.desktop` entries) as icon name `monarchyos`. |
| `icons/hicolor/scalable/apps/monarchyos.svg` | The main logo as the scalable hicolor icon. | Same as above, for themes that prefer SVG. |
| `icons/hicolor/symbolic/apps/monarchyos-symbolic.svg` | The symbolic mark as the hicolor symbolic icon. | Same as above, symbolic lookups. |
| `icons/favicon.ico` | 16, 24, 32 and 48px favicon. | Web pages and documentation sites. |

## Where the logo is used

- `README.md`: the shield at the top.
- Desktop: the tint2 Crown Bar launcher button (`button_icon`), the Openbox
  root menu title, the dunst default icon, and the `.desktop` entries for the
  Monarchy Control Center, System Setup and Welcome Guide.
- Boot splash: `scripts/monarchy-gen-splash.sh` renders the shield and the
  word "MonarchyOS" onto a dark `#121110` field for BusyBox `fbsplash`
  (see `etc/rc.d/rc.splash`).

## Wallpapers

`desktop/wallpaper/` holds the default wallpaper and eleven more provided by
the project owner (ALH477), each as the source SVG plus a 3840x2160 PNG. They
are installed to `/usr/share/backgrounds/monarchy/`. Choose one with
`monarchy wallpaper list|set <name>|next|random`, from the Control Center
("wallpaper"), or in the setup wizard. The choice is saved as one name in
`~/.config/monarchy/wallpaper` and applied with `feh --bg-fill`.

| Name | Theme |
|---|---|
| `monarchy-wallpaper` | **Default.** Warm iron-gall vignette with a faint manuscript border and a low-opacity gold line watermark. |
| `rose-of-twelve` | Geometric rose of twelve overlapping circles in fine gold lines on deep blue, ringed by small dots. |
| `seed-of-seven` | Seed of life: seven overlapping circles in gold on a purple-crimson glow. |
| `trinity` | Trinity knot of three interlaced circles in gold, copper and crimson on dark plum. |
| `floor-tiles` | Cosmati-style tiled floor: repeating roundels with crosses in cream, ochre and brick red. |
| `heraldic` | Crimson field scattered with gold fleurs-de-lis, with the shield logo in a vellum roundel at the centre. |
| `knotwork` | Gold Celtic knotwork lattice on green, with the shield logo in a roundel at the centre. |
| `manuscript` | Illuminated manuscript plate: vellum page, jewelled border, the shield in a blue panel, and "MonarchyOS" beneath. |
| `stained-glass` | Three stained-glass lancet windows in many colours, each with the shield in a roundel. |
| `forty-days` | Forty gold roundels in rows on dark brown, with a small shield below. |
| `seven-days` | Seven gold points across vertical bands shading from dark violet to gold. |
| `twelve-stones` | Twelve concentric square bands in bright colours around the shield, with small dots at the corners. |

The default stays `monarchy-wallpaper`: it is a full wallpaper design, not
just a logo slot.

## License

Artwork provided by the project owner (ALH477), same license as the repo
unless stated otherwise. See [`LICENSE`](../LICENSE) (BSD-2-Clause).

## Mathematical Christendom wallpapers

Five 4K wallpapers generated entirely with Python (numpy, scipy, shapely,
scikit-image, Pillow, skia-python): no machine-learning image models and no
hand-traced figures. Sources, seeds and the maths behind each piece are in
[`generators/christendom-math/`](generators/christendom-math/README.md);
`make_all.py` regenerates them byte-for-byte.

| Name | What it is |
|---|---|
| `west-east-roses` | D12 Gothic rose window (compass-and-straightedge tracery, Latin cross) beside a D16 Byzantine rosette in gold tesserae, split by a fractal fracture marked MLIV (1054). |
| `cosmati` | Cosmatesque quincunx pavement: five roundels linked by an over-under guilloche with exact tangent strands, filled with recursive Sierpinski triangles. |
| `andamento` | Byzantine gold mosaic: tesserae laid along distance-field streamlines around a Greek cross pattée. |
| `dome-and-arch` | Gold line geometry: nested equilateral Gothic arches and a tracery lancet beside a 3D perspective dome on spherical pendentives. |
| `sinai-voronoi` | Weighted Lloyd-relaxed Voronoi mosaic (about 11,500 cells) computed from a public-domain scan of the 6th-century Sinai *Christ Pantocrator* ([source](generators/christendom-math/SOURCES.md)). |

## Boot splash partner mark and official URL

The boot splash also carries the DeMoD partner mark
(`partners/DeMoD-Japan.png`, DeMoD LLC) recolored with a gamma-lift into the
palette's vellum (`#F7F2E7`) so its dark strokes read on the `#121110` field,
and the official website URL `RegnumOS.com` under the "MonarchyOS" wordmark.
Both are laid out by `scripts/monarchy-gen-splash.sh --partner ... --url ...`
with `--placement below` (the partner row sits clear of the fbsplash progress
bar at ~79% height). The three generated `splash/monarchyos-splash*.ppm.gz`
files are reproducible from the script and the source PNG.
