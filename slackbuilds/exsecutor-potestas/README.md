# exsecutor-potestas SlackBuild

Builds and packages `examples/potestas` from [ALH477/exsecutor](https://github.com/ALH477/exsecutor): a pure Exsecutor policy judge (zero `poscit`, zero capabilities, zero I/O, zero allocation) that validates:

- **Identifier syntax** (`titulus_iudica`): non-empty, `<= 64` bytes, `[A-Za-z0-9_-]` only.
- **Bidirectional path overlap** (`subest` / `tangit` / `habet_regressum`): catches both paths under a forbidden prefix and ancestor paths (such as `/`) that would transitively grant `/proc` or other forbidden subtrees.
- **Path anchoring** (`ancora`): requires absolute paths or explicit `$STATE`/`$CONFIG`/`$STORE` anchors.
- **W^X and sandbox policy** (`involucrum` / `wx_cogitur` / `wx_conceditur`): pure tier/JIT policy table.

## Building

Requires `exsecutor` (`exsc`) and a local checkout of `ALH477/exsecutor`:

```sh
SRCDIR=/usr/local/src/exsecutor ./exsecutor-potestas.SlackBuild
```

## Installed Files

- `/usr/lib64/libexsecutor_potestas.a` — C11 static library compiled from `potestas.exsc`
- `/usr/include/exsecutor/potestas.h` — hand-written C ABI header
- `/usr/include/exsecutor/potestas.gen.h` — compiler-emitted C header (checked at build time)
- `/usr/bin/exsecutor-potestas-check` — anchor self-test runner (`proba.c`)
