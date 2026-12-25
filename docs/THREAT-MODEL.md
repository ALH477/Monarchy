# Monarchy Config-Judge Threat Model

## The claim

> **Every security-relevant config Monarchy ships is checked by a small,
> auditable Exsecutor judge before it is applied; a config the judge rejects is
> never applied, and the last config that passed stays in force (fail closed
> to last-known-good).**

**Primary target:** RISC-V 64-bit (`riscv64`, Framework 13 DC-ROMA FML13V01,
StarFive JH7110, Linux 6.18 LTS `PREEMPT_RT`).
**Secondary reference target:** x86-64 real Slackware64 15.0 (official verified
DVD packages + `huge.s` kernel).

---

## Assets protected

1. **Network exposure** (`/etc/monarchy/firewall.conf`, `/etc/monarchy/board.conf`):
   default-deny `nftables` inbound/forward policy, port allowlists, and
   interface/USB-gadget network bring-up.
2. **Remote login** (`/etc/ssh/sshd_config.d/99-monarchy.conf`,
   `/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf`):
   root login refusal, password-auth policy, weak cipher/KEX/MAC rejection,
   and strict scoping of first-boot password login.
3. **Privilege escalation** (`/etc/doas.conf`):
   blocking `nopass` on `root` or `wheel`, blocking `permit :wheel` without
   authentication, and rejecting shell metacharacters or malformed rules.
4. **Kernel attack surface** (`/etc/sysctl.d/99-monarchy-security.conf`,
   `extlinux.conf` kernel command lines):
   preserving `kptr_restrict`, `dmesg_restrict`, ASLR, BPF hardening, link
   protections, reverse-path filtering, and blocking security-weakening boot
   parameters such as `mitigations=off`, `nokaslr`, or `init=/bin/sh`.
5. **Real-time & system availability** (`/etc/monarchy/rtaudio.conf`,
   `/etc/monarchy/audio.conf`, `/etc/monarchy/demod.conf`, `/etc/security/limits.d/99-monarchy-rt.conf`,
   `/etc/monarchy/monarchy.conf`):
   blocking `sched_rt_runtime_us=-1` (which lets a runaway RT thread wedge the
   machine), blocking out-of-range RT priorities or non-existent CPU cores
   (e.g. `DEMOD_RT_CORE=4` on a 4-core JH7110), and preventing malformed
   shell-parsed config files from injecting commands into rc scripts.

---

## In-scope adversaries and failure modes

The judge boundary defends against **untrusted, damaged, or quietly unsafe
configuration data** reaching an apply path:

- **Hand-edit mistakes and typos** (e.g. `PermitRootLogin yes`,
  `RTAUDIO_SCHED_RT_RUNTIME_US="-1"`, reversed port ranges, wrong CPU core).
- **Copied snippets** from blogs or older distros that weaken hardening
  (`mitigations=off`, `kptr_restrict = 0`, weak SSH algorithms, `nopass`).
- **Package `.new` files** or merge leftovers installed during Slackware
  upgrades that overwrite or introduce unvetted directives.
- **Setup-wizard / CLI input** containing shell metacharacters, quoting errors,
  or control characters.
- **Partial, truncated, or oversized writes** (every judge enforces a strict
  input size cap and rejects NUL bytes, non-ASCII control characters, and
  truncated syntax).
- **Missing judge binary or missing judge library** (every applier fails closed
  if `monarchy-judge-lib.sh` or its judge binary is absent or non-executable).

---

## Explicitly out of scope

A config judge is a **configuration integrity and policy gate**, not a
root-containment sandbox. The following are explicitly outside this claim:

- **An attacker who already has `root`** (root can bypass rc scripts, invoke
  `nft`/`sysctl`/`sshd` directly, or replace binaries).
- **Compromised judge binaries or build toolchain** (`exsc`, `fasmg`, `gcc`,
  or the host building the image).
- **Kernel bugs, driver vulnerabilities, or hardware errata** (including the
  ported JH7110 display/HDMI drivers).
- **Physical access to an unlocked machine** or Evil Maid attacks against an
  unencrypted disk.
- **Bootloader / firmware compromise** (SPL, U-Boot, OpenSBI, or SPI flash).
- **Third-party application configs** not listed in the inventory table below.

---

## What "auditable" means

Every judge is written in pure Exsecutor (`*.exsc`, zero external libraries,
no heap allocator, no regex engine, no shell invocation):

- **Small, readable source:** 372 to 1,677 lines of Exsecutor per judge
  (9,311 lines total across all 12 judges, plus a single 154-line C11 I/O host
  `tools/monarchy-judges/src/hospes_judge.c` used when cross-compiling to
  `riscv64` or building via C11).
- **Three-syscall surface:** On x86-64, the freestanding `fasmg` builds have
  **no `PT_INTERP`**, **no dynamic section**, and **no libc**; static linear-sweep
  disassembly (`tools/syscall-audit.sh`) verifies that every one of the 12
  binaries contains only three Linux syscalls: `read (0)`, `write (1)`, and
  `exit_group (231)`. They cannot open files, spawn processes, allocate
  sockets, or touch the network — they read `stdin`, write diagnostics to
  `stderr`, and exit `0` (accept) or `1` (reject).
- **Cross-architecture parity:** All 135 accept/reject corpus cases (including
  oversized-input rejection and all 12 shipped repository configs) are tested
  for identical exit code and stderr output across three builds: C11 x86-64,
  freestanding `fasmg` x86-64 (`ref_parity=135`), and static `riscv64` under
  `qemu-riscv64` (`rv64_parity=135`).
- **Generated rejection catalog:** `docs/JUDGES.md` is generated directly from
  `tests/judges/` so documented rejections cannot drift from tested behavior.

---

## Trust boundary and last-known-good (LKG) semantics

All runtime appliers share `scripts/monarchy-judge-lib.sh` (installed to
`/usr/libexec/monarchy/judge-lib.sh`).

1. **Mandatory judge:** If the judge library or the named judge binary is
   missing or non-executable, the applier logs `REFUSED` and exits non-zero
   without applying anything.
2. **Live config check:** The judge runs on `stdin < "$LIVE_CONF"`.
   - If the judge exits `0`, the applier applies the live config and atomically
     records a copy in `/var/lib/monarchy/lkg/<name>` (mode `0600`/`0644`
     under root-owned `/var/lib/monarchy/lkg`).
   - If the judge exits non-zero, the live config is **never applied** and
     never saved to LKG.
3. **Fail-closed fallback order** when the live config is rejected:
   1. **Last-known-good (`/var/lib/monarchy/lkg/<name>`):** re-judged before
      use; if valid, applied so the last passing policy stays in force, and
      the applier exits non-zero to signal operator attention.
   2. **Shipped default (`/usr/share/monarchy/defaults/<name>`):** on first
      boot before any LKG exists, re-judged before use; if valid, applied
      instead of leaving the subsystem unconfigured.
   3. **Refusal / built-in default-deny:** if no valid live, LKG, or shipped
      default exists:
      - `rc.firewall` keeps any already-loaded `inet monarchy` table, or
        loads its built-in default-deny inbound/forward ruleset.
      - `rc.sshd-monarchy` / `rc.sshd` refuses to start `sshd`.
      - `rc.sysctl-monarchy`, `rc.rtaudio`, `rc.audio`, `rc.demod`, and
        `demod-user-start` refuse to apply and exit non-zero.
      - `rc.inet1` falls back to safe built-in defaults (no USB gadget,
        standard wired DHCP patterns).
      - `image/monarchy-sd-image.sh`, `installer/monarchy-postinstall.sh`,
        and `scripts/monarchy-harden.sh` abort the build/install.

---

## Residual risks and honest caveats

1. **Missing or unusable `nft` binary (fail-closed by default):**
   The first real Slackware64 15.0 boot test caught a real claim-breaking bug:
   Slackware 15.0's `nft` links against `libxtables.so.12` (provided by the
   `iptables` package), which was missing from `packages/security.list`.
   The first real RISC-V `nftables` boot test caught a second real bug: the
   minimal RISC-V rootfs lacked `/etc/protocols`, causing `nft` to fail
   resolving `ipv6-icmp`.
   - **Mitigation:** `iptables` is included in `packages/security.list`, the
     RISC-V SD image builder now ships `/etc/protocols` and cross-built
     `nftables` 1.1.7 with built-in `CONFIG_NF_TABLES=y` in the 6.18.71
     `PREEMPT_RT` and 6.6.20 kernels.
   - **Fail-closed enforcement:** `rc.firewall` checks that `nft` is present
     on `PATH` and that `nft --version` succeeds before loading rules. If
     `nft` is **missing**, **unusable**, or fails to load a ruleset,
     `rc.firewall` logs `FATAL`, removes `/run/monarchy-firewall.loaded`,
     and writes `/run/monarchy-firewall.failed`. When `rc.inet1` sees
     `/run/monarchy-firewall.failed`, it keeps external network interfaces
     down (loopback only) and exits non-zero.
   - **Explicit bring-up opt-out:** Only when an administrator explicitly sets
     `MONARCHY_ALLOW_UNFIREWALLED=yes` in `rc.inet1`'s environment will
     external interfaces be brought up without a loaded firewall. Both
     missing-`nft` and unusable-`nft` fail-closed paths are proven in
     `tests/judges/test-appliers.sh` and `tests/boot/riscv64-claim.sh`.
2. **Hardware verification pending:**
   Both boot proofs run in QEMU (`qemu-system-riscv64` on Linux 6.18.71
   `PREEMPT_RT` with real `nftables` 1.1.7, and `qemu-system-x86_64` on
   real Slackware64 15.0). Physical FML13V01 hardware testing (display, HDMI,
   live USB audio, `cyclictest` jitter) is the next gate before dropping the
   pre-release label.
3. **C11 static vs freestanding builds:**
   On x86-64, freestanding `fasmg` builds have zero libc and pass the
   3-syscall audit directly. On `riscv64` (and on x86-64 hosts without
   `exsc`/`fasmg`), judges are built as static C11 binaries from the
   committed `gen/*.gen.c` + `hospes_judge.c`, which link static `libc`
   startup code in addition to `read`/`write`/`exit_group`. Their validation
   logic is bit-for-bit emitted from the same `.exsc` source and verified by
   135/135 parity tests.

---

## Config-to-judge inventory

| Config file | Judge binary | `.exsc` lines | Applier(s) | Fail mode (when rejected) | Proof / Test |
|---|---|---:|---|---|---|
| `/etc/monarchy/monarchy.conf` | `monarchy-confcheck` | 424 | `monarchy-harden.sh`, `monarchy-postinstall.sh` | Refuses apply/install (exit 1) | `tests/judges/run-corpus.sh` (conf) |
| `/etc/monarchy/firewall.conf` | `monarchy-fwcheck` | 618 | `etc/rc.d/rc.firewall`, `monarchy-harden.sh`, `monarchy-postinstall.sh` | Keeps LKG -> default -> already-loaded table -> built-in default-deny; if `nft` unusable, writes fail marker & `rc.inet1` blocks external NICs | `run-corpus.sh`, `test-appliers.sh`, `riscv64-claim.sh`, `slackware64-claim.sh` |
| `/etc/ssh/sshd_config.d/99-monarchy.conf` | `monarchy-sshdcheck` | 1,464 | `etc/rc.d/rc.sshd-monarchy`, `etc/rc.d/rc.sshd`, `monarchy-harden.sh`, `monarchy-postinstall.sh` | Reverts drop-in to LKG/default; if none valid, refuses to start `sshd` | `run-corpus.sh`, `test-appliers.sh`, `riscv64-claim.sh`, `slackware64-claim.sh` |
| `/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf` | `monarchy-sshd-firstboot-check` | 568 | `etc/rc.d/rc.sshd-monarchy`, `etc/rc.d/rc.sshd`, `image/monarchy-sd-image.sh` | Reverts to LKG/default or refuses `sshd` start / image build | `run-corpus.sh`, `riscv64-claim.sh` |
| `/etc/sysctl.d/99-monarchy-security.conf` | `monarchy-sysctlcheck` | 1,677 | `etc/rc.d/rc.sysctl-monarchy`, `monarchy-harden.sh`, `monarchy-postinstall.sh` | Applies LKG -> default; if none valid, refuses apply (exit 1) | `run-corpus.sh`, `riscv64-claim.sh`, `slackware64-claim.sh` |
| `/etc/doas.conf` (`etc/doas.conf.example`) | `monarchy-doascheck` | 507 | `monarchy-harden.sh`, `monarchy-postinstall.sh` | Refuses install/apply (exit 1) | `run-corpus.sh` (doas) |
| `extlinux.conf` (kernel `append` lines) | `monarchy-cmdlinecheck` | 903 | `image/monarchy-sd-image.sh` | Refuses SD image build (exit 1) | `run-corpus.sh`, `riscv64-claim.sh` (build-time `mitigations=off` test) |
| `/etc/monarchy/demod.conf` | `monarchy-demodcheck` | 710 | `etc/rc.d/rc.demod`, `scripts/demod-user-start`, `scripts/demod-rt-pinned` | Falls back to LKG -> default; if none valid, refuses launch (exit 1) | `run-corpus.sh`, `test-appliers.sh`, `riscv64-claim.sh` |
| `/etc/monarchy/rtaudio.conf` | `monarchy-rtaudiocheck` | 1,056 | `etc/rc.d/rc.rtaudio` | Falls back to LKG -> default; if none valid, refuses tuning (exit 1) | `run-corpus.sh`, `test-appliers.sh`, `riscv64-claim.sh`, `slackware64-claim.sh` |
| `/etc/security/limits.d/99-monarchy-rt.conf` | `monarchy-limitscheck` | 372 | `monarchy-postinstall.sh`, `monarchy-harden.sh` | Refuses install/apply (exit 1) | `run-corpus.sh` (limits) |
| `/etc/monarchy/board.conf` (`boards/*/board.conf`) | `monarchy-boardcheck` | 505 | `etc/rc.d/rc.inet1`, `etc/rc.d/rc.banner`, `image/monarchy-sd-image.sh` | Falls back to LKG -> default -> safe built-in defaults | `run-corpus.sh`, `test-appliers.sh` |
| `/etc/monarchy/audio.conf` | `monarchy-audiocheck` | 507 | `etc/rc.d/rc.audio` | Falls back to LKG -> default; cross-file checks `AUDIO_JACK_PRIO < DEMOD_RT_PRIO` & CPU disjointness; refuses if none valid (exit 1) | `run-corpus.sh`, `audio-routing-test.sh`, `riscv64-audio.sh` |

## Evidence

- Generated rejection catalog: [`docs/JUDGES.md`](JUDGES.md)
- RISC-V 64-bit `PREEMPT_RT` boot proof log: [`tests/boot/evidence/riscv64-claim.log`](../tests/boot/evidence/riscv64-claim.log)
- RISC-V 64-bit USB audio auto-routing boot proof log: [`tests/boot/evidence/riscv64-audio.log`](../tests/boot/evidence/riscv64-audio.log)
- Real Slackware64 15.0 boot proof log: [`tests/boot/evidence/slackware64-15.0-claim.log`](../tests/boot/evidence/slackware64-15.0-claim.log)
