# DoubleFloats 2.0.0 low-level changes

These notes describe the changes since DoubleFloats 1.12.0. Version 2.0.0
requires Julia 1.10 or later. Julia 1.12 or later is recommended.

See [Upgrading from DoubleFloats 1.12 to 2.0](docs/src/upgrade.md) for tested migration examples
and the [device manual](docs/src/device.md) for `GPUDouble32` usage and
recorded backend support.

## Changed behaviour

- The real pair parsers, including `GPUDouble32`, accept `base = 0` for
  prefix detection and explicit bases from 2 through 62. Unsupported bases
  raise `ArgumentError`, including in `tryparse`.
- `randn(Double16)` evaluates the polar transform in `Double32` to
  keep intermediate values in range. Seeded Double16 normal streams
  can change.
- Exact `BigFloat` conversion retains stored subnormal words of all three
  word widths when flushing is enabled. Widening `Float16` and `Float32` words
  from their stored bits preserves their subnormal contributions. Widening a
  pair to a machine float also preserves the sign of zero.
- `nextfloat` and `prevfloat` accept integer counts and skip entire
  subnormal high-word intervals. `significand` preserves signed zeros,
  infinities, and NaNs.
- Qualify the Unicode arithmetic operators with `DoubleFloats`, or use
  `add2`, `sub2`, `mul2`, and `div2`. For example, write
  `DoubleFloats.:(⊕)(x, y)`. The legacy special-value helpers and
  conversion macros emit deprecation warnings. For the deprecated
  two-argument `normalize(x, y)`, divide each argument by `hypot(x, y)`
  when the hypotenuse is nonzero.
- `GPUDouble32` real powers use a scaled three-word logarithm and
  exponential on Float32 words.
- CUDA.jl 5 and 6 use device-only methods for `acosh(::Double32)`,
  `asech(::Double32)`, `atan(::Complex{Double32})`, `inv(::Double32)`,
  `hypot(::Double32, ::Double32)`, and the exact quotient and remainder
  functions of `Double32` (`div`, `fld`, `cld`, `rem`, `mod`, `divrem`,
  `fldmod`). They run the carrier kernels internally
  and preserve the public result types. Complex `abs` benefits from the
  `hypot` method. Out-of-domain real `acosh` and `asech` return NaN on CUDA
  and raise `DomainError` on the CPU.
- On CUDA, guarded addition and division select their existing fallbacks
  for operands or results sensitive to subnormal flushing. CPU code
  continues to use the host arithmetic mode. Carrier FMA refinement uses
  the device-safe word adder, including on the cancellation path used by
  `muladd` and complex `atan`.
- The CUDA `Double32` quotient and remainder methods use the carrier's
  Float32 and fixed-width integer kernels. The carrier checks the stored
  bits of both words before admitting operands to the floating-point
  remainder kernel. This keeps low-word subnormals from being mistaken
  for zero under flushing. See [the device manual](docs/src/device.md)
  and [the CUDA extension](ext/DoubleFloatsCUDAExt.jl).
- `GenericLinearAlgebra`, `GenericSchur`, and `SpecialFunctions` are optional
  dependencies. Load both linear-algebra packages for Schur-based matrix
  operations. Load `SpecialFunctions` 2 for its methods on the pair types,
  including Bessel, elliptic, gamma, and error functions.
- The legacy surface no longer exports `fmod`, `sld`, `tld`, `signs`,
  `spread`, `isnonzero`, `isnonpositive`, `isnonnegative`,
  `isfractional`, `isnormal`, `issquare`, or `matrixfunction`.
  Use `sum(modf(x))` to recombine the parts, `trunc(x / y)` for
  division rounded toward zero, and `round(x, RoundFromZero)`
  for rounding away from zero.
- `sinpi` and `cospi` use both words during reduction. The inverse
  circular functions retain small offsets from ±1. Complex inverse
  functions use wider kernels in cancellation-prone regions, and
  `acosh` follows the sign of the input's imaginary part.
- Near ±1, Double64 `acoth` returns a finite value for a stored nonzero
  subnormal offset on the real domain. Exact poles still return signed
  infinity.
- `DoubleFloats.simdmap` allocates a destination for the same batch
  kernels used by `DoubleFloats.simdmap!`. Inspect unary admission
  with `DoubleFloats.route(f, inputs)`.
- `string(x)` and `print(x)` emit decimal text that round-trips to the
  normalized value. A Ryu-style fixed-width interval calculation speeds up
  cases whose two words fit the integer representation. A digit search
  and an exact decimal fallback handle other cases, including widely
  separated words. Decimal exchange preserves the sign of zero and
  canonicalizes a negative-zero low word and NaN payloads.
  See [the decimal formatter](src/io/ryu.jl).
- `repr(x)` uses the pair's string macro, such as `df64"…"`, and compact
  display shows up to six significant digits of the value.
- `Printf` formats both words of the pair at the requested precision.
- Arithmetic now returns a zero low word for non-finite results from
  `square`, `cube`, `inv`, `hypot`, `fma`, `ldexp`, and integer powers.
  `fma` handles cancellation across an overflowing intermediate product,
  `frexp` accounts for an opposing low word at a binade boundary, and
  `cbrt` works at the pair's own word width.
- The unused exports `loggamma` and `lgamma` were removed. Neither had a
  binding in DoubleFloats.
- Use the three-argument `fma(x, y, z)` with pair operands. The four-,
  five-, and six-argument word kernels are now internal.
- Pair rounding handles ties such as a negative high word with a low
  word of `1.5` and returns a zero low word when rounding overflows.
- `div`, `fld`, `cld`, `rem`, `mod`, `divrem`, and `fldmod` derive
  their results from the exact operands. Quotient-only calls can return
  as soon as the integer quotient is certified. Remainder calls use a
  checked floating-point residual where possible, with an exact-integer
  fallback. The finite remainder keeps the prescribed sign and stays
  strictly below the divisor in magnitude. Paired calls return two results
  for special values. `rem(x, y, RoundNearest)` uses the nearest integer
  quotient, breaking ties toward the even quotient.
  See [the quotient and remainder kernels](src/contract/divrem.jl).
- `ulp(Double64)`, `ulp(Double32)`, and `ulp(Double16)` return the
  same spacing as `ulp` of the corresponding value one.
- `Double64(hi, lo)`, `Double32(hi, lo)`, and `Double16(hi, lo)` return a
  normalized pair: the high word is `hi + lo` rounded to nearest. Before,
  the two words were stored as given, and a pair that was not normalized
  compared and printed wrongly. A pair that is already normalized is
  returned unchanged, signed zeros included, so code that passes the words
  of an existing value sees no difference.
- A pair constructor given a high word that is not finite returns that
  value with a zero low word: `Double64(Inf, NaN)` is `Inf`.
- `parse(Double16, s)` returns a normalized pair, like the other word
  widths.
- `modf(x)` follows `Base.modf`: both parts carry the sign of `x`, and the
  fraction is always less than one in magnitude. Before, a value just below
  an integer, such as `Double64(1.0, -1.0e-17)`, gave the integer `1` and a
  negative fraction, and the integer part of a negative fraction was `0.0`
  where `Base` gives `-0.0`.
- `NaN == NaN` is `false` for the pair types, as for `Float64`. `isless`
  orders `-0.0` before `0.0` and NaN last, and `isequal` distinguishes the
  two zeros, so `sort`, `unique`, and `Dict` treat these values as they
  treat machine floats. Comparison of infinities and of NaN no longer
  depends on what the low word holds.
- Base's sorting order for `Double32` and `Double64` compares the high
  words first and consults the low words only for ties. Standalone
  `isless` selects the words to compare, so vectorized loops can load
  both words together while retaining signed-zero and NaN ordering.
  See [the comparison methods](src/contract/compare.jl).
- A pair is no longer comparable with a tuple of words: `x == HILO(x)` is
  `false` and `x < (hi, lo)` is a `MethodError`. Compare with
  `Double64(hi, lo)`.
- Integers, rationals, `BigFloat` values, irrationals, and machine floats
  of another width convert to the nearest pair. `Double64(2^62 + 1)` and
  `Double64(typemax(Int64))` are exact; before, an integer was rounded to
  one `Float64` first.
- Converting a `Double32` or `Double16` to a wider pair keeps the sign of
  zero. Functions of those types that compute in `Double64` now return
  `-0.0` where `Base` does (`sin(Double32(-0.0))`), and `cot(Double32(-0.0))`
  is `-Inf`; it was `Inf`.
- `Double32` and `Double16` results computed in a wider type are narrowed
  using both words and returned as normalized pairs.
- Conversion from a scalar produces a positive zero low word when there
  is no residual. Two-word construction and widening an existing pair
  can preserve a stored negative-zero low word.
- Public constructors and arithmetic canonicalize a nonfinite result
  with a zero low word. For example, `Double64(Inf)` stores `(Inf, 0.0)`.
- The two words of a pair are passed as two arguments. `Double64((hi, lo))`,
  `DoubleFloat((hi, lo))`, and `convert(Double64, (hi, lo))` are removed;
  write `Double64(hi, lo)`, which normalizes.
- `DoubleFloat(m, n)` with two integers is removed: it returned a
  `Double64` whatever the integers were. Write `Double64(m) + n`.
- Converting a `Double64` to `Double32` or `Double16`, or a `Double32` to
  `Double16`, gives the nearest pair of the narrower type. Before, only
  the high word of the argument was used and its low word ignored, so
  narrowing used only the precision of the high word. The corrected
  result can change the final bits of functions evaluated in a wider type.
- `Float32(x)` and `Float16(x)` of a wider pair are correctly rounded.
  They rounded twice: `Float32(Double64(1 + 2^-24, 2^-80))` was `1.0` and
  is `1.0000001`.
- `Rational(x)` is the exact value of the pair, as a `Rational{BigInt}`;
  `Rational{T}(x)` is exact or throws. `Base.decompose(x)` is exact; it
  threw.
- Comparison with a number of another type compares the exact values.
  `Double64(1) / 3 == 1 // 3` is `false`, as `1 / 3 == 1 // 3` is;
  `Double32(1) == Double64(1)` is `true` where it was an ambiguity error;
  a `Double32` is compared with a `Float64` without rounding either.
- `BigFloat(x)` is the exact value of a normalized pair, at a higher precision than
  the current one where the pair needs it. `BigFloat(x; precision = p)`
  rounds once. `BigFloat(Double64(-0.0))` is `-0.0`; the sign was lost.
  `nextfloat` and `prevfloat` return normalized pairs, including steps
  through zero and across the subnormal boundary.
- `Integer(x)` and `convert(Integer, x)` convert exact integers to
  `Int` or `BigInt`. Floating-point colon ranges over the pair types
  use this conversion to compute their length.
- Multiplication is symmetric in its operands for every word type. The
  kernel forms the cross term in both operand orders and takes the mean,
  with no ordering step, so swapping or negating operands preserves the
  result words. This can change the low word from earlier development
  builds.
- A pair hashes like any number that is `isequal` to it. `Dict` and `Set`
  can find a `Double64` using an equivalent `Float64` key, and `unique`
  can merge equivalent values of different types.
- `floor`, `ceil`, `trunc`, and `round` account for both words. Before:
  `ceil(Double64(0.0))` and `trunc(Double64(-0.0))` were `1.0`; a value of
  `2^53` or more with a fractional low word was not rounded at all
  (`2^24` for `Double32`); a zero result could lose its sign.
- `round(x)` rounds a tie to the even integer, as `Base` does:
  `round(Double64(2.5))` is `2` and `round(Double64(0.5))` is `0`.
  `RoundNearestTiesAway` and `RoundNearestTiesUp` are exact too.
- For finite `x` and a finite positive divisor `y`, `mod(x, y)` lies in
  `[0, y)`, including when a quotient rounded to the nearest machine
  float would land on an integer.
  `mod(Double64(0.0), y)` returns zero for finite nonzero `y`.
- `+`, `-`, `*`, and `/` of two pairs are defined on the whole range.
  A product or sum that overflows is a signed infinity, and a finite one
  near `floatmax` is finite; before, `*` returned NaN for most overflowing
  products and `+` could return NaN for a finite sum. `floatmax(Double64) / 3`
  was `-Inf` and is `5.99e307`.
- A zero result has the sign `Float64` arithmetic gives it: `-0.0 + -0.0`,
  `0.0 * -1.0`, and `-0.0 / 1.0` are `-0.0`. They were `+0.0`.
- Mixed pair and machine-word arithmetic uses the appropriate word
  kernels or promotes the operands to a common type. Near the range limits,
  division scales both operands together where possible to keep the
  intermediate product and its correction representable. The result
  can still lose low-word bits near underflow.
- Conversion to a concrete integer type raises `InexactError` unless
  the value is an exact integer in that type's range. Use `round(Int, x)`,
  `trunc(Int, x)`, `floor(Int, x)`, or `ceil(Int, x)` to choose how to
  handle a fractional value. `round(Int, x, mode)` accepts an explicit
  rounding mode.
- `tryparse(Double64, s)` returns `nothing` when `s` is not a number, and
  `parse` and `Double64(::String)` throw `ArgumentError`; they threw
  other errors. Every digit of the text is used. Parsing no longer sets
  the global `BigFloat` precision, even for a moment, so it is safe in
  several tasks at once. `parse(Complex{Double64}, s)` is `Base`'s method.
- `csc` and `sec` of a pair are methods of `Base.csc` and `Base.sec`. The
  package had functions of its own with those names; the values are the
  same.
- Domain checks pass the offending operand or word as `DomainError.val`
  and a description as `DomainError.msg`.
- `@via_df32` with three arrays returns `Float32`; it returned `Float64`.
- `rand(Double64)` is uniform on the multiples of `2^-106` in `[0, 1)`
  (`2^-48` for `Double32`, `2^-22` for `Double16`), drawn from the
  generator's integer bits. The stream of values for a given seed differs
  from 1.x, where the low word was scaled from a second float and given a
  random sign.
- `randpm` accepts any generator, and its vector form any integer length.
  It accepted only `MersenneTwister`.
- `isapprox` is `Base`'s: the default relative tolerance is `sqrt(eps)`
  of the looser operand, and there is no absolute tolerance unless one is
  given. The package's own method used the tolerance of the high word's
  type and allowed an absolute error of `1e-32` silently, so `x ≈ 0`
  held for a tiny `x`. `isapprox(NaN, NaN)` is `false`, and mixed types
  with keywords no longer throw. A test that compares with zero needs an
  positive `atol`. A positive `atol` sets the default `rtol` to zero.
- Mixed floating-point promotion keeps the wider word width for
  `DoubleFloat` and machine-float operands. A `Double32` with a `Float64`
  gives a `Double64`, and a `Double16` with a `Float32` gives a
  `Double32`. Mixing a pair with `Float128` or `BigFloat` promotes to
  that type. For example, `0.5 * x` and
  `2.0 .* v` for `Double32` data are now `Double64`. Write `x / 2`,
  `0.5f0 * x`, or `2 .* v` to stay in `Double32`. Integers, rationals,
  and irrationals leave the pair's type as it is.
- `atan(y, n)` with an integer `n` returns the type of `y`.
- `DoubleFloat{T}` requires `T` to be a machine float. A pair of pairs,
  such as `DoubleFloat{Double32}`, was never constructible and can no
  longer be named; naming it throws `TypeError`.
- Dense matrix multiplication and matrix-vector multiplication select
  specialized kernels for qualifying sizes and operands. Other inputs
  use the generic paths. Matrix exponential and the paired trigonometric
  and hyperbolic matrix functions use dedicated scaling and polynomial
  routines where applicable. See [matrix multiplication](src/linalg/matmul.jl)
  and [matrix functions](src/linalg/matfun.jl).

## Added

- `DoubleFloats.isnormalized(x)`.
- `DoubleFloats.devicecheck(backend)` probes Float32 behavior when
  KernelAbstractions is loaded.
- `DoubleFloats.route(f, x)` and `DoubleFloats.guarantee(f, T)` query
  explicitly declared kernel routes and their accuracy metadata.
- `DoubleFloats.floatmin_full(T, mode)` reports the full-precision floor
  for gradual or flushed underflow.
- `GPUDouble32` and `gpu32"…"` provide a device carrier with two Float32
  words and saturating conversion to fixed-width integers.

## Performance and verification

- The [benchmark tables](docs/benchtable.md) compare the registered
  DoubleFloats 1.12.0 with the 2.0.0 release source on Julia 1.12.7.
  The tables identify the measured commits, hardware, and input ranges. They
  also report device throughput separately from CPU timings.
- The [quotient, remainder, and scalar arithmetic report](docs/reports/relspeedup.md)
  records the earlier baseline and the measured follow-up rewrites.
  Some large exact remainders need multiple passes, so timings depend
  on the input range as well as the function.
- The [benchmark workflow](.github/workflows/benchmark.yml) compares
  pull requests with `release-1.13`. Its default limit is **1.80×**
  the baseline time. The [per-workload limits](benchmark/release-1.13-limits.toml)
  override that default for selected workloads. The CPU benchmark
  tables use the separate 1.12.0 baseline.
- The [Gate 4 results](docs/reports/gate4-closure.md#final-gate-4-qualification)
  record the hardware measurements and throughput criteria for that
  qualification run. The [CUDA survey](test/gpu32/survey.jl) separately
  checks kernel compilation and records whether the generated LLVM IR
  uses Float64.
