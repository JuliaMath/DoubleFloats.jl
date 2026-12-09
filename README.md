# DoubleFloats.jl

[![Stable documentation](https://img.shields.io/badge/docs-stable-blue.svg)](https://juliamath.github.io/DoubleFloats.jl/stable/)
[![Development documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://juliamath.github.io/DoubleFloats.jl/dev/)
[![Coverage](https://codecov.io/gh/JuliaMath/DoubleFloats.jl/branch/main/graph/badge.svg)](https://codecov.io/gh/JuliaMath/DoubleFloats.jl)

DoubleFloats provides extended-precision real and complex types for Julia.
`Double64` uses two `Float64` components to provide about 32 decimal digits
of working precision in ordinary ranges, on the exponent scale of
`Float64`. The package also provides `Double32`, `Double16`, their
complex counterparts, and the Float32-only device type `GPUDouble32`.

## Installation

DoubleFloats 2.0 requires Julia 1.10 or later. Julia 1.12 or later is
recommended. Install DoubleFloats 2.0 from `main`.

```julia
using Pkg
Pkg.add(url = "https://github.com/JuliaMath/DoubleFloats.jl.git", rev = "main")
```

Use `Pkg.add("DoubleFloats")` for the latest compatible registered version.

## First calculation

```julia
using DoubleFloats

rate = df64"0.2"            # read decimal text directly as Double64
growth = exp(rate)
println(string(growth))
```

Use `Double64(x)` to widen an existing `Float64` input. Writing
`Double64(0.2)` widens the binary approximation Julia already made from the
literal `0.2`. Use the string literal above when you intend the decimal value.

## Documentation

- [User Guide](https://juliamath.github.io/DoubleFloats.jl/dev/userguide/) for
  scalar calculations, vector batches, and matrix functions.
- [Choosing and checking precision](https://juliamath.github.io/DoubleFloats.jl/dev/appropriate/)
  for a worked accuracy check with a higher-precision reference.
- [Computing on devices](https://juliamath.github.io/DoubleFloats.jl/dev/device/) for supported CUDA calls
  and two-word GPU arithmetic.
- [What's new in DoubleFloats 2.0](WhatIsNew.md) for a short overview
  of improvements since 1.12.
- [Upgrading from DoubleFloats 1.12 to 2.0](https://juliamath.github.io/DoubleFloats.jl/dev/upgrade/) for changes to
  the package API and optional dependencies.
- [Accuracy measurements](https://juliamath.github.io/DoubleFloats.jl/dev/accuracy_report/)
  and [benchmark results](https://juliamath.github.io/DoubleFloats.jl/dev/benchmark_report/)
  for the tested functions and input ranges.

- [Release benchmark tables](docs/benchtable.md) comparing DoubleFloats 2.0.0
  with 1.12 by workload for `Double64` and `Double32` on the CPU, with
  `GPUDouble32` throughput on a CUDA device.

## Questions and contributions

Ask usage questions on [Julia Discourse](https://discourse.julialang.org/tags/doublefloats).
Feature requests, suggestions, and bug reports are welcome in the
[issue tracker](https://github.com/JuliaMath/DoubleFloats.jl/issues).

## Agentic AI used in development

The top models from Anthropic and OpenAI were used to keep each other honest.
I used them; they did not use me.
