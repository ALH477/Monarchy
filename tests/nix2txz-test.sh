#!/usr/bin/env bash
# tests/nix2txz-test.sh -- synthetic end-to-end tests for scripts/monarchy-nix2txz.sh
# and image/monarchy-sd-image.sh --packages (runs without Nix installed).
set -euo pipefail
PATH="${PATH}:/sbin:/usr/sbin"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONVERTER="${REPO_ROOT}/scripts/monarchy-nix2txz.sh"
SD_BUILDER="${REPO_ROOT}/image/monarchy-sd-image.sh"

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  PASS: $*"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $*" >&2; }

WORK="$(mktemp -d)"
cleanup() { chmod -R u+w "$WORK" 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

# Locate patchelf (PATH or /nix/store fallback)
PATCHELF_BIN="$(command -v patchelf 2>/dev/null || true)"
if [ -z "$PATCHELF_BIN" ]; then
  for cand in /nix/store/*-patchelf-*/bin/patchelf; do
    if [ -x "$cand" ] && "$cand" --version >/dev/null 2>&1; then
      PATCHELF_BIN="$cand"; break
    fi
  done
fi
if [ -z "$PATCHELF_BIN" ]; then
  echo "nix2txz-test.sh: patchelf is required" >&2
  exit 1
fi

# Pick compiler: prefer riscv64-linux-gnu-gcc to exercise cross-packaging, else native gcc
if command -v riscv64-linux-gnu-gcc >/dev/null 2>&1; then
  CC="riscv64-linux-gnu-gcc"
  EXPECT_ARCH="riscv64"
  LDSO_NAME="ld-linux-riscv64-lp64d.so.1"
else
  CC="gcc"
  EXPECT_ARCH="$(uname -m)"
  LDSO_NAME="ld-linux-x86-64.so.2"
fi
echo "Running nix2txz-test.sh (CC=${CC}, EXPECT_ARCH=${EXPECT_ARCH})"

# --- Build synthetic Nix closure tarball ----------------------------------
FAKE_APP_STORE="00000000000000000000000000000000-fake-demod-0.1.0"
FAKE_LIB_STORE="11111111111111111111111111111111-glibc-2.40"
FAKE_PW_STORE="22222222222222222222222222222222-pipewire-1.2.0"
FAKE_BASH_STORE="33333333333333333333333333333333-bash-5.2"

CLOSURE="${WORK}/fake-closure"
APP_DIR="${CLOSURE}/nix/store/${FAKE_APP_STORE}"
LIB_DIR="${CLOSURE}/nix/store/${FAKE_LIB_STORE}"
PW_DIR="${CLOSURE}/nix/store/${FAKE_PW_STORE}"
mkdir -p "${APP_DIR}/bin" "${APP_DIR}/share/doc" "${APP_DIR}/share/data" \
         "${LIB_DIR}/lib" "${PW_DIR}/lib/spa-0.2" "${PW_DIR}/lib/pipewire-0.3"

# Compile a tiny shared lib + executable with an embedded /nix/store .rodata string
cat > "${WORK}/libfake.c" <<'EOF'
int fake_val(void) { return 42; }
EOF
cat > "${WORK}/main.c" <<EOF
#include <stdio.h>
extern int fake_val(void);
static const char *data_dir = "/nix/store/${FAKE_APP_STORE}/share/data";
int main(void) { printf("%s %d\n", data_dir, fake_val()); return 0; }
EOF

"$CC" -shared -fPIC -Wl,-soname,libfake.so.1 -o "${LIB_DIR}/lib/libfake.so.1" "${WORK}/libfake.c"
ln -sf libfake.so.1 "${LIB_DIR}/lib/libfake.so"
"$CC" -shared -fPIC -o "${LIB_DIR}/lib/${LDSO_NAME}" "${WORK}/libfake.c"
"$CC" -o "${APP_DIR}/bin/fake-demod" "${WORK}/main.c" -L"${LIB_DIR}/lib" -lfake

# Inject /nix/store PT_INTERP and RUNPATH just like a real Nix binary
"$PATCHELF_BIN" --set-interpreter "/nix/store/${FAKE_LIB_STORE}/lib/${LDSO_NAME}" "${APP_DIR}/bin/fake-demod"
"$PATCHELF_BIN" --set-rpath "/nix/store/${FAKE_LIB_STORE}/lib:/nix/store/${FAKE_PW_STORE}/lib" "${APP_DIR}/bin/fake-demod"

# Add a helper script with a /nix/store shebang and reference
cat > "${APP_DIR}/bin/fake-helper" <<EOF
#!/nix/store/${FAKE_BASH_STORE}/bin/bash
echo "data=/nix/store/${FAKE_APP_STORE}/share/data"
EOF
chmod 0755 "${APP_DIR}/bin/fake-helper"
echo "hello" > "${APP_DIR}/share/data/config.txt"
echo "bloat" > "${APP_DIR}/share/doc/README"
touch "${PW_DIR}/lib/spa-0.2/libspa-test.so" "${PW_DIR}/lib/pipewire-0.3/libpw-test.so"

TARBALL="${WORK}/fake-demod-closure.tar.gz"
tar -czf "$TARBALL" -C "$CLOSURE" nix

# --- Test 1: Convert closure tarball to .txz ------------------------------
OUTDIR="${WORK}/out"
"$CONVERTER" --patchelf "$PATCHELF_BIN" \
  --input "$TARBALL" --name fake-demod --version 0.1.0 \
  --arch "$EXPECT_ARCH" --prefix /opt/demod/fake-demod --output-dir "$OUTDIR"

TXZ="${OUTDIR}/fake-demod-0.1.0-${EXPECT_ARCH}-1_monarchy.txz"
if [ -s "$TXZ" ]; then ok "created ${TXZ##*/}"; else fail "missing $TXZ"; fi

# --- Test 2: Inspect extracted .txz ---------------------------------------
EXT="${WORK}/extracted"
mkdir -p "$EXT"
tar -xJf "$TXZ" -C "$EXT"

if grep -rla "/nix/store" "$EXT"; then
  fail "extracted .txz still contains /nix/store"
else
  ok "zero /nix/store strings in extracted .txz"
fi

if readelf -l "${EXT}/opt/demod/fake-demod/bin/fake-demod" | grep -Fq "/opt/demod/fake-demod/lib/${LDSO_NAME}"; then
  ok "PT_INTERP relocated to /opt/demod/fake-demod/lib/${LDSO_NAME}"
else
  fail "PT_INTERP not relocated"
fi

if readelf -d "${EXT}/opt/demod/fake-demod/bin/fake-demod" | grep -Fq "\$ORIGIN/../lib"; then
  ok "DT_RUNPATH set to \$ORIGIN/../lib"
else
  fail "DT_RUNPATH not set to \$ORIGIN/../lib"
fi

if head -n 1 "${EXT}/opt/demod/fake-demod/bin/fake-helper" | grep -qx "#!/usr/bin/env bash"; then
  ok "script shebang rewritten to #!/usr/bin/env bash"
else
  fail "script shebang not rewritten"
fi

if [ -x "${EXT}/usr/bin/fake-demod" ] && grep -Fq "SPA_PLUGIN_DIR" "${EXT}/usr/bin/fake-demod" && grep -Fq "PIPEWIRE_MODULE_DIR" "${EXT}/usr/bin/fake-demod"; then
  ok "usr/bin wrapper exports SPA_PLUGIN_DIR and PIPEWIRE_MODULE_DIR"
else
  fail "usr/bin wrapper missing plugin env vars"
fi

if [ ! -e "${EXT}/opt/demod/fake-demod/share/doc/README" ]; then
  ok "share/doc pruned"
else
  fail "share/doc was not pruned"
fi

DESC_COUNT="$(grep -c "^fake-demod:" "${EXT}/install/slack-desc" || true)"
if [ "$DESC_COUNT" -eq 11 ] && grep -q "|-----handy-ruler" "${EXT}/install/slack-desc"; then
  ok "install/slack-desc valid (11 lines + handy-ruler)"
else
  fail "install/slack-desc invalid (count=${DESC_COUNT})"
fi

# --- Test 3: Arch mismatch refusal ----------------------------------------
WRONG_ARCH="aarch64"
if "$CONVERTER" --patchelf "$PATCHELF_BIN" --input "$TARBALL" --name fake-demod --version 0.1.0 --arch "$WRONG_ARCH" --output-dir "$OUTDIR" >/dev/null 2>&1; then
  fail "arch mismatch was not refused"
else
  ok "arch mismatch (--arch ${WRONG_ARCH}) refused"
fi

# --- Test 4: Hard /nix/store gate refusal on unrewritable literal ---------
LEAK_DIR="${WORK}/leak-closure/nix/store/44444444444444444444444444444444-leak-1.0"
mkdir -p "${LEAK_DIR}/share"
echo "hardcoded /nix/store/short-nonhash-ref" > "${LEAK_DIR}/share/leak.txt"
if "$CONVERTER" --patchelf "$PATCHELF_BIN" --input "${WORK}/leak-closure" --name leak --version 1.0 --output-dir "$OUTDIR" >/dev/null 2>&1; then
  fail "hard /nix/store gate did not fail on unrewritable /nix/store reference"
else
  ok "hard /nix/store gate refused unrewritable /nix/store reference"
fi

# Allow-list escape hatch works when explicitly justified
if "$CONVERTER" --patchelf "$PATCHELF_BIN" --input "${WORK}/leak-closure" --name leak --version 1.0 \
     --allow-store-string "opt/monarchy/leak/share/leak.txt" --output-dir "$OUTDIR" >/dev/null 2>&1; then
  ok "--allow-store-string allow-list works for explicit exception"
else
  fail "--allow-store-string failed"
fi

# --- Test 5: Mixed-architecture refusal (when both cross and host gcc exist)
if [ "$CC" = "riscv64-linux-gnu-gcc" ] && command -v gcc >/dev/null 2>&1; then
  MIX="${WORK}/mix-closure/nix/store/55555555555555555555555555555555-mix-1.0"
  mkdir -p "${MIX}/bin"
  cp "${APP_DIR}/bin/fake-demod" "${MIX}/bin/rv-bin"
  gcc -o "${MIX}/bin/host-bin" "${WORK}/libfake.c" -shared -fPIC
  if "$CONVERTER" --patchelf "$PATCHELF_BIN" --input "${WORK}/mix-closure" --name mix --version 1.0 --output-dir "$OUTDIR" >/dev/null 2>&1; then
    fail "mixed-arch closure was not refused"
  else
    ok "mixed-arch closure (riscv64 + x86_64) refused"
  fi
fi

# --- Test 6: SD image --packages integration (when mkfs tools exist) ------
if command -v sfdisk >/dev/null 2>&1 && command -v mkfs.vfat >/dev/null 2>&1 && command -v mkfs.ext4 >/dev/null 2>&1 && command -v mcopy >/dev/null 2>&1; then
  PKGDIR="${WORK}/sd-pkgs"
  mkdir -p "$PKGDIR"
  cp "$TXZ" "$PKGDIR/"
  SD_IMG="${WORK}/test-sd.img"
  "$SD_BUILDER" --minimal-rootfs --packages "$PKGDIR" --boot-mb 32 --root-mb 32 --output "$SD_IMG" >/dev/null
  if [ -s "$SD_IMG" ]; then
    ok "monarchy-sd-image.sh --packages built $(wc -c < "$SD_IMG")-byte image"
  else
    fail "monarchy-sd-image.sh --packages produced empty image"
  fi
fi

# --- Test 7: Wrapper referencing secondary-store binary + Lua module paths -
WRAP_PRI="66666666666666666666666666666666-fake-mixer-0.1.0"
WRAP_SEC="77777777777777777777777777777777-fake-ui-0.1.0"
WRAP_CLOSURE="${WORK}/wrap-closure"
mkdir -p "${WRAP_CLOSURE}/nix/store/${WRAP_PRI}/bin" \
         "${WRAP_CLOSURE}/nix/store/${WRAP_PRI}/share/lua/5.4" \
         "${WRAP_CLOSURE}/nix/store/${WRAP_SEC}/bin" \
         "${WRAP_CLOSURE}/nix/store/${WRAP_SEC}/lib/lua/5.4"
cp "${APP_DIR}/bin/fake-demod" "${WRAP_CLOSURE}/nix/store/${WRAP_SEC}/bin/fake-ui-bin"
cp -a "${LIB_DIR}" "${WRAP_CLOSURE}/nix/store/"
touch "${WRAP_CLOSURE}/nix/store/${WRAP_PRI}/share/lua/5.4/mod.lua"
touch "${WRAP_CLOSURE}/nix/store/${WRAP_SEC}/lib/lua/5.4/cmod.so"
cat > "${WRAP_CLOSURE}/nix/store/${WRAP_PRI}/bin/fake-mixer" <<EOF
#!/bin/sh
exec /nix/store/${WRAP_SEC}/bin/fake-ui-bin "\$@"
EOF
chmod 0755 "${WRAP_CLOSURE}/nix/store/${WRAP_PRI}/bin/fake-mixer"

WRAP_OUT="${WORK}/wrap-out"
mkdir -p "$WRAP_OUT"
"$CONVERTER" --patchelf "$PATCHELF_BIN" --input "$WRAP_CLOSURE" --name fake-mixer --version 0.1.0 --arch "$EXPECT_ARCH" --output-dir "$WRAP_OUT" >/dev/null
WRAP_TXZ="${WRAP_OUT}/fake-mixer-0.1.0-${EXPECT_ARCH}-1_monarchy.txz"
WRAP_EXT="${WORK}/wrap-ext"
mkdir -p "$WRAP_EXT"
tar -xJf "$WRAP_TXZ" -C "$WRAP_EXT"

if [ -x "${WRAP_EXT}/opt/monarchy/fake-mixer/bin/fake-ui-bin" ] && [ ! -e "${WRAP_EXT}/usr/bin/fake-ui-bin" ]; then
  ok "secondary-store binary auto-staged internally without /usr/bin collision"
else
  fail "secondary-store binary staging or /usr/bin isolation failed"
fi

if grep -Fq "/opt/monarchy/fake-mixer/bin/fake-ui-bin" "${WRAP_EXT}/opt/monarchy/fake-mixer/bin/fake-mixer"; then
  ok "primary wrapper script rewritten to internal staged binary"
else
  fail "primary wrapper script not rewritten to internal staged binary"
fi

if [ -x "${WRAP_EXT}/usr/bin/fake-mixer" ] && grep -Fq "LUA_PATH=" "${WRAP_EXT}/usr/bin/fake-mixer" && grep -Fq "LUA_CPATH=" "${WRAP_EXT}/usr/bin/fake-mixer"; then
  ok "usr/bin wrapper exports LUA_PATH and LUA_CPATH"
else
  fail "usr/bin wrapper missing LUA_PATH/LUA_CPATH"
fi

# --- Test 8: Cross-compiler triple libdir (<store>/*-linux-*/lib) ---------
TRIPLE_DIR="${WORK}/triple-closure/nix/store/88888888888888888888888888888888-fake-app-1.0"
GCCLIB_DIR="${WORK}/triple-closure/nix/store/99999999999999999999999999999999-riscv64-gcc-lib-15.2"
mkdir -p "${TRIPLE_DIR}/bin" "${GCCLIB_DIR}/riscv64-unknown-linux-gnu/lib"
cp "${APP_DIR}/bin/fake-demod" "${TRIPLE_DIR}/bin/fake-demod"
cp -a "${LIB_DIR}" "${WORK}/triple-closure/nix/store/"
"$CC" -shared -fPIC -Wl,-soname,libcrossrt.so.1 -o "${GCCLIB_DIR}/riscv64-unknown-linux-gnu/lib/libcrossrt.so.1" "${WORK}/libfake.c"
TRIPLE_OUT="${WORK}/triple-out"
mkdir -p "$TRIPLE_OUT"
"$CONVERTER" --patchelf "$PATCHELF_BIN" --input "${WORK}/triple-closure" --name fake-app --version 1.0 --arch "$EXPECT_ARCH" --output-dir "$TRIPLE_OUT" >/dev/null
if tar -tJf "${TRIPLE_OUT}/fake-app-1.0-${EXPECT_ARCH}-1_monarchy.txz" | grep -q 'lib/libcrossrt.so.1$'; then
  ok "cross-triple libdir (*-linux-*/lib) shared library bundled"
else
  fail "cross-triple libdir shared library was not bundled"
fi


# --- Test 13: PAM lib/security/*.so relocation + /run/wrappers/bin/ scrubbing ---
PAM_CLOSURE="${WORK}/pam-closure"
PAM_MAIN="${PAM_CLOSURE}/nix/store/66666666666666666666666666666666-fake-pam-app-1.0"
PAM_LIB="${PAM_CLOSURE}/nix/store/77777777777777777777777777777777-linux-pam-1.7.3"
mkdir -p "${PAM_MAIN}/bin" "${PAM_LIB}/lib/security" "${PAM_LIB}/sbin"
cp -a "${CLOSURE}/nix/store/"*-glibc-* "${PAM_CLOSURE}/nix/store/"

cat > "${WORK}/pam_app.c" <<'EOF'
#include <stdio.h>
const char *pw_path = "/run/wrappers/bin/passwd";
int main(void) { puts(pw_path); return 0; }
EOF
cat > "${WORK}/pam_fake.c" <<'EOF'
const char *chkpwd_path = "/run/wrappers/bin/unix_chkpwd";
int pam_sm_authenticate(void) { return chkpwd_path[0] ? 0 : 1; }
EOF
cat > "${WORK}/unix_chkpwd.c" <<'EOF'
int main(void) { return 0; }
EOF

"$CC" -o "${PAM_MAIN}/bin/pam-app" "${WORK}/pam_app.c"
"$CC" -shared -fPIC -o "${PAM_LIB}/lib/security/pam_fake.so" "${WORK}/pam_fake.c"
"$CC" -o "${PAM_LIB}/sbin/unix_chkpwd" "${WORK}/unix_chkpwd.c"

PAM_TXZ="${WORK}/out/fake-pam-app-1.0-${EXPECT_ARCH}-1_monarchy.txz"
"${REPO_ROOT}/scripts/monarchy-nix2txz.sh" \
  --input "$PAM_CLOSURE" \
  --name fake-pam-app \
  --version 1.0 \
  --arch "$EXPECT_ARCH" \
  --prefix /opt/monarchy/fake-pam-app \
  --output "$PAM_TXZ" >/dev/null

PAM_EXT="${WORK}/pam-extract"
mkdir -p "$PAM_EXT"
tar -xJf "$PAM_TXZ" -C "$PAM_EXT"

# shellcheck disable=SC2016
if [ -f "${PAM_EXT}/opt/monarchy/fake-pam-app/lib/security/pam_fake.so" ] && \
   readelf -d "${PAM_EXT}/opt/monarchy/fake-pam-app/lib/security/pam_fake.so" 2>/dev/null | grep -q 'RUNPATH.*\$ORIGIN/\.\.'; then
  # shellcheck disable=SC2016
  ok 'PAM module lib/security/pam_fake.so bundled and RUNPATH set to $ORIGIN/..'
else
  fail "PAM module lib/security/pam_fake.so missing or RUNPATH wrong"
fi

if [ -f "${PAM_EXT}/opt/monarchy/fake-pam-app/bin/unix_chkpwd" ]; then
  ok "linux-pam sbin/unix_chkpwd bundled into bin/unix_chkpwd"
else
  fail "unix_chkpwd not bundled"
fi

if grep -aqr '/run/wrappers/bin/' "${PAM_EXT}/opt/monarchy/fake-pam-app"; then
  fail "/run/wrappers/bin/ string leaked into relocated PAM package"
else
  ok "/run/wrappers/bin/ scrubbed cleanly from ELF binaries"
fi

echo "nix2txz-test.sh: ${PASS} passed, ${FAIL} failed"
[ "$FAIL" -eq 0 ]
