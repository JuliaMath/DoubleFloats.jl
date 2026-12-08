# DoubleFloats release notes

## 2.0.0

Requires Julia 1.10 or later. Julia 1.12 or later is recommended.

See [Upgrading from DoubleFloats 1.12.0 to 2.0](docs/src/upgrade.md) for tested migration examples
and the [device manual](docs/src/device.md) for `GPUDouble32` usage and
recorded backend support.

### Changed behaviour

- Real pair parsers accept `base = 0` for prefix detection and reject
  unsupported bases with `ArgumentError`.
- `randn(Double16)` evaluates the polar transform in `Double32` to
  keep intermediate values in range. Seeded Double16 normal streams
  can change.
- Exact `BigFloat` conversion retains stored subnormal words in flush
  mode. Widening to a machine float preserves signed zero.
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
- CUDA kernels can call `acosh(::Double32)`, `asech(::Double32)`, and
  `atan(::Complex{Double32})` using the Float32-word device methods.
  These calls preserve their result types. See the
  [device manual](docs/src/device.md#existing-double32-calls-on-cuda)
  for the domain behavior.
- Load `GenericLinearAlgebra` and `GenericSchur` for Schur-based matrix
  operations. Load `SpecialFunctions` for the Bessel, elliptic, gamma,
  and error functions.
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
- `string(x)` and `print(x)` emit round-trip decimal text. The formatter
  uses more digits for a remote low word and fewer for typical Double32
  values. Decimal exchange preserves signed zero and canonicalizes an
  explicitly stored negative-zero low word and NaN payloads.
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
- `div`, `fld`, `cld`, `rem`, and `mod` derive their results from the
  exact operands. A remainder keeps the prescribed sign and stays
  strictly below the divisor in magnitude. `divrem` and `fldmod`
  return two results for special values as Base does.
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
- `parse(Double16, s)` returns a normalized pair. A few values had a low
  word larger than half a unit of the high word; their sum is unchanged.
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
- `Double32` and `Double16` results that are computed in a wider type are
  normalized pairs. Some had a low word of exactly half a unit of the
  high word, or (for `Double16`) larger; their value is unchanged.
- A value converted from another type has a low word of `+0.0` when its
  low word is zero. It could be `-0.0`.
- Constructing from an integer costs about one nanosecond where it cost a
  third of one, and constructing a `Double32` from a `Float64` likewise:
  the price of the exact low word.
- A value that is not finite has a zero low word however it was made:
  `Double64(Inf)` stores `(Inf, 0.0)`, where it stored `(Inf, Inf)`.
  Nothing that reads only the value can tell.
- The two words of a pair are passed as two arguments. `Double64((hi, lo))`,
  `DoubleFloat((hi, lo))`, and `convert(Double64, (hi, lo))` are removed;
  write `Double64(hi, lo)`, which normalizes.
- `DoubleFloat(m, n)` with two integers is removed: it returned a
  `Double64` whatever the integers were. Write `Double64(m) + n`.
- Converting a `Double64` to `Double32` or `Double16`, or a `Double32` to
  `Double16`, gives the nearest pair of the narrower type. Before, only
  the high word of the argument was used and its low word ignored, so
  the result was the nearest pair to a 53-bit value and not to the
  argument. Results of `Double32` functions that are computed in
  `Double64` change in the last bit on many inputs; measured error falls
  from 0.131 to 0.125 units of `2^-46`.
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
- Finite `Double64` multiplication orders operands by magnitude.
  Swapping operands preserves the result words. This can change the low
  word from earlier development builds.
- A pair hashes like any equal number. `Dict` and `Set` find a `Double64`
  under an equal `Float64` key, and `unique` merges equal values of
  different types. A pair that no machine float equals costs about 120 ns
  to hash.
- `floor`, `ceil`, `trunc`, and `round` are exact for every pair. Before:
  `ceil(Double64(0.0))` and `trunc(Double64(-0.0))` were `1.0`; a value of
  `2^53` or more with a fractional low word was not rounded at all
  (`2^24` for `Double32`); a zero result could lose its sign.
- `round(x)` rounds a tie to the even integer, as `Base` does:
  `round(Double64(2.5))` is `2` and `round(Double64(0.5))` is `0`.
  `RoundNearestTiesAway` and `RoundNearestTiesUp` are exact too.
- A positive divisor gives a `mod` result in `[0, y)`, including when a
  quotient rounded to the nearest machine float would land on an integer.
  `mod(Double64(0.0), y)` returns zero for finite nonzero `y`.
- `+`, `-`, `*`, and `/` of two pairs are defined on the whole range.
  A product or sum that overflows is a signed infinity, and a finite one
  near `floatmax` is finite; before, `*` returned NaN for most overflowing
  products and `+` could return NaN for a finite sum. `floatmax(Double64) / 3`
  was `-Inf` and is `5.99e307`.
- A zero result has the sign `Float64` arithmetic gives it: `-0.0 + -0.0`,
  `0.0 * -1.0`, and `-0.0 / 1.0` are `-0.0`. They were `+0.0`.
- The same holds for a pair with a machine float: `x + 1.5`, `2.0 * x`,
  `1.5 / x`. A machine float over a pair returned a pair that was not
  normalized on some inputs and lost its low word near `floatmax`; it is
  now the division of two pairs, with error 0.29 units where it had 0.50,
  and takes 2.7 ns where it took 10.
- An infinite or NaN result of these operations has a zero low word.
- Division of a numerator within about `2^55` of `floatmin` (`2^26` for
  `Double32`; below `0.5` for `Double16`) keeps full precision. It lost
  half: the last bits of such quotients change.
- Chains of `Double64` additions and multiplications run about 40% faster
  than in 1.13; single operations cost the same, division about a third
  more.
- `Int64(x)`, `convert(Int, x)`, and conversion to any integer type throw
  `InexactError` unless `x` is an integer in the type's range, as for
  `Float64`. They rounded, and `convert` returned an `Int64` whatever
  type was asked for. Use `round(Int, x)`, `trunc(Int, x)`, `floor(Int, x)`,
  or `ceil(Int, x)`, which accept any integer type and a rounding mode.
- `tryparse(Double64, s)` returns `nothing` when `s` is not a number, and
  `parse` and `Double64(::String)` throw `ArgumentError`; they threw
  other errors. Every digit of the text is used. Parsing no longer sets
  the global `BigFloat` precision, even for a moment, so it is safe in
  several tasks at once. `parse(Complex{Double64}, s)` is `Base`'s method.
- `csc` and `sec` of a pair are methods of `Base.csc` and `Base.sec`. The
  package had functions of its own with those names; the values are the
  same.
- A `DomainError` thrown by the package carries the offending value in
  `val` and a message in `msg`. Before, the message was put where the
  value belongs.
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
  explicit `atol`; note that giving `atol` sets the default `rtol` to zero.
- No promotion narrows. A `Double32` with a `Float64` gives a `Double64`,
  a `Double16` with a `Float32` a `Double32`, and any pair with a
  `Float128` a `Float128`; each gave the pair's own type, rounding the
  other operand to it. The visible effect is on literals: `0.5 * x` and
  `2.0 .* v` for `Double32` data are now `Double64`. Write `x / 2`,
  `0.5f0 * x`, or `2 .* v` to stay in `Double32`. Integers, rationals,
  and irrationals leave the pair's type as it is.
- `atan(y, n)` with an integer `n` returns the type of `y`.
- `DoubleFloat{T}` requires `T` to be a machine float. A pair of pairs,
  such as `DoubleFloat{Double32}`, was never constructible and can no
  longer be named; naming it throws `TypeError`.

### Added

- `DoubleFloats.isnormalized(x)`.
- `DoubleFloats.devicecheck(backend)` probes Float32 behavior when
  KernelAbstractions is loaded.
- `DoubleFloats.route(f, x)` and `DoubleFloats.guarantee(f, T)` query
  explicitly declared kernel routes and their accuracy metadata.
- `DoubleFloats.floatmin_full(T, mode)` reports the full-precision floor
  for gradual or flushed underflow.
- `GPUDouble32` and `gpu32"…"` provide a device carrier with two Float32
  words and saturating conversion to fixed-width integers.

### Performance

The comparison uses the `release-1.13` development branch (version 1.13.3)
as the performance baseline. The table marks
measurements from hosted CI. The other entries are from local Julia
1.13.3 runs.

| Workload | Time relative to 1.13.3 | Change |
|:--|--:|:--|
| Double32 batch `atanh`, `cosh`, `sinh` | 1.24–1.27× | Wider evaluation preserves both input words and rounds back to a normalized pair |
| Double32 batch `log`, `log2`, `log10`, `log1p` | 1.35–1.42× | Correct rounding when converting the wider result |
| Double32 scalar `atanh`, `log10`, `log1p` | 1.22–1.26× | Correct narrowing after wider evaluation |
| Double32 `<`, `isless`, comparison with Float64 | 1.35–1.54× | Exact ordering and mixed comparison |
| Double64 `<`, `isless`, comparison with Float64 | 1.35–1.55× | Exact ordering and mixed comparison |
| Double32 multiplication by Float64 | 1.76–1.79× in hosted CI | Promotion evaluates and accumulates the result in Double64 |
| Double32 matrix exponential at size 8 | 1.29–1.35× in hosted CI | Scaling and squaring use matrix products with range-safe pair FMA |
| Double32 matrix product at size 16 | about 1.5× | The generic inner loop uses range-safe fused multiply-add and refines deep cancellation |
| Double32 matrix-vector product at size 16 | 1.27× | LinearAlgebra's inner loop uses the range-safe pair addition and multiplication |
| Double64 batch `floor` | 2.29× | Correct rounding of both words takes a guarded path that limits vectorization |
| Double64 `parse` | 3.83× | Input-dependent precision and exact remainder conversion |

For small quotients, exact `mod` took 47–48 ns for Double64, 63–72 ns
for Double32, and 54–56 ns for Double16 on the same CPU. The Double64
fallback for operands with a wide exponent span took 1.45 μs in one
deliberately extreme case.

Round-trip formatting takes more work than the previous text path.
Against `2.0.0-alpha.1`, the local 64-value `string` benchmark rose from
12 to 241 μs for Double32 and from 12 to 284 μs for Double64. Double64
parsing fell from 76 to 26 μs.

The CI comparison against 1.13.3 uses individual limits for the
documented rounding, comparison, parsing, and formatting costs.
Double32 equality also measured 1.38× in CI with the corrected
special-value handling. The default limit is 1.3×.
See [the benchmark limits](benchmark/release-1.13-limits.toml).

The Gate 4 host benchmark measured `Double32` batch square root at
0.60 µs versus 2.17 µs in 1.13.3. On the RTX 5090, chained
`GPUDouble32` add, multiply, and FMA achieved 6.86×, 8.00×, and 5.57×
the throughput of `Double32` in 1.13.3. The same CUDA run passed the
word-kernel and zero-lane throughput floors.
[Gate 4 results](docs/reports/gate4-closure.md#final-gate-4-qualification)
