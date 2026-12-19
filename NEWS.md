# DoubleFloats release notes

The changes from 1.12 to 2.0.0 are under [2.0.0](#200).

## 2.1.0

These follow 2.0.1. Each entry under "Results that change" is a call
that returns something different from 2.0.1.

### Results that change

- **A pair with any other real number gives the pair.** The other
  operand is converted to the pair's type, on either side:
  `x + 0.1` is `x + Double32(0.1)` for a `Double32`, and likewise with a
  `Float128` or a `BigFloat`. 2.0 gave `Double64` for a `Double32` with a
  `Float64`, `Float128` for a pair with a `Float128`, and `BigFloat` for
  a pair with a `BigFloat`; `Double16` with a `Float32` or `Float64`
  gave the wider pair. Two pairs of different widths still give the
  wider pair. Convert the pair for the wider result:
  `0.5 * Double64(x)`, `big(x) - reference`. Comparison is unchanged and
  exact: `Double32(0.1) == 0.1` is false.
- **`DoubleFloat{F}(x::Float128)` is the nearest pair**, as from a
  `BigFloat`. Where the remainder rounded up to half a unit of the high
  word the pair was not normalized, and a remainder that underflowed
  left a negative zero low word. `acot`, `acsc`, `atan(y, x)`, and the
  complex `log`, `asin`, `acos`, and `atan`, which convert from
  `Float128`, return a positive zero low word there.
- **`ceil` and `trunc` of a value between -1 and 0 return `-0.0`** when
  the high word is -1, as they do for a high word with a fraction and as
  the word type does. They returned `0.0`. `floor`, `ceil`, and `trunc`
  never return a negative zero low word. The three are one branch-free
  form, which `simdmap!` and broadcasting now use for every pair type:
  `simdmap!(floor, …)` ran the scalar function, and takes 0.5 ns for an
  element against 1.2 for `Double64`, 0.24 against 0.62 for `Double32`;
  `trunc` in a loop takes 1.1 ns against 3.9.
- **Stepping is symmetric in sign.** `nextfloat(-x) === -prevfloat(x)`,
  `eps(-x) === eps(x)`, and `ulp(-x) === ulp(x)` for every finite `x`.
  At a negative power of two the unit was half of the unit at the
  positive one: `eps(Double64(-1.0))` was `eps(Double64(1.0)) / 2`.
  Other arguments are unchanged.
- **`coth(x::Double64)` above one in magnitude** is computed from one
  decaying exponential, `(1 + w) / (1 - w)` with `w = exp(-2|x|)`.
  Maximum error 1.88 to 1.11 units; 73 to 35 ns. `Double32` and
  `Double16` follow through the wider route. `simdmap!(coth, …)` uses the
  same form and still equals the scalar function element by element.
- **`Double32` elementary functions on wider ranges through `Float64`.**
  When the two words of the argument add exactly in a `Float64` and the
  high word is in a qualified range, the `Float64` function is evaluated
  and split into two words. 2.0.1 did this for eleven functions on
  narrow ranges. Now: `asin`, `acos`, `acot`, `acsc`, `atan`; `tan`,
  `cot`, `csc`, `sec`; `sinh`, `cosh`, `tanh`, `coth`, `csch`, `sech`,
  `asinh`, `acosh`, `atanh`; `sinpi`, `cospi`; `expm1`, `log`, `log2`,
  `log10`, `log1p`, `exp10`. The ranges are in the technical guide.
  Results on these ranges differ from 2.0.1 by at most a quarter unit
  (`exp10` by up to one, where its old kernel was that far off). The
  largest error is 0.140 unit against 0.125. Times fall from 17–620 ns
  to 3–9 ns: `asin(Double32(0.4))` from 579 to 5.4 ns.
  `ComplexDF32` functions built on these, and `Double32` powers with a
  `Double32` exponent, change in their last quarter unit with them.
- **`convert(I, x::GPUDouble32)`** for a fixed-width integer type `I`
  throws `InexactError` when `x` is not an integer in the range of `I`,
  as it does for `Double32`. It returned the truncated, saturated value.
  `I(x)`, `trunc(I, x)`, `floor`, `ceil`, and `round` are unchanged and
  are the forms for a device kernel.
- **`simdmap!(f, …; threaded = true)`** throws `ArgumentError` when the
  call can never run in parallel: no threaded kernel for the operation
  and element types, storage other than `Vector`, or an input that
  overlaps the destination. It ran serially without saying so. A short
  vector or a single Julia thread is not an error.
- **`simdmap(f, x, y)`** accepts what `simdmap!` accepts: two vectors, or
  for `^` a vector and a scalar exponent. Other shapes were accepted and
  then failed inside `simdmap!`; they are a `MethodError` at the call.

- **`A' * B` for matrices of `Double32` or `Double16`**, and `A * B'`,
  and the same with `transpose`, take the wider product that `A * B`
  takes, and round as it does. They ran the generic loop, which
  accumulates each entry in the narrow pair: 2.6 ms against 0.15 ms at
  n = 64 for `Double32`.

### Defects fixed

- `DoubleFloat{F}(x)` for an `AbstractIrrational` other than Base's
  `Irrational` threw `MethodError`: it passed a `precision` keyword that
  the interface does not require. Such a value, for example a
  `RationalRoot` from RationalRoots.jl, now converts to the nearest pair.
  Conversion, promotion, and `Complex` construction follow. (#334)

### Deprecated

- `x + (hi, lo)`, `-`, `*`, `/` with the words of one operand as a tuple.
  Construct the pair: `x + DoubleFloat{T}(hi, lo)`.
- `v + s` and `v - s` for a `Vector` or `Matrix` of `DoubleFloat{T}` and
  a scalar `s::T`. Broadcast: `v .+ s`.

### Changed messages

- `sqrt` and `log` of a matrix that is not square throw a
  `DimensionMismatch`, as `exp` and `expm1` do and as `LinearAlgebra`
  does. It was an `ErrorException`, "matrix must be square".

### Added

- **`GPUDouble32` converts from and to every float the package handles.**
  `GPUDouble32(x)` accepts a `Float16`, `Float64`, `Float128`, `BigFloat`,
  `Double16`, or `Double64` and converts as `GPUDouble32(Double32(x))`
  does; each of those types constructs from a `GPUDouble32`. An operand
  of any of those types but `Double64` is converted to `GPUDouble32`, so
  `x + 0.5` and `0.5 * x` work; with `Double64` the result is
  `Double64`. Comparison with a `Float64`, `Float128`, or `BigFloat` is
  exact. These threw `MethodError` or Base's "promotion … failed to
  change any arguments".
- `==`, `<`, and `<=` between a pair and a `Float128` compare the exact
  values. They converted the pair to `Float128`, which rounds a
  `Double64` whose words are far apart.
- `DoubleFloats.Route` and `DoubleFloats.Guarantee` are public and
  documented.
- `DoubleFloats.route(f, x, y)` returns the record for a function that
  declares its two-argument route separately, such as `atan` for
  `GPUDouble32`; `DoubleFloats.guarantee(f, T, T)` returns its guarantee.

## 2.0.1

No exported name is removed. The entries under "Results that change"
are the ones to read before upgrading: each is a call that returns
something different from 2.0.0.

### Results that change

- **Infinities and NaN have one stored form.** The low word of a
  non-finite value is `+0.0`. `HILO(Double64(Inf))` is `(Inf, 0.0)`; it
  could be `(Inf, Inf)` or `(Inf, NaN)` depending on how the value was
  produced. Code that reads the low word of a non-finite value changes;
  `isinf`, `isnan`, `==`, and `isequal` do not.
- **Powers at special arguments follow IEEE 754**, as `Float64` does:
  `x^0` is one for every `x`, NaN included, and so on through the table.
  A negative base with a finite non-integer exponent throws `DomainError`.
- **`mod2pi`, `rem2pi`, and the other reductions by multiples of pi**
  reduce by the true value of pi, as Base does, with an error below one
  unit of the pair's last place at every magnitude.
  `mod2pi(2 * Double64(pi))` is `5.99e-33`, not zero: the pair nearest
  2pi exceeds 2pi by that much.
- **`cot` is `1/tan`** everywhere. The band around multiples of pi that
  returned an infinity is gone. `cot(Double64(pi))` is `3.34e32`, the
  reciprocal of `tan` there, as Base's `cot(Float64(pi))` is finite.
- **`clamp` is Base's.** `clamp(Double64(NaN), lo, hi)` is NaN (it was
  `lo`), and a call that mixes pairs and words returns the promoted
  type.
- **Complex functions at infinities, NaN, and signed zeros** return what
  Base returns for `Complex{Float64}`, with multiples of pi/4 carried to
  the full precision of the pair. 115 of 270 special values differed.
  `tan`, `cot`, `tanh`, and `coth` throw `DomainError` for an infinite
  circular part, as Base does.
- **`cis`, `cispi`, `agm`, `agm1`, `ellipk`** return the type of their
  argument. `cis(Double64(NaN))` is a complex NaN (it was a real one);
  `agm` of `Double32` or `Double16` arguments no longer widens to
  `Double64`. `ellipk` of a `Double32` or `Double16` is evaluated in
  `Double64` and rounded once, within 0.25 unit.
- **`Double16` subtraction** is correctly rounded over the range where
  addition already was.
- **Complex text.** `string(ComplexDF64(1, NaN))` is `"1.0 + NaN*im"`, as
  Base writes it, and `parse` reads that form back.
- **`Double64(ComplexF128(1, 2))`** throws `InexactError`; it returned
  the real part.
- **`A' * B`, `transpose(A) * B`, and products of views** of `Double64`
  and `Complex{Double64}` matrices use the same kernel as `A * B` and
  return the words that `Matrix(A') * B` returns.

### Defects fixed

- `log` of a complex number of very large or very small modulus
  (`log(1e200 * (1 + im))` was infinite).
- Complex `atan` for small arguments (errors of millions of units near
  `1e-6`) and on the unit circle (`atan(1 - 0.0im)` was pi/2); complex
  `acot` and `acoth` likewise.
- A matrix product with an infinite entry returned NaN across a row and
  a column from size 32.
- `A^2.0` for a nilpotent matrix threw `SingularException`; an exponent
  that is an integer now uses repeated squaring. `2.0^A` threw
  `MethodError`.
- `expm1` of a matrix of small norm returned zero.
- `add2` and `sub2` returned NaN for operands next to `floatmax`
  (`Float32` and `Float16` words).

### Faster, with the same results

Measured on Julia 1.12.7; each was checked word for word against 2.0.0.

| Operation | 2.0.0 | Now |
|:--|--:|--:|
| `mod2pi(x)`, `Double64` | 84 ns | 37 ns |
| `cis(x)` | 129 ns | 67 ns |
| complex `sin`, `exp` | 193, 140 ns | 118, 83 ns |
| `sinh`, `cosh`, `tanh` | 49, 45, 48 ns | 32, 29, 31 ns |
| `hash(x)` with a low word | about 300 ns, allocating | 15 ns |
| `rand(Double64)` | 9.6 ns | 2.6 ns |
| `mul2`, `div2`, `add2` in a loop | 4.4, 4.6, 1.7 ns | 0.5, 1.5, 0.7 ns |
| `lu` at n = 512 | 181 ms | 42 ms |
| `Double32 - Float64` | 6.2 ns | 2.3 ns |
| `mod`, `div` of `Double16` | 40 ns | 21, 16 ns |
| first `A \ b`, `inv(A)`, `exp(A)` in a session | 1.35, 0.79, 0.55 s | under 0.01 s |

`mul!(y, A, x)` uses the matrix-vector kernel that `A * x` used.
Precompilation takes about two seconds longer and the cache is 6 MB
larger; that is the price of the last row.

### Removed

Internal names with no caller, among them `DoubleFloats.isainf`,
`two_cbrt`, `negulp`, and the `via_df64` and `dot_df64` functions (the
deprecated macros `@via_df64` and `@via_df32` remain). None was exported
or documented.

## 2.0.0

DoubleFloats 2.0.0 improves accuracy, speeds up many common calculations,
and brings two-word arithmetic to CUDA. When upgrading from DoubleFloats 1.12,
you can use Julia 1.10 or later. **Julia 1.12 or later is recommended.**

### What improves

**More reliable results.** Constructors normalize the two words of each value.
Conversions account for both words, and `BigFloat(x)` preserves their exact
sum. For example, `Double64(2^62 + 1)` now keeps the integer exactly.
Quotient and remainder functions use the full inputs near integer boundaries.

**Faster CPU calculations.** In the release benchmarks on Julia 1.12.7,
2.0.0 ran `Double64` multiplication about 1.5× as fast as 1.12 for inputs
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

### What to check in your code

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

### Changed behaviour

See [Upgrading from DoubleFloats 1.12 to 2.0](docs/src/upgrade.md) for tested migration examples
and the [device manual](docs/src/device.md) for `GPUDouble32` usage and
recorded backend support.

#### Construction and conversion

- `Double64(hi, lo)`, `Double32(hi, lo)`, and `Double16(hi, lo)` return a
  normalized pair: the high word is `hi + lo` rounded to nearest. Before,
  the two words were stored as given, and a pair that was not normalized
  compared and printed wrongly. A pair that is already normalized is
  returned unchanged, signed zeros included, so code that passes the words
  of an existing value sees no difference.
- A pair constructor given a high word that is not finite returns that
  value with a zero low word: `Double64(Inf, NaN)` is `Inf`.
- The two words of a pair are passed as two arguments. `Double64((hi, lo))`,
  `DoubleFloat((hi, lo))`, and `convert(Double64, (hi, lo))` are removed;
  write `Double64(hi, lo)`, which normalizes.
- `DoubleFloat(m, n)` with two integers is removed: it returned a
  `Double64` whatever the integers were. Write `Double64(m) + n`.
- `DoubleFloat{T}` requires `T` to be a machine float. A pair of pairs,
  such as `DoubleFloat{Double32}`, was never constructible and can no
  longer be named; naming it throws `TypeError`.
- Integers, rationals, `BigFloat` values, irrationals, and machine floats
  of another width convert to the nearest pair. `Double64(2^62 + 1)` and
  `Double64(typemax(Int64))` are exact; before, an integer was rounded to
  one `Float64` first.
- Conversion from a scalar produces a positive zero low word when there
  is no residual. Two-word construction and widening an existing pair
  can preserve a stored negative-zero low word.
- Public constructors and arithmetic canonicalize a nonfinite result
  with a zero low word. For example, `Double64(Inf)` stores `(Inf, 0.0)`.
- Converting a `Double32` or `Double16` to a wider pair keeps the sign of
  zero. Functions of those types that compute in `Double64` now return
  `-0.0` where `Base` does (`sin(Double32(-0.0))`), and `cot(Double32(-0.0))`
  is `-Inf`; it was `Inf`.
- Converting a `Double64` to `Double32` or `Double16`, or a `Double32` to
  `Double16`, gives the nearest pair of the narrower type. Before, only
  the high word of the argument was used and its low word ignored, so
  narrowing used only the precision of the high word. The corrected
  result can change the final bits of functions evaluated in a wider type.
- `Double32` and `Double16` results computed in a wider type are narrowed
  using both words and returned as normalized pairs.
- `Float32(x)` and `Float16(x)` of a wider pair are correctly rounded.
  They rounded twice: `Float32(Double64(1 + 2^-24, 2^-80))` was `1.0` and
  is `1.0000001`.
- `Rational(x)` is the exact value of the pair, as a `Rational{BigInt}`;
  `Rational{T}(x)` is exact or throws. `Base.decompose(x)` is exact; it
  threw.
- `BigFloat(x)` is the exact value of a normalized pair, at a higher precision than
  the current one where the pair needs it. `BigFloat(x; precision = p)`
  rounds once. `BigFloat(Double64(-0.0))` is `-0.0`; the sign was lost.
  `nextfloat` and `prevfloat` return normalized pairs, including steps
  through zero and across the subnormal boundary.
- Exact `BigFloat` conversion retains stored subnormal words of all three
  word widths when flushing is enabled. Widening `Float16` and `Float32` words
  from their stored bits preserves their subnormal contributions. Widening a
  pair to a machine float also preserves the sign of zero.
- `Integer(x)` and `convert(Integer, x)` convert exact integers to
  `Int` or `BigInt`. Floating-point colon ranges over the pair types
  use this conversion to compute their length.
- Conversion to a concrete integer type raises `InexactError` unless
  the value is an exact integer in that type's range. Use `round(Int, x)`,
  `trunc(Int, x)`, `floor(Int, x)`, or `ceil(Int, x)` to choose how to
  handle a fractional value. `round(Int, x, mode)` accepts an explicit
  rounding mode.
- Mixed floating-point promotion keeps the wider word width for
  `DoubleFloat` and machine-float operands. A `Double32` with a `Float64`
  gives a `Double64`, and a `Double16` with a `Float32` gives a
  `Double32`. Mixing a pair with `Float128` or `BigFloat` promotes to
  that type. For example, `0.5 * x` and
  `2.0 .* v` for `Double32` data are now `Double64`. Write `x / 2`,
  `0.5f0 * x`, or `2 .* v` to stay in `Double32`. Integers, rationals,
  and irrationals leave the pair's type as it is.

#### Comparison and hashing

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
- Comparison with a number of another type compares the exact values.
  `Double64(1) / 3 == 1 // 3` is `false`, as `1 / 3 == 1 // 3` is;
  `Double32(1) == Double64(1)` is `true` where it was an ambiguity error;
  a `Double32` is compared with a `Float64` without rounding either.
- A pair hashes like any number that is `isequal` to it. `Dict` and `Set`
  can find a `Double64` using an equivalent `Float64` key, and `unique`
  can merge equivalent values of different types.
- `isapprox` is `Base`'s: the default relative tolerance is `sqrt(eps)`
  of the looser operand, and there is no absolute tolerance unless one is
  given. The package's own method used the tolerance of the high word's
  type and allowed an absolute error of `1e-32` silently, so `x ≈ 0`
  held for a tiny `x`. `isapprox(NaN, NaN)` is `false`, and mixed types
  with keywords no longer throw. A test that compares with zero needs an
  positive `atol`. A positive `atol` sets the default `rtol` to zero.

#### Arithmetic

- `+`, `-`, `*`, and `/` of two pairs are defined on the whole range.
  A product or sum that overflows is a signed infinity, and a finite one
  near `floatmax` is finite; before, `*` returned NaN for most overflowing
  products and `+` could return NaN for a finite sum. `floatmax(Double64) / 3`
  was `-Inf` and is `5.99e307`.
- A zero result has the sign `Float64` arithmetic gives it: `-0.0 + -0.0`,
  `0.0 * -1.0`, and `-0.0 / 1.0` are `-0.0`. They were `+0.0`.
- Multiplication is symmetric in its operands for every word type. The
  kernel forms the cross term in both operand orders and takes the mean,
  with no ordering step, so swapping or negating operands preserves the
  result words. This can change the low word from earlier development
  builds.
- Mixed pair and machine-word arithmetic uses the appropriate word
  kernels or promotes the operands to a common type. Near the range limits,
  division scales both operands together where possible to keep the
  intermediate product and its correction representable. The result
  can still lose low-word bits near underflow.
- Arithmetic now returns a zero low word for non-finite results from
  `square`, `cube`, `inv`, `hypot`, `fma`, `ldexp`, and integer powers.
  `fma` handles cancellation across an overflowing intermediate product,
  `frexp` accounts for an opposing low word at a binade boundary, and
  `cbrt` works at the pair's own word width.
- Use the three-argument `fma(x, y, z)` with pair operands. The four-,
  five-, and six-argument word kernels are now internal.

#### Rounding, stepping, quotient and remainder

- `floor`, `ceil`, `trunc`, and `round` account for both words. Before:
  `ceil(Double64(0.0))` and `trunc(Double64(-0.0))` were `1.0`; a value of
  `2^53` or more with a fractional low word was not rounded at all
  (`2^24` for `Double32`); a zero result could lose its sign.
- `round(x)` rounds a tie to the even integer, as `Base` does:
  `round(Double64(2.5))` is `2` and `round(Double64(0.5))` is `0`.
  `RoundNearestTiesAway` and `RoundNearestTiesUp` are exact too.
- Pair rounding handles ties such as a negative high word with a low
  word of `1.5` and returns a zero low word when rounding overflows.
- `modf(x)` follows `Base.modf`: both parts carry the sign of `x`, and the
  fraction is always less than one in magnitude. Before, a value just below
  an integer, such as `Double64(1.0, -1.0e-17)`, gave the integer `1` and a
  negative fraction, and the integer part of a negative fraction was `0.0`
  where `Base` gives `-0.0`.
- `div`, `fld`, `cld`, `rem`, `mod`, `divrem`, and `fldmod` derive
  their results from the exact operands. Quotient-only calls can return
  as soon as the integer quotient is certified. Remainder calls use a
  checked floating-point residual where possible, with an exact-integer
  fallback. The finite remainder keeps the prescribed sign and stays
  strictly below the divisor in magnitude. Paired calls return two results
  for special values. `rem(x, y, RoundNearest)` uses the nearest integer
  quotient, breaking ties toward the even quotient.
  See [the quotient and remainder kernels](src/contract/divrem.jl).
- For finite `x` and a finite positive divisor `y`, `mod(x, y)` lies in
  `[0, y)`, including when a quotient rounded to the nearest machine
  float would land on an integer.
  `mod(Double64(0.0), y)` returns zero for finite nonzero `y`.
- `nextfloat` and `prevfloat` accept integer counts and skip entire
  subnormal high-word intervals. `significand` preserves signed zeros,
  infinities, and NaNs.
- `ulp(Double64)`, `ulp(Double32)`, and `ulp(Double16)` return the
  same spacing as `ulp` of the corresponding value one.

#### Elementary functions

- `sinpi` and `cospi` use both words during reduction. The inverse
  circular functions retain small offsets from ±1. Complex inverse
  functions use wider kernels in cancellation-prone regions, and
  `acosh` follows the sign of the input's imaginary part.
- Near ±1, Double64 `acoth` returns a finite value for a stored nonzero
  subnormal offset on the real domain. Exact poles still return signed
  infinity.
- `csc` and `sec` of a pair are methods of `Base.csc` and `Base.sec`. The
  package had functions of its own with those names; the values are the
  same.
- Domain checks pass the offending operand or word as `DomainError.val`
  and a description as `DomainError.msg`.
- `atan(y, n)` with an integer `n` returns the type of `y`.

#### Text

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
- The real pair parsers, including `GPUDouble32`, accept `base = 0` for
  prefix detection and explicit bases from 2 through 62. Unsupported bases
  raise `ArgumentError`, including in `tryparse`.
- `parse(Double16, s)` returns a normalized pair, like the other word
  widths.
- `tryparse(Double64, s)` returns `nothing` when `s` is not a number, and
  `parse` and `Double64(::String)` throw `ArgumentError`; they threw
  other errors. Every digit of the text is used. Parsing no longer sets
  the global `BigFloat` precision, even for a moment, so it is safe in
  several tasks at once. `parse(Complex{Double64}, s)` is `Base`'s method.

#### Random numbers

- `rand(Double64)` is uniform on the multiples of `2^-106` in `[0, 1)`
  (`2^-48` for `Double32`, `2^-22` for `Double16`), drawn from the
  generator's integer bits. The stream of values for a given seed differs
  from 1.x, where the low word was scaled from a second float and given a
  random sign.
- `randpm` accepts any generator, and its vector form any integer length.
  It accepted only `MersenneTwister`.
- `randn(Double16)` evaluates the polar transform in `Double32` to
  keep intermediate values in range. Seeded Double16 normal streams
  can change.

#### Batches and linear algebra

- `DoubleFloats.simdmap` allocates a destination for the same batch
  kernels used by `DoubleFloats.simdmap!`. Inspect unary admission
  with `DoubleFloats.route(f, inputs)`.
- Dense matrix multiplication and matrix-vector multiplication select
  specialized kernels for qualifying sizes and operands. Other inputs
  use the generic paths. Matrix exponential and the paired trigonometric
  and hyperbolic matrix functions use dedicated scaling and polynomial
  routines where applicable. See [matrix multiplication](src/linalg/matmul.jl)
  and [matrix functions](src/linalg/matfun.jl).

#### Devices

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

#### Names and optional packages

- Qualify the Unicode arithmetic operators with `DoubleFloats`, or use
  `add2`, `sub2`, `mul2`, and `div2`. For example, write
  `DoubleFloats.:(⊕)(x, y)`. The legacy special-value helpers and
  conversion macros emit deprecation warnings. For the deprecated
  two-argument `normalize(x, y)`, divide each argument by `hypot(x, y)`
  when the hypotenuse is nonzero.
- The legacy surface no longer exports `fmod`, `sld`, `tld`, `signs`,
  `spread`, `isnonzero`, `isnonpositive`, `isnonnegative`,
  `isfractional`, `isnormal`, `issquare`, or `matrixfunction`.
  Use `sum(modf(x))` to recombine the parts, `trunc(x / y)` for
  division rounded toward zero, and `round(x, RoundFromZero)`
  for rounding away from zero.
- The unused exports `loggamma` and `lgamma` were removed. Neither had a
  binding in DoubleFloats.
- `GenericLinearAlgebra`, `GenericSchur`, and `SpecialFunctions` are optional
  dependencies. Load both linear-algebra packages for Schur-based matrix
  operations. Load `SpecialFunctions` 2 for its methods on the pair types,
  including Bessel, elliptic, gamma, and error functions.
- `@via_df32` with three arrays returns `Float32`; it returned `Float64`.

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

### Performance and verification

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

[benchmarks]: https://github.com/JuliaMath/DoubleFloats.jl/blob/v2.0.0/docs/benchtable.md
[devices]: https://github.com/JuliaMath/DoubleFloats.jl/blob/v2.0.0/docs/src/device.md
[display]: https://github.com/JuliaMath/DoubleFloats.jl/blob/v2.0.0/docs/src/stringshowparse.md
[migration]: https://github.com/JuliaMath/DoubleFloats.jl/blob/v2.0.0/docs/src/upgrade.md
