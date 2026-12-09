# Upgrading to DoubleFloats 2.0.0

DoubleFloats 2.0.0 improves accuracy, speeds up many common calculations,
and brings two-word arithmetic to CUDA. When upgrading from DoubleFloats 1.12,
you can use Julia 1.10 or later. **Julia 1.12 or later is recommended.**

## What improves

**More reliable results.** Constructors normalize the two words of each value.
Conversions account for both words, and `BigFloat(x)` preserves their exact
sum. For example, `Double64(2^62 + 1)` now keeps the integer exactly.
Quotient and remainder functions use the full inputs near integer boundaries.

**Faster CPU calculations.** In benchmarks on Julia 1.12.7, a 2.0 development
build ran `Double64` multiplication about 1.5× as fast as 1.12 for inputs
between 0.5 and 2. Cube root was about 7× as fast for inputs between 0.1 and 20.
For supported array operations, `DoubleFloats.simdmap` and `simdmap!` use
specialized batch kernels. [Benchmark tables][benchmarks]

**Two-word CUDA arithmetic.** `GPUDouble32` stores two `Float32` words in eight
bytes. Given a `CuArray{Float32}` called `x`, `sin.(GPUDouble32.(x))` converts
each value and computes its sine in one fused broadcast. Selected existing
`Double32` calls, including `inv`, `hypot`, and complex `atan`, keep their
result types on CUDA. [Device guide][devices]

**Decimal text that round-trips.** For finite values, `string(x)` keeps enough
digits for parsing to recover the value. Use `repr(x)` for a Julia expression
or `Printf` to choose the display precision. [Display and parsing guide][display]

## What to check in your code

- **Mixed arithmetic.** Use `0.5f0 * x` to stay in `Double32`. With a `Double32`
  value, `0.5 * x` promotes to `Double64`.
- **Constructors and rounding.** Use `Double64(hi, lo)` for two words. To
  convert a fractional value to an integer, choose `round(Int, x)`,
  `trunc(Int, x)`, `floor(Int, x)`, or `ceil(Int, x)`.
- **Expected results.** Use `isapprox` with an explicit tolerance when checking
  approximate results. Review saved expected values if your tests compare
  exact low words or seeded random samples.
- **Optional integrations.** Load `GenericLinearAlgebra` and `GenericSchur`
  for Schur-based matrix operations. Load `SpecialFunctions` 2 for its methods
  on DoubleFloats types.

The [full migration guide][migration] lists legacy names and their replacements.

[benchmarks]: https://github.com/JuliaMath/DoubleFloats.jl/blob/release-2.0.0/docs/benchtable.md
[devices]: https://github.com/JuliaMath/DoubleFloats.jl/blob/release-2.0.0/docs/src/device.md
[display]: https://github.com/JuliaMath/DoubleFloats.jl/blob/release-2.0.0/docs/src/stringshowparse.md
[migration]: https://github.com/JuliaMath/DoubleFloats.jl/blob/release-2.0.0/docs/src/upgrade.md
