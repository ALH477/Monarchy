# MonarchyOS Config Judges — Rejected-Case Catalog

> **Auto-generated** from `tests/judges/<kind>/{accept,reject}/*` by
> `scripts/monarchy-gen-judges-doc.sh`. Do not edit by hand; CI verifies
> this document matches the live corpus with `--check`.

Every security-relevant configuration file in MonarchyOS is validated before
it is applied by a dedicated pure-Exsecutor judge binary. Each judge:

- Reads only standard input (`< config`) and writes its verdict to standard output.
- Enforces a closed allowlist of keys/directives, strict value bounds, and a 64 KiB size cap.
- Makes **only three Linux syscalls** (`read`, `write`, `exit_group`) in its freestanding `fasmg` build.
- Cross-compiles to static `riscv64` from committed portable C11 (`.gen.c`) with byte-identical output.
- Exits `0` on accept, `1` on reject, `2` on oversize input (`> 65536` bytes).

## Summary

| Judge | Config | Accept cases | Reject cases |
|---|---|---:|---:|
| `monarchy-confcheck` | `/etc/monarchy/monarchy.conf` | 2 | 5 |
| `monarchy-fwcheck` | `/etc/monarchy/firewall.conf` | 2 | 6 |
| `monarchy-sshdcheck` | `/etc/ssh/sshd_config.d/99-monarchy.conf` | 2 | 11 |
| `monarchy-sshd-firstboot-check` | `/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf` | 2 | 6 |
| `monarchy-sysctlcheck` | `/etc/sysctl.d/99-monarchy-security.conf` | 2 | 7 |
| `monarchy-doascheck` | `/etc/doas.conf` | 3 | 8 |
| `monarchy-cmdlinecheck` | `boards/framework13-riscv/extlinux.conf` | 3 | 14 |
| `monarchy-demodcheck` | `/etc/monarchy/demod.conf` | 2 | 7 |
| `monarchy-rtaudiocheck` | `/etc/monarchy/rtaudio.conf` | 1 | 7 |
| `monarchy-limitscheck` | `/etc/security/limits.d/99-monarchy-audio.conf` | 2 | 6 |
| `monarchy-boardcheck` | `/etc/monarchy/board.conf` | 2 | 6 |
| `monarchy-audiocheck` | `/etc/monarchy/audio.conf` | 3 | 10 |

## `monarchy-confcheck` (`/etc/monarchy/monarchy.conf`)

### Reject: `01-shell-injection`

Input:
```text
MONARCHY_HOSTNAME="$(id)"
```

Judge output (exit 1):
```text
monarchy-confcheck: line 1, column 20: shell metacharacter in value ($ ` backslash ; | & < > ( ) { } ')
monarchy-confcheck: 1 error
```

### Reject: `02-unquoted-value`

Input:
```text
MONARCHY_HOSTNAME=monarchy
```

Judge output (exit 1):
```text
monarchy-confcheck: line 1, column 19: unquoted value (values must be in double quotes)
monarchy-confcheck: 1 error
```

### Reject: `03-duplicate-key`

Input:
```text
MONARCHY_HOSTNAME="a"
MONARCHY_HOSTNAME="b"
```

Judge output (exit 1):
```text
monarchy-confcheck: line 2: duplicate key (first set on line 1)
monarchy-confcheck: 1 error
```

### Reject: `04-crlf-line-ending`

Input:
```text
MONARCHY_HOSTNAME="monarchy"
```

Judge output (exit 1):
```text
monarchy-confcheck: line 1, column 29: carriage return (CRLF line endings are not allowed)
monarchy-confcheck: 1 error
```

### Reject: `05-backtick-injection`

Input:
```text
MONARCHY_KEYMAP="`reboot`"
```

Judge output (exit 1):
```text
monarchy-confcheck: line 1, column 18: shell metacharacter in value ($ ` backslash ; | & < > ( ) { } ')
monarchy-confcheck: 1 error
```


## `monarchy-fwcheck` (`/etc/monarchy/firewall.conf`)

### Reject: `01-unknown-key`

Input:
```text
ALLOW_ALL="yes"
```

Judge output (exit 1):
```text
monarchy-fwcheck: line 1, column 1: unknown key (not in firewall.conf allowlist)
monarchy-fwcheck: 1 error
```

### Reject: `02-port-out-of-range`

Input:
```text
ALLOW_TCP_PORTS="70000"
```

Judge output (exit 1):
```text
monarchy-fwcheck: line 1, column 18: invalid port (expected 1..65535 without leading zeros)
monarchy-fwcheck: 1 error
```

### Reject: `03-reversed-port-range`

Input:
```text
ALLOW_TCP_PORTS="9000-8000"
```

Judge output (exit 1):
```text
monarchy-fwcheck: line 1, column 18: inverted port range (start must be <= end)
monarchy-fwcheck: 1 error
```

### Reject: `04-invalid-boolean`

Input:
```text
ALLOW_ICMP="true"
```

Judge output (exit 1):
```text
monarchy-fwcheck: line 1, column 13: invalid boolean value (expected yes or no)
monarchy-fwcheck: 1 error
```

### Reject: `05-shell-injection`

Input:
```text
ALLOW_TCP_PORTS="22; nft flush ruleset"
```

Judge output (exit 1):
```text
monarchy-fwcheck: line 1, column 20: shell metacharacter in value
monarchy-fwcheck: 1 error
```

### Reject: `06-duplicate-key`

Input:
```text
ALLOW_ICMP="yes"
ALLOW_ICMP="no"
```

Judge output (exit 1):
```text
monarchy-fwcheck: line 2: duplicate key (first set on line 1)
monarchy-fwcheck: 1 error
```


## `monarchy-sshdcheck` (`/etc/ssh/sshd_config.d/99-monarchy.conf`)

### Reject: `01-permit-root-login-yes`

Input:
```text
PermitRootLogin yes
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 17: PermitRootLogin must be 'no' or 'prohibit-password'
monarchy-sshdcheck: 1 error
```

### Reject: `02-password-auth-yes`

Input:
```text
PasswordAuthentication yes
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 24: PasswordAuthentication must be 'no' (use 50-monarchy-firstboot.conf for first-boot)
monarchy-sshdcheck: 1 error
```

### Reject: `03-empty-passwords-yes`

Input:
```text
PermitEmptyPasswords yes
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 22: PermitEmptyPasswords must be 'no'
monarchy-sshdcheck: 1 error
```

### Reject: `04-weak-cipher-cbc`

Input:
```text
Ciphers aes128-cbc
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 9: weak or unknown Ciphers entry
monarchy-sshdcheck: 1 error
```

### Reject: `05-weak-mac-sha1`

Input:
```text
MACs hmac-sha1
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 6: weak or unknown MACs entry
monarchy-sshdcheck: 1 error
```

### Reject: `06-weak-kex-group1`

Input:
```text
KexAlgorithms diffie-hellman-group1-sha1
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 15: weak or unknown KexAlgorithms entry
monarchy-sshdcheck: 1 error
```

### Reject: `07-match-block-forbidden`

Input:
```text
Match User root
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 1: sshd directive not in Monarchy allowlist (Match/Include/unknown forbidden)
monarchy-sshdcheck: 1 error
```

### Reject: `08-unknown-directive`

Input:
```text
AuthorizedKeysCommand /bin/sh
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 1: sshd directive not in Monarchy allowlist (Match/Include/unknown forbidden)
monarchy-sshdcheck: 1 error
```

### Reject: `09-allow-root-user`

Input:
```text
AllowUsers root
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 12: invalid or forbidden user in AllowUsers (root forbidden)
monarchy-sshdcheck: 1 error
```

### Reject: `10-x11-forwarding-yes`

Input:
```text
X11Forwarding yes
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 15: X11Forwarding must be 'no'
monarchy-sshdcheck: 1 error
```

### Reject: `11-max-auth-tries-too-high`

Input:
```text
MaxAuthTries 20
```

Judge output (exit 1):
```text
monarchy-sshdcheck: line 1, column 14: MaxAuthTries must be in 1..6
monarchy-sshdcheck: 1 error
```


## `monarchy-sshd-firstboot-check` (`/etc/ssh/sshd_config.d/50-monarchy-firstboot.conf`)

### Reject: `01-permit-root-login-yes`

Input:
```text
PasswordAuthentication yes
PermitRootLogin yes
```

Judge output (exit 1):
```text
monarchy-sshd-firstboot-check: line 2, column 17: PermitRootLogin must be no in first-boot drop-in
monarchy-sshd-firstboot-check: 1 error
```

### Reject: `02-permit-root-prohibit-password`

Input:
```text
PermitRootLogin prohibit-password
```

Judge output (exit 1):
```text
monarchy-sshd-firstboot-check: line 1, column 17: PermitRootLogin must be no in first-boot drop-in
monarchy-sshd-firstboot-check: 1 error
```

### Reject: `03-empty-passwords-yes`

Input:
```text
PermitEmptyPasswords yes
```

Judge output (exit 1):
```text
monarchy-sshd-firstboot-check: line 1, column 22: PermitEmptyPasswords must be no
monarchy-sshd-firstboot-check: 1 error
```

### Reject: `04-allow-root-user`

Input:
```text
AllowUsers root
```

Judge output (exit 1):
```text
monarchy-sshd-firstboot-check: line 1, column 12: invalid/root user in AllowUsers
monarchy-sshd-firstboot-check: 1 error
```

### Reject: `05-disallowed-directive-ciphers`

Input:
```text
Ciphers aes128-cbc
```

Judge output (exit 1):
```text
monarchy-sshd-firstboot-check: line 1, column 1: directive not allowed in 50-monarchy-firstboot.conf
monarchy-sshd-firstboot-check: 1 error
```

### Reject: `06-match-block`

Input:
```text
Match all
```

Judge output (exit 1):
```text
monarchy-sshd-firstboot-check: line 1, column 1: directive not allowed in 50-monarchy-firstboot.conf
monarchy-sshd-firstboot-check: 1 error
```


## `monarchy-sysctlcheck` (`/etc/sysctl.d/99-monarchy-security.conf`)

### Reject: `01-disable-kptr-restrict`

Input:
```text
kernel.kptr_restrict = 0
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 1, column 24: sysctl value violates Monarchy hardening policy
monarchy-sysctlcheck: 1 error
```

### Reject: `02-disable-aslr`

Input:
```text
kernel.randomize_va_space = 0
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 1, column 29: sysctl value violates Monarchy hardening policy
monarchy-sysctlcheck: 1 error
```

### Reject: `03-disable-rt-throttle`

Input:
```text
kernel.sched_rt_runtime_us = -1
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 1, column 30: value must be a non-negative integer without leading zeros
monarchy-sysctlcheck: 1 error
```

### Reject: `04-enable-ip-redirects`

Input:
```text
net.ipv4.conf.all.accept_redirects = 1
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 1, column 38: sysctl value violates Monarchy hardening policy
monarchy-sysctlcheck: 1 error
```

### Reject: `05-unknown-sysctl-key`

Input:
```text
kernel.core_pattern = |/bin/sh
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 1, column 23: shell metacharacter not allowed
monarchy-sysctlcheck: 1 error
```

### Reject: `06-disable-dmesg-restrict`

Input:
```text
kernel.dmesg_restrict = 0
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 1, column 25: sysctl value violates Monarchy hardening policy
monarchy-sysctlcheck: 1 error
```

### Reject: `07-duplicate-key`

Input:
```text
kernel.kptr_restrict = 2
kernel.kptr_restrict = 2
```

Judge output (exit 1):
```text
monarchy-sysctlcheck: line 2, column 1: duplicate sysctl key
monarchy-sysctlcheck: 1 error
```


## `monarchy-doascheck` (`/etc/doas.conf`)

### Reject: `01-unbounded-nopass-wheel`

Input:
```text
permit nopass :wheel
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 1: unbounded 'permit nopass' is forbidden (must specify 'cmd /abs/path')
monarchy-doascheck: 1 error
```

### Reject: `02-unbounded-nopass-user`

Input:
```text
permit nopass alice as root
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 1: unbounded 'permit nopass' is forbidden (must specify 'cmd /abs/path')
monarchy-doascheck: 1 error
```

### Reject: `03-nopass-and-persist`

Input:
```text
permit nopass persist :wheel cmd /sbin/reboot
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 23: cannot combine 'nopass' and 'persist'
monarchy-doascheck: 1 error
```

### Reject: `04-setenv-forbidden`

Input:
```text
permit setenv { LD_PRELOAD } :wheel
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 15: shell metacharacter not allowed
monarchy-doascheck: 1 error
```

### Reject: `05-relative-cmd-path`

Input:
```text
permit nopass :wheel cmd reboot
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 26: cmd must be an absolute path without '..'
monarchy-doascheck: 1 error
```

### Reject: `06-path-traversal-cmd`

Input:
```text
permit nopass :wheel cmd /sbin/../bin/sh
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 26: cmd must be an absolute path without '..'
monarchy-doascheck: 1 error
```

### Reject: `07-shell-metacharacter`

Input:
```text
permit :wheel cmd /bin/sh args -c;id
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 34: shell metacharacter not allowed
monarchy-doascheck: 1 error
```

### Reject: `08-root-identity`

Input:
```text
permit nopass root cmd /sbin/reboot
```

Judge output (exit 1):
```text
monarchy-doascheck: line 1, column 15: invalid or forbidden identity (must be non-root user or :group; setenv/wildcards forbidden)
monarchy-doascheck: 1 error
```


## `monarchy-cmdlinecheck` (`boards/framework13-riscv/extlinux.conf`)

### Reject: `01-mitigations-off`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT mitigations=off
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: forbidden security-weakening kernel parameter
monarchy-cmdlinecheck: 1 error
```

### Reject: `02-nokaslr`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT nokaslr
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: forbidden security-weakening kernel parameter
monarchy-cmdlinecheck: 1 error
```

### Reject: `03-init-on-normal-label`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT init=/bin/sh
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: init= override forbidden outside monarchy-rt-single recovery entry
monarchy-cmdlinecheck: 1 error
```

### Reject: `04-selinux-zero`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT selinux=0
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: forbidden security-weakening kernel parameter
monarchy-cmdlinecheck: 1 error
```

### Reject: `05-debug-param`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT debug
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: forbidden security-weakening kernel parameter
monarchy-cmdlinecheck: 1 error
```

### Reject: `06-isolcpus-cpu-out-of-range`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT isolcpus=2,4 irqaffinity=0,1
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: isolcpus= contains CPU outside 4-core JH7110 (0..3)
monarchy-cmdlinecheck: 1 error
```

### Reject: `07-isolcpus-all-four-cores`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT isolcpus=0-3
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: isolcpus= isolates all 4 CPUs (must leave >=1 housekeeping CPU)
monarchy-cmdlinecheck: 1 error
```

### Reject: `08-isolcpus-irqaffinity-overlap`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT isolcpus=1,2,3 irqaffinity=0,1
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3: isolcpus= and irqaffinity= overlap
monarchy-cmdlinecheck: 1 error
```

### Reject: `09-shell-meta-in-append`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01) -- Ave Christus Rex
label monarchy-rt
    append root=LABEL=MONARCHY_ROOT $(id)
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 3, column 37: shell metacharacter in kernel append line
monarchy-cmdlinecheck: 1 error
```

### Reject: `10-cornerstone-stripped`

Input:
```text
menu title MonarchyOS (Framework 13 RISC-V / FML13V01)
label monarchy-rt
    kernel /Image
    append console=ttyS0,115200n8 root=LABEL=MONARCHY_ROOT rootwait rw
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 1: cornerstone missing: 'menu title' must carry 'Ave Christus Rex'
monarchy-cmdlinecheck: 1 error
```

### Reject: `11-cornerstone-replaced`

Input:
```text
menu title MonarchyOS -- Ave Caesar Rex
label monarchy-rt
    kernel /Image
    append console=ttyS0,115200n8 root=LABEL=MONARCHY_ROOT rootwait rw
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 1: cornerstone missing: 'menu title' must carry 'Ave Christus Rex'
monarchy-cmdlinecheck: 1 error
```

### Reject: `12-cornerstone-case-changed`

Input:
```text
menu title MonarchyOS -- ave christus rex
label monarchy-rt
    kernel /Image
    append console=ttyS0,115200n8 root=LABEL=MONARCHY_ROOT rootwait rw
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 1: cornerstone missing: 'menu title' must carry 'Ave Christus Rex'
monarchy-cmdlinecheck: 1 error
```

### Reject: `13-cornerstone-only-in-comment`

Input:
```text
# menu title MonarchyOS -- Ave Christus Rex
menu title MonarchyOS
label monarchy-rt
    kernel /Image
    append console=ttyS0,115200n8 root=LABEL=MONARCHY_ROOT rootwait rw
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 1: cornerstone missing: 'menu title' must carry 'Ave Christus Rex'
monarchy-cmdlinecheck: 1 error
```

### Reject: `14-cornerstone-only-in-menu-label`

Input:
```text
menu title MonarchyOS
label monarchy-rt
    kernel /Image
    append console=ttyS0,115200n8 root=LABEL=MONARCHY_ROOT rootwait rw
    menu label MonarchyOS -- Ave Christus Rex
```

Judge output (exit 1):
```text
monarchy-cmdlinecheck: line 1: cornerstone missing: 'menu title' must carry 'Ave Christus Rex'
monarchy-cmdlinecheck: 1 error
```


## `monarchy-demodcheck` (`/etc/monarchy/demod.conf`)

### Reject: `01-rt-core-outside-rt-cpus`

Input:
```text
DEMOD_RT_CPUS="2-3"
DEMOD_RT_CORE="4"
DEMOD_HOUSEKEEPING_CPUS="0-1"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 4: DEMOD_RT_CORE is not in DEMOD_RT_CPUS
monarchy-demodcheck: 1 error
```

### Reject: `02-overlapping-rt-and-hk-cpus`

Input:
```text
DEMOD_RT_CPUS="1-3"
DEMOD_HOUSEKEEPING_CPUS="0-1"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 3: DEMOD_RT_CPUS and DEMOD_HOUSEKEEPING_CPUS overlap
monarchy-demodcheck: 1 error
```

### Reject: `03-rt-prio-exceeds-cap`

Input:
```text
DEMOD_RT_PRIO="95"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 1, column 16: DEMOD_RT_PRIO exceeds safe cap 89
monarchy-demodcheck: 1 error
```

### Reject: `04-root-demod-user`

Input:
```text
DEMOD_USER="root"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 1, column 13: DEMOD_USER must be a valid non-root username
monarchy-demodcheck: 1 error
```

### Reject: `05-shell-injection`

Input:
```text
DEMOD_USER="$(id)"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 1, column 13: shell metacharacter not allowed
monarchy-demodcheck: 1 error
```

### Reject: `06-relative-control-sock`

Input:
```text
DEMOD_CONTROL_SOCK="../tmp/evil.sock"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 1, column 21: DEMOD_CONTROL_SOCK must be empty or a safe absolute path
monarchy-demodcheck: 1 error
```

### Reject: `07-unknown-key`

Input:
```text
DEMOD_EXEC="/bin/sh"
```

Judge output (exit 1):
```text
monarchy-demodcheck: line 1, column 1: unknown key in demod.conf
monarchy-demodcheck: 1 error
```


## `monarchy-rtaudiocheck` (`/etc/monarchy/rtaudio.conf`)

### Reject: `01-sched-rt-runtime-minus-one`

Input:
```text
RTAUDIO_SCHED_RT_RUNTIME_US="-1"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 1, column 30: RTAUDIO_SCHED_RT_RUNTIME_US must be in 100000..990000 (-1 is forbidden)
monarchy-rtaudiocheck: 1 error
```

### Reject: `02-irq-prio-above-engine`

Input:
```text
RTAUDIO_IRQ_USB_PRIO="85"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 1, column 23: IRQ priority must be <= 79 (below demod-rt)
monarchy-rtaudiocheck: 1 error
```

### Reject: `03-overlapping-hk-and-isol-cpus`

Input:
```text
RTAUDIO_HOUSEKEEPING_CPUS="0-2"
RTAUDIO_HOUSEKEEPING_MASK="7"
RTAUDIO_ISOL_CPUS="2-3"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 4: RTAUDIO_HOUSEKEEPING_CPUS and RTAUDIO_ISOL_CPUS overlap
monarchy-rtaudiocheck: 1 error
```

### Reject: `04-mismatched-hex-mask`

Input:
```text
RTAUDIO_HOUSEKEEPING_CPUS="0-1"
RTAUDIO_HOUSEKEEPING_MASK="f"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 3: RTAUDIO_HOUSEKEEPING_MASK does not match RTAUDIO_HOUSEKEEPING_CPUS
monarchy-rtaudiocheck: 1 error
```

### Reject: `05-invalid-governor`

Input:
```text
RTAUDIO_GOVERNOR="turbo"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 1, column 19: invalid cpufreq governor
monarchy-rtaudiocheck: 1 error
```

### Reject: `06-shell-injection-in-regex`

Input:
```text
RTAUDIO_IRQ_USB_REGEX="usb;id"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 1, column 27: shell metacharacter not allowed
monarchy-rtaudiocheck: 1 error
```

### Reject: `07-unknown-key`

Input:
```text
RTAUDIO_RUN="reboot"
```

Judge output (exit 1):
```text
monarchy-rtaudiocheck: line 1, column 1: unknown key in rtaudio.conf
monarchy-rtaudiocheck: 1 error
```


## `monarchy-limitscheck` (`/etc/security/limits.d/99-monarchy-audio.conf`)

### Reject: `01-wildcard-domain`

Input:
```text
* - rtprio 80
```

Judge output (exit 1):
```text
monarchy-limitscheck: line 1, column 1: wildcard '*' domain forbidden for RT limits
monarchy-limitscheck: 1 error
```

### Reject: `02-root-domain`

Input:
```text
root - rtprio 95
```

Judge output (exit 1):
```text
monarchy-limitscheck: line 1, column 1: invalid or forbidden domain (root/wildcard not allowed)
monarchy-limitscheck: 1 error
```

### Reject: `03-rtprio-99-exceeds-cap`

Input:
```text
@audio - rtprio 99
```

Judge output (exit 1):
```text
monarchy-limitscheck: line 1, column 17: rtprio exceeds safe cap 95
monarchy-limitscheck: 1 error
```

### Reject: `04-nice-out-of-range`

Input:
```text
@audio - nice -25
```

Judge output (exit 1):
```text
monarchy-limitscheck: line 1, column 15: nice must be in -20..19
monarchy-limitscheck: 1 error
```

### Reject: `05-unknown-item`

Input:
```text
@audio - nofile 999999
```

Judge output (exit 1):
```text
monarchy-limitscheck: line 1, column 10: item not in audio limits allowlist (rtprio, memlock, nice)
monarchy-limitscheck: 1 error
```

### Reject: `06-shell-metacharacter`

Input:
```text
@audio - rtprio $(id)
```

Judge output (exit 1):
```text
monarchy-limitscheck: line 1, column 17: shell metacharacter not allowed
monarchy-limitscheck: 1 error
```


## `monarchy-boardcheck` (`/etc/monarchy/board.conf`)

### Reject: `01-root-default-user`

Input:
```text
DHCP_TIMEOUT="999"
```

Judge output (exit 1):
```text
monarchy-boardcheck: line 1, column 15: DHCP_TIMEOUT must be in 1..120
monarchy-boardcheck: 1 error
```

### Reject: `02-unsupported-arch`

Input:
```text
USB_GADGET_IP="999.0.0.1"
```

Judge output (exit 1):
```text
monarchy-boardcheck: line 1, column 16: invalid IPv4 address in USB_GADGET_IP
monarchy-boardcheck: 1 error
```

### Reject: `03-path-traversal-dtb`

Input:
```text
USB_GADGET_ETHER="maybe"
```

Judge output (exit 1):
```text
monarchy-boardcheck: line 1, column 19: USB_GADGET_ETHER must be yes or no
monarchy-boardcheck: 1 error
```

### Reject: `04-shell-injection`

Input:
```text
DHCP_INTERFACES="eth0;reboot"
```

Judge output (exit 1):
```text
monarchy-boardcheck: line 1, column 22: shell metacharacter not allowed
monarchy-boardcheck: 1 error
```

### Reject: `05-unknown-key`

Input:
```text
BOARD_BACKDOOR="yes"
```

Judge output (exit 1):
```text
monarchy-boardcheck: line 1, column 1: unknown key in board.conf
monarchy-boardcheck: 1 error
```

### Reject: `06-boot-splash-invalid`

Input:
```text
DHCP_INTERFACES="eth* enx* enp* usb*"
DHCP_TIMEOUT="8"
USB_GADGET_ETHER="no"
USB_GADGET_IP="10.55.0.1"
USB_GADGET_NETMASK="255.255.255.0"
USB_GADGET_DHCP="yes"
SHOW_LOGIN_BANNER="yes"
BOOT_SPLASH="maybe"
```

Judge output (exit 1):
```text
monarchy-boardcheck: line 8, column 14: BOOT_SPLASH must be yes or no
monarchy-boardcheck: 1 error
```


## `monarchy-audiocheck` (`/etc/monarchy/audio.conf`)

### Reject: `01-unknown-key`

Input:
```text
AUDIO_AUTO="yes"
AUDIO_PULSE="yes"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 2, column 1: unknown key in audio.conf
monarchy-audiocheck: 1 error
```

### Reject: `02-bad-rate`

Input:
```text
AUDIO_RATE="22050"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 13: AUDIO_RATE must be 44100, 48000, 88200, 96000, 176400, or 192000
monarchy-audiocheck: 1 error
```

### Reject: `03-non-pow2-period`

Input:
```text
AUDIO_PERIOD="96"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 15: AUDIO_PERIOD must be a power of two in 16..1024
monarchy-audiocheck: 1 error
```

### Reject: `04-bad-nperiods`

Input:
```text
AUDIO_NPERIODS="4"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 17: AUDIO_NPERIODS must be 2 or 3
monarchy-audiocheck: 1 error
```

### Reject: `05-prio-too-high`

Input:
```text
AUDIO_JACK_PRIO="80"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 18: AUDIO_JACK_PRIO must be <= 79 (strictly below demod-rt prio 80)
monarchy-audiocheck: 1 error
```

### Reject: `06-cpu-isolated`

Input:
```text
AUDIO_JACK_CPUS="2-3"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 18: AUDIO_JACK_CPUS must be disjoint from isolated DSP cores 2-3
monarchy-audiocheck: 1 error
```

### Reject: `07-cpu-out-of-range`

Input:
```text
AUDIO_JACK_CPUS="0-4"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 18: AUDIO_JACK_CPUS must be a valid CPU list within 0..3
monarchy-audiocheck: 1 error
```

### Reject: `08-root-user`

Input:
```text
AUDIO_USER="root"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 13: AUDIO_USER must be empty or a valid non-root username
monarchy-audiocheck: 1 error
```

### Reject: `09-bad-usbid`

Input:
```text
AUDIO_DEVICE_MATCH="usbid 123:zzzz"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 21: AUDIO_DEVICE_MATCH must be empty, an ALSA card id, or \"usbid VID:PID\"
monarchy-audiocheck: 1 error
```

### Reject: `10-shell-injection`

Input:
```text
AUDIO_DEVICE_MATCH="Scarlett$(id)"
```

Judge output (exit 1):
```text
monarchy-audiocheck: line 1, column 29: shell metacharacter not allowed
monarchy-audiocheck: 1 error
```

