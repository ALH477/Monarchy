# Monarchy SlackBuilds

Hand-vetted, self-contained SlackBuilds for the Exsecutor ecosystem on
Monarchy Linux. There is no dependency resolver and no hidden network fetch:
clone or verify each upstream source yourself, audit the SlackBuild with
`scripts/monarchy-sb-verify.sh`, then build and install with `installpkg`.

| Directory | Upstream | What it installs |
|---|---|---|
| `monarchy-dwm/` | [suckless dwm](https://dwm.suckless.org/) | `/usr/bin/dwm` (Monarchy heraldic theme, `Mod4`), `/etc/X11/xinit/xinitrc.monarchy-dwm` |
| `monarchy-desktop/` | this repository | `/usr/bin/monarchy`, `/usr/sbin/monarchy-setup`, `/usr/bin/monarchy-launcher`, desktop system files, `/etc/skel` defaults, `/usr/share/monarchy/` |
| `exsecutor/` | [ALH477/exsecutor](https://github.com/ALH477/exsecutor) | `/usr/bin/exsc`, `/usr/share/exsecutor/{fasmg-x86,somnium,tools}` |
| `exsecutor-arca/` | [ALH477/exsecutor](https://github.com/ALH477/exsecutor) (`examples/arca`) | `/usr/bin/exsecutor-arca`, `/usr/include/exsecutor/arca.h` (pure tar-header judge) |
| `exsecutor-potestas/` | [ALH477/exsecutor](https://github.com/ALH477/exsecutor) (`examples/potestas`) | `/usr/lib64/libexsecutor_potestas.a`, `/usr/include/exsecutor/potestas.h`, `/usr/bin/exsecutor-potestas-check` (capability/path/W^X policy judge) |
| `exsecutor-somnium/` | [ALH477/exsecutor](https://github.com/ALH477/exsecutor) (`examples/somnium`) | `/usr/libexec/exsecutor-somnium/somnium` (13 upstream SOM1 effects) |
| `exsecutor-for-linux/` | [ALH477/exsecutor-for-linux](https://github.com/ALH477/exsecutor-for-linux) | `/lib/modules/<kver>/extra/exsecutor_enforce.ko` (Phase K2/K3 kernel prep) |

Monarchy's own Exsecutor packages also ship SlackBuilds next to their sources:
- `screensavers/slackbuild/` — `monarchy-screensavers` (`corona`, `imperium`, and `monarchy-screensaver`)
- `tools/monarchy-confcheck/slackbuild/` — `monarchy-confcheck` (strict `/etc/monarchy/*.conf` validator)
- `tools/monarchy-fwcheck/slackbuild/` — `monarchy-fwcheck` (pure-Exsecutor semantic judge for `/etc/monarchy/firewall.conf`)
- `tools/monarchy-handbook/slackbuild/` — `monarchy-handbook` (Exsecutor-based terminal handbook reader with 24-bit heraldic UI)

## Build order

```sh
# 1. Build and install the Exsecutor compiler first (requires fasmg)
cd slackbuilds/exsecutor
SRCDIR=/usr/local/src/exsecutor ./exsecutor.SlackBuild
installpkg /tmp/exsecutor-*-x86_64-1_monarchy.txz

# 2. Build any Exsecutor tools/systems you want
cd ../exsecutor-arca
SRCDIR=/usr/local/src/exsecutor ./exsecutor-arca.SlackBuild
installpkg /tmp/exsecutor-arca-*-x86_64-1_monarchy.txz
```
