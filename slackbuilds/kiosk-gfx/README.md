# kiosk-gfx — SDL2-KMSDRM + Mesa softpipe EGL runtime for the DeMoD TERMINUS UI

Runtime payload installed into `/opt/monarchy/demod-ui/lib` so the bundled
`demod-ui` can render fullscreen on the DRM framebuffer without X11/Wayland.

- **SDL2 2.32.10** (libsdl-org/SDL release-2.32.10), cross-built with
  `riscv64-unknown-linux-gnu-gcc 16.2`, configured `-DSDL_KMSDRM=ON
  -DSDL_KMSDRM_SHARED=OFF` (statically linked to libdrm/libgbm/libEGL) and
  all other video backends disabled. Exposes video drivers: KMSDRM, offscreen,
  dummy, evdev.
- **Mesa 26.1.3** (mesa3d.org), cross-built with gcc, `-Dgallium-drivers=softpipe
  -Dllvm=disabled -Dglvnd=disabled -Dglx=disabled -Dplatforms= -Degl=enabled
  -Dgbm=enabled -Dxmlconfig=disabled` — pure-C software rasterizer, no LLVM.
- **libdrm 2.4.134** and Mesa's `dri_gbm.so` backend; `GBM_BACKENDS_PATH` is set
  by `/usr/bin/kiosk-start` to `/opt/monarchy/demod-ui/lib/gbm`.

All ELF RUNPATHs are `$ORIGIN` (no /nix/store references). Binaries stripped.

Replaces the rc6 release's bundled sdl2-compat/SDL3 pair, which had only
`dummy` and `offscreen` video drivers (no KMSDRM), so `demod-ui` could not
open a display on the framebuffer.

Build recipe: see this task's transcript; the package is installed by
`image/monarchy-sd-image.sh --kiosk`.
