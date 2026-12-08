# DoubleFloats.jl

DoubleFloats provides extended-precision real and complex numbers for
Julia. `Double64` stores two `Float64` words and provides about 32 decimal
digits of working precision in ordinary ranges. Use it when `Float64`
arithmetic loses too many digits and the values fit within its exponent
range. [Representation and precision](characteristics.md)

## Install and try it

DoubleFloats 2.0 requires Julia 1.10 or later. To install the registered
release, run this in your Julia project.

```julia
using Pkg
Pkg.add("DoubleFloats")
```

The string literal creates the input at `Double64` precision.
`string` returns the full round-trip decimal.

```@example first_value
using DoubleFloats

x = df64"2"
string(sqrt(x))
```

## Compatibility with Julia 1.10 and 1.11

While the current implementation was designed for Julia 1.12, it also
supports Julia 1.10 and 1.11.

On all supported versions, use qualified names such as
`DoubleFloats.simdmap` for public functions that the package does not
export.

- On Julia 1.10, batch calls for `Double64` bases and `Double64`
  exponents use the scalar power implementation. Julia 1.11 and later
  can use the optimized batch kernel for eligible inputs.
- On Julia 1.10 and 1.11, Base's default `BigFloat` precision is
  process-wide. Some host complex functions temporarily set it for
  inputs with widely separated words. Avoid running those fallbacks
  concurrently with unrelated `BigFloat` calculations on these versions.

## Find the right guide

- Create values from text, integers, fractions, or existing floats.
  [Construct values](construction.md)
- Apply scalar functions, reuse vector outputs, and work with matrices.
  [User Guide](userguide.md)
- Convert `Float32` inputs on the GPU or run supported `Double32` calls
  on CUDA. [Computing on devices](device.md)
- Check errors against a higher-precision reference.
  [Choosing and checking precision](appropriate.md)
- Read how the package chooses scalar, SIMD, and matrix kernels.
  [Technical Guide](technicalguide.md)
- Find replacements for changed interfaces.
  [Upgrading from DoubleFloats 1.13](upgrade.md)

## Questions and contributions

Ask usage questions on [Julia Discourse](https://discourse.julialang.org/tags/doublefloats).
Report defects or propose features in the [issue tracker](https://github.com/JuliaMath/DoubleFloats.jl/issues).
See [Adding New Functions](addingfunctions.md) for contributor guidance.

## Acknowledgements

Some exponential and logarithmic kernels are adapted from MultiFloats.jl.
