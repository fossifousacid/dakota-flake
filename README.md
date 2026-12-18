# dakota-flake

A Nix flake (using [flake-parts](https://flake.parts)) for
[Sandia Dakota](https://dakota.sandia.gov) 7.0.0, built from the official
source release against `nixos-unstable`, with Dakota's optional features
enabled.

Dakota's own source is not patched; everything is done through its CMake
options and the dependencies Nix provides.

## Usage

```sh
nix run github:fossifousacid/dakota-flake -- -i study.in
nix build github:fossifousacid/dakota-flake      # ./result/bin/dakota
nix develop github:fossifousacid/dakota-flake    # dakota, mpirun, matching Python
```

Outputs: `packages.{dakota,default}`, `apps.default`, `devShells.default`,
`overlays.default` (adds `pkgs.dakota`) and `checks.dakota-version`.
Systems: `x86_64-linux`, `aarch64-linux` (only `x86_64-linux` has been built).

In the dev shell, `import dakota` (including `dakota.environment`,
`dakota.study` and `dakota.surrogates`) works with the bundled Python.

## Enabled

- MPI (Open MPI)
- HDF5 output, GSL
- QUESO and MUQ (Bayesian calibration)
- ROL, NOWPAC and the default optimizers (OPT++, NOMAD, JEGA, HOPSPACK, ACRO, ...)
- Python: direct (linked) interface with NumPy, `dakota.environment`,
  `dakota.study`, Python surrogates, external Python methods
- Java (JNI) surrogates

## Not enabled

| Feature | Reason |
|---|---|
| C3 (function-train surrogates) | The copy in the 7.0.0 release can't be configured or linked without source changes |
| FFTW | Dakota only builds it from an in-tree source copy that isn't shipped; the bundled dfftpack is used instead |
| X graphics | Deprecated Motif plotting; doesn't compile unmodified with GCC ≥ 14 |
| NPSOL, DOT, NLPQL | Commercial; not in the public source |

## Build notes

- Boost is pinned to `boost188`: MUQ doesn't compile against Boost ≥ 1.90.
- NOWPAC is built as a separate derivation (`dakota.passthru.nowpac`) from
  the same tarball, against nixpkgs' NLopt, and passed to Dakota with
  `HAVE_EXTERNAL_NOWPAC`. Built in-tree it downloads NLopt at build time.
- MUQ is pointed at nixpkgs' HDF5 and Boost so it doesn't download its own.
- C code is built with `-std=gnu17`, and `CMAKE_POLICY_VERSION_MINIMUM=3.5`
  is set, for older code in the bundled third-party libraries.
- One generated source file (`method_parser.cpp`) needs about 7 GB of RAM to
  compile. With less than ~16 GB, lower Nix's `cores` setting or add swap.

## License

The Nix expressions in this repository are licensed under the GNU General
Public License v3.0 or later; see [LICENSE](LICENSE).

Dakota itself is distributed under the GNU LGPL 2.1. Because this build
enables GSL (GPL-3.0-or-later, needed for QUESO), the resulting Dakota
binaries are covered by the GPLv3.

## Authorship

Written by Claude (Anthropic) in Claude Code, including the build testing
described above.
