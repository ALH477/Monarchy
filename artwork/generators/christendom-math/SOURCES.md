# Public-Domain Source Imagery

Only one wallpaper in this set (`sinai-voronoi`) uses an external source image. The other four (`west-east-roses`, `cosmati`, `andamento`, `dome-and-arch`) are 100% pure mathematical constructions with no input imagery.

## 1. `sources/sinai-pantocrator.jpg`
- **Used by:** `src/sinai_voronoi.py` -> `renders/sinai-voronoi.png`
- **Title:** *Christ Pantocrator* (Spas Vsederzhitel), encaustic panel icon
- **Origin / Date:** Saint Catherine's Monastery, Mount Sinai, Egypt — 6th century AD
- **Author:** Unknown Byzantine artist (died ~1,400 years ago)
- **Wikimedia Commons page:** https://commons.wikimedia.org/wiki/File:Spas_vsederzhitel_sinay.jpg
- **Direct file URL:** https://upload.wikimedia.org/wikipedia/commons/4/4a/Spas_vsederzhitel_sinay.jpg
- **Licence:** Public Domain (`PD-Art` / `PD-old-100` — faithful photographic reproduction of a two-dimensional 6th-century painting in the public domain worldwide)
- **Processing:** Classical signal processing and computational geometry only — Sobel gradient magnitude + Difference-of-Gaussians importance field (`scipy.ndimage`), inverse-CDF sampling, 6 iterations of density-weighted Lloyd relaxation (`scipy.spatial.cKDTree`), exact Voronoi tessellation (`scipy.spatial.Voronoi`), Shapely mortar-joint inset, and Skia rendering. Zero machine-learning models.
