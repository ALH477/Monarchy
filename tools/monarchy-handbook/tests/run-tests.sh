#!/usr/bin/env bash
# tools/monarchy-handbook/tests/run-tests.sh -- test suite for monarchy-handbook.
# Runs CLI, golden, PTY interactive, C11-vs-fasmg parity, and syscall-audit checks.
set -euo pipefail

BIN="${1:?usage: run-tests.sh /path/to/monarchy-handbook}"
REF="${REF:-}"
SYSCALL_AUDIT="${SYSCALL_AUDIT:-}"

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
FIXTURE="$HERE/fixture.md"
HANDBOOK="$HERE/../../../docs/HANDBOOK.md"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok()   { pass=$((pass + 1)); printf "  PASS: %s\n" "$1"; }
bad()  { fail=$((fail + 1)); printf "  FAIL: %s\n" "$1" >&2; }

echo "== monarchy-handbook tests ($BIN) =="

# 1. --version and --help
if "$BIN" --version | grep -q "monarchy-handbook"; then ok "--version"; else bad "--version"; fi
if "$BIN" --help | grep -q -- "--plain"; then ok "--help"; else bad "--help"; fi

# 2. --toc golden on fixture
cat > "$TMP/toc.expected" <<'EOF'
Crown Guide  (L1)
  1. First Steps  (L5)
    Details  (L16)
EOF
"$BIN" --toc --cols 60 "$FIXTURE" > "$TMP/toc.actual"
if cmp -s "$TMP/toc.expected" "$TMP/toc.actual"; then
  ok "--toc golden output"
else
  bad "--toc golden output"
  diff -u "$TMP/toc.expected" "$TMP/toc.actual" >&2 || true
fi

# 3. --plain golden on fixture
cat > "$TMP/plain.expected" <<'EOF'
Crown Guide
===========

Monarchy is simple and honest with plain files and a link.

1. First Steps
--------------

Start by reading the guide carefully so every word wraps
cleanly at sixty columns.

  - First bullet with bold text
  - Second bullet with inline code

  1. Step one
  2. Step two

### Details

  | Always keep a backup before editing /etc.

    monarchy security check

| Key | Action |
----------------------------------------
| q | Quit |
EOF
"$BIN" --plain --cols 60 "$FIXTURE" > "$TMP/plain.actual"
if cmp -s "$TMP/plain.expected" "$TMP/plain.actual"; then
  ok "--plain golden output (wrapping, inline MD, links as text, code, quote, table)"
else
  bad "--plain golden output"
  diff -u "$TMP/plain.expected" "$TMP/plain.actual" >&2 || true
fi

# 3b. Hanging indent: continuation lines of list items align under the item text
cat > "$TMP/lists.md" <<'EOF'
# Lists

1. one
2. two
3. three
4. four
5. five
6. six
7. seven
8. eight
9. nine
10. Ten numbered item with a longer text that wraps onto more lines
    and continues here on an indented line that also wraps around again.
11. Eleven.

- Top bullet item whose text is long enough to wrap several times over
  and whose continuation line is indented by two spaces in the source.

   - Nested bullet item with enough text to wrap onto a second line
     and a continuation line indented five spaces.

> A blockquote whose text is long enough to wrap onto a second line.

After the list.
EOF
cat > "$TMP/lists.expected" <<'EOF'
Lists
=====

  1. one
  2. two
  3. three
  4. four
  5. five
  6. six
  7. seven
  8. eight
  9. nine
  10. Ten numbered item with a longer text
      that wraps onto more lines
      and continues here on an indented
      line that also wraps around again.
  11. Eleven.

  - Top bullet item whose text is long enough
    to wrap several times over
    and whose continuation line is indented
    by two spaces in the source.

    - Nested bullet item with enough text to
      wrap onto a second line
      and a continuation line indented five
      spaces.

  | A blockquote whose text is long enough to
  | wrap onto a second line.

After the list.
EOF
"$BIN" --plain --cols 44 "$TMP/lists.md" > "$TMP/lists.actual"
if cmp -s "$TMP/lists.expected" "$TMP/lists.actual"; then
  ok "--plain hanging indent (bullets, nested bullets, numbered, quotes)"
else
  bad "--plain hanging indent"
  diff -u "$TMP/lists.expected" "$TMP/lists.actual" >&2 || true
fi

# 3c. List-item continuation lines and code blocks inside list items in docs/HANDBOOK.md
if [[ -r "$HANDBOOK" ]]; then
  "$BIN" --plain --cols 50 "$HANDBOOK" > "$TMP/hb50.txt"
  if grep -qx '    under /etc that you can open and read.' "$TMP/hb50.txt" \
    && grep -qx '     together with its checksum file.' "$TMP/hb50.txt" \
    && grep -qx '    sha256sum slackware64-15.0-install-dvd.iso' "$TMP/hb50.txt" \
    && ! grep -qx 'sh' "$TMP/hb50.txt"; then
    ok "HANDBOOK.md list continuations hang; indented fences render as code"
  else
    bad "HANDBOOK.md list continuations / indented fences"
  fi
fi

# 4. --render 24-bit ANSI heraldic palette & structure
"$BIN" --render --cols 80 --rows 24 "$FIXTURE" > "$TMP/render.ansi"
if grep -q "MONARCHY" "$TMP/render.ansi" \
  && grep -q "HANDBOOK" "$TMP/render.ansi" \
  && grep -q "CONTENTS" "$TMP/render.ansi" \
  && grep -q "38;2;198;161;74m" "$TMP/render.ansi" \
  && grep -q "48;2;142;36;36m" "$TMP/render.ansi" \
  && grep -q "38;2;107;153;204m" "$TMP/render.ansi"; then
  ok "--render 24-bit heraldic palette (Or, Gules rubric, Azure link, TOC)"
else
  bad "--render 24-bit heraldic palette"
fi

# 5. --render --no-toc hides TOC header
"$BIN" --render --no-toc --cols 80 --rows 24 "$FIXTURE" > "$TMP/render-notoc.ansi"
if ! grep -q "CONTENTS" "$TMP/render-notoc.ansi" && grep -q "Crown Guide" "$TMP/render-notoc.ansi"; then
  ok "--render --no-toc"
else
  bad "--render --no-toc"
fi

# 5b. TOC sidebar: long titles end in an ellipsis; wide terminals widen the sidebar
if [[ -r "$HANDBOOK" ]]; then
  toc_col() {
    "$BIN" --render --cols "$1" --rows 24 "$HANDBOOK" | python3 -c 'import re, sys
s = sys.stdin.buffer.read().decode("utf-8")
tok = re.compile(r"\x1b\[([0-9;?]*)([A-Za-z])")
rows, row, pos = {}, 0, 0
while pos < len(s):
    m = tok.match(s, pos)
    if m:
        if m.group(2) == "H":
            row = int(m.group(1).split(";")[0] or "1")
        pos = m.end()
        continue
    j = pos
    while j < len(s) and s[j] != "\x1b":
        j += 1
    rows.setdefault(row, []).append(s[pos:j])
    pos = j
for k in sorted(rows):
    line = "".join(rows[k])
    if "\u2502" in line:
        sys.stdout.write(line.split("\u2502")[0] + "\n")
'; }
  toc_col 80 > "$TMP/toc80.txt"
  toc_col 112 > "$TMP/toc112.txt"
  w80=$(awk 'NR == 1 { print length($0) }' "$TMP/toc80.txt")
  w112=$(awk 'NR == 1 { print length($0) }' "$TMP/toc112.txt")
  if grep -q '2\. Getting the ISO…' "$TMP/toc80.txt" \
    && grep -q '2\. Getting the ISO and maki…' "$TMP/toc112.txt" \
    && grep -q '12\. Troubleshooting and help' "$TMP/toc112.txt" \
    && [[ "$w80" -eq 29 && "$w112" -eq 37 ]] \
    && ! grep -q '│' "$TMP/toc112.txt"; then
    ok "TOC ellipsis on truncated titles; sidebar 24 cols wide at 80, 32 cols wide at 112"
  else
    bad "TOC ellipsis / sidebar width (w80=$w80 w112=$w112)"
    cat "$TMP/toc80.txt" "$TMP/toc112.txt" >&2
  fi
fi

# 6. Full docs/HANDBOOK.md smoke
if [[ -r "$HANDBOOK" ]]; then
  if "$BIN" --toc "$HANDBOOK" | grep -q "1. What is Monarchy?" \
    && "$BIN" --plain --cols 78 "$HANDBOOK" | grep -q "Appendix: for hackers" \
    && "$BIN" --render --cols 100 --rows 30 "$HANDBOOK" | grep -q "MONARCHY"; then
    ok "full docs/HANDBOOK.md (--toc, --plain, --render)"
  else
    bad "full docs/HANDBOOK.md"
  fi
fi

# 7. Error handling: missing file, unknown option, >64 KiB file
if ! "$BIN" --plain "$TMP/does-not-exist.md" >/dev/null 2>&1; then ok "missing file fails"; else bad "missing file fails"; fi
if ! "$BIN" --bogus-flag "$FIXTURE" >/dev/null 2>&1; then ok "unknown option fails"; else bad "unknown option fails"; fi
python3 -c "print('a' * 70000)" > "$TMP/huge.md"
rc=0
"$BIN" --plain "$TMP/huge.md" >/dev/null 2>&1 || rc=$?
if [[ "$rc" -eq 2 ]]; then ok ">64 KiB file exits 2"; else bad ">64 KiB file exits 2 (got $rc)"; fi

# 8. Interactive PTY test (keys + terminal restore)
if command -v python3 >/dev/null 2>&1; then
  if python3 - "$BIN" "$FIXTURE" <<'PYEOF'
import os, pty, select, struct, fcntl, termios, time, sys
bin_path, doc_path = sys.argv[1], sys.argv[2]
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"
    os.execv(bin_path, [bin_path, doc_path])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 26, 90, 0, 0))
out = bytearray()
def drain(wait=0.08):
    end = time.time() + wait
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.02)
        if r:
            try:
                c = os.read(fd, 65536)
                if not c: break
                out.extend(c)
            except OSError:
                break
drain(0.15)
for k in [b"j", b"k", b"\t", b"j", b"\r", b"/", b"b", b"a", b"c", b"k", b"u", b"p", b"\r", b"n", b"?", b"\x1b", b"t", b"q"]:
    os.write(fd, k)
    drain(0.06)
_, status = os.waitpid(pid, 0)
os.close(fd)
assert os.WIFEXITED(status) and os.WEXITSTATUS(status) == 0, f"bad exit {status}"
assert b"\x1b[?1049h" in out, "no alt-screen enter"
assert b"\x1b[?25h\x1b[?1049l" in out, "no terminal restore"
assert b"KEYBINDINGS" in out, "help modal not rendered"
PYEOF
  then
    ok "interactive PTY navigation, search, help overlay, and terminal restore"
  else
    bad "interactive PTY test"
  fi
fi

# 9. Byte-for-byte parity between C11 and freestanding fasmg (.ref)
if [[ -n "$REF" && -x "$REF" ]]; then
  echo "== C11 vs freestanding fasmg parity ($REF) =="
  make_pkt() {
    python3 - "$1" "$2" "$3" "$4" "$5" <<'PYEOF'
import struct, sys
mode, cols, rows, path, events_hex = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5]
data = open(path, "rb").read()
sys.stdout.buffer.write(b"MHBR" + struct.pack("<BHHI", mode, cols, rows, len(data)) + data)
if events_hex:
    sys.stdout.buffer.write(bytes.fromhex(events_hex))
PYEOF
  }
  check_parity() {
    local label="$1" mode="$2" cols="$3" rows="$4" path="$5" ev="${6:-}"
    make_pkt "$mode" "$cols" "$rows" "$path" "$ev" > "$TMP/in.bin"
    "$BIN" --raw-protocol < "$TMP/in.bin" > "$TMP/c11.out"
    "$REF" < "$TMP/in.bin" > "$TMP/ref.out"
    if cmp -s "$TMP/c11.out" "$TMP/ref.out"; then
      ok "parity: $label (byte-identical)"
    else
      bad "parity: $label (C11 and fasmg differ)"
    fi
  }
  check_parity "fixture --plain"          1 60 24 "$FIXTURE"
  check_parity "fixture --toc"            2 60 24 "$FIXTURE"
  check_parity "fixture --render"         3 80 24 "$FIXTURE"
  check_parity "lists --plain (hanging indent)" 1 44 24 "$TMP/lists.md"
  check_parity "fixture --render --no-toc" 4 80 24 "$FIXTURE"
  # Scripted interactive TUI events: j, Tab, j, Enter, /, s, t, e, p, Enter, ?, q
  EV="016a000000 0109000000 016a000000 010d000000 012f000000 0173000000 0174000000 0165000000 0170000000 010d000000 013f000000 0171000000"
  check_parity "fixture interactive TUI"  0 84 24 "$FIXTURE" "$EV"
  if [[ -r "$HANDBOOK" ]]; then
    check_parity "HANDBOOK.md --plain"    1 78 30 "$HANDBOOK"
    check_parity "HANDBOOK.md --render"   3 100 30 "$HANDBOOK"
    check_parity "HANDBOOK.md --render 112" 3 112 34 "$HANDBOOK"
  fi

  if [[ -n "$SYSCALL_AUDIT" && -x "$SYSCALL_AUDIT" ]]; then
    if "$SYSCALL_AUDIT" "$REF" > "$TMP/audit.out" 2>&1; then
      ok "syscall-audit.sh on $REF (read, write, exit_group only)"
    else
      bad "syscall-audit.sh on $REF"
      cat "$TMP/audit.out" >&2
    fi
  fi
fi

printf "\nSummary: %d passed, %d failed\n" "$pass" "$fail"
[[ "$fail" -eq 0 ]]
