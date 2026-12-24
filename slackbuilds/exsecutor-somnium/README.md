# slackbuilds/exsecutor-somnium

SlackBuild for the 13 upstream Exsecutor `SOM1` screensaver effects from
[ALH477/exsecutor](https://github.com/ALH477/exsecutor) (`examples/somnium/`),
complementing Monarchy's own `corona` and `imperium` effects in
`screensavers/`.

## Upstream effects (effect IDs 0..12)

`plasma` (0), `ignis` (1), `vita` (2), `pluvia` (3), `stellae` (4),
`cuniculus` (5), `abyssus` (6), `titulus` (7), `signum` (8), `fulmen` (9),
`cruor` (10), `pyramis` (11), `edictum` (12).

## Building on Slackware

```sh
cd slackbuilds/exsecutor-somnium
SRCDIR=/usr/local/src/exsecutor ./exsecutor-somnium.SlackBuild
installpkg /tmp/exsecutor-somnium-*-x86_64-1_monarchy.txz
```
