# Technical Guide

See the contributor guide for guidance on adding routes, tests, and
benchmarks for new operations. [Adding New Functions](addingfunctions.md)

## Number representation and arithmetic

### Representation as an unevaluated sum

A [`DoubleFloat{T}`](glossary.md#glossary-underlying-type) holds two
floats, [`hi`](glossary.md#glossary-components) and `lo`. Their exact sum
is the represented value. A [normalized pair](glossary.md#glossary-normalized-pair)
has the nearest underlying word as its high word.

```math
\mathrm{value} = \mathrm{hi} + \mathrm{lo},
\qquad \mathrm{hi} = \operatorname{RN}_{T}(\mathrm{value}).
```

`hi` is the sum rounded to `T` and `lo` is the represented sum minus
`hi`. The underlying word sets the exponent scale. Near underflow,
spacing limits the bits a low word can
retain. For `Double64`, the [nominal precision](glossary.md#glossary-precision) is 106 bits and the
accuracy reports use `2^-104` as the relative working unit.
[Representation and precision](characteristics.md)

### Error-free transformations

Scalar arithmetic uses `two_sum` and `two_hilo_sum` for sums and
`two_prod` with `fma` for products. These transformations return the
rounded word and its residual when the inputs are finite and the
intermediates and residuals are representable. Division and square
root also use a [Newton-like correction](glossary.md#glossary-newton) to recover low bits. A result
stored as a single DoubleFloat can still round.
[Error-free transformations](glossary.md#glossary-error-free)

A zero low word describes the input pair. The output can still need a
low word, as happens when taking the [reciprocal](glossary.md#glossary-reciprocal) of `Double64(3.0)`.
Multiplication forms the cross term with the fused operation in both
operand orders and takes the mean of the two. This preserves the result
words when callers swap or negate operands, with no ordering step. Batch
kernels that mirror those products call the same kernel.

## Scalar functions

### Elementary function algorithms

#### Exponential and logarithmic functions

The [guarded](glossary.md#glossary-kernel) Double64 paths
are described [below](#Faster-Double64-elementary-kernels). The other
exponential paths use either the 16-entry base-2 table or a reduction
with three squarings. Arguments safely past the zero-rounding
threshold skip the polynomial. For `Double64`, `exp` [overflows](glossary.md#glossary-overflow) near
709.78 and rounds to zero near −745.13. For subnormal output, both
words determine the nearest point on the underlying grid. Directed
[MPFR](glossary.md#glossary-bigfloat) bounds refine a rounding decision
near a midpoint. Ordinary `Double32 exp` uses the guarded Float64 route
when it can represent the input exactly. Its fallback preserves the
two input words and rounds directly to the Float32 grid in the
underflow band.

Outside the guarded Double64 log ranges, the 32-center table path
rescales tiny inputs and checks both source and destination exponent
fields before shifting the low word. `log10` also uses this
base-2 kernel and converts its result to base ten.
A pair can have a subnormal low word with a normal high word. When
word spacing dominates the relative error, assess rounding against the
available grid. [Accuracy Report](accuracy_report.md)

#### Cube root and fused multiply-add

Scalar `cbrt` returns a
`DoubleFloat`. For extreme `Double64` inputs it scales both words by
`2^(-3k)` before Newton refinement and scales the root by `2^k`
afterward. This keeps intermediate products in range and retains the
input's low-word contribution at working precision. Near [cancellation](glossary.md#glossary-cancellation),
`fma` and `muladd` for three `Double64` operands refine the result
with an [allocation-free](glossary.md#glossary-allocation) expansion. Its tuple capacity grows one slot
at a time as product and addend terms are inserted.

#### Trigonometric functions

The scalar kernels in `trig.jl` reduce arguments with `mod2pi` and
use intervals such as [`[0, π/32]`](glossary.md#glossary-triple-double) with tabulated `sin` and
`cos` [anchors](glossary.md#glossary-dyadic) and short [Taylor kernels](glossary.md#glossary-series). Reductions near the roots
(`x - π/2`, `x - π`) carry a [triple-double π](glossary.md#glossary-triple-double) to preserve the low word.
Each Taylor kernel has a bounded interval `|r| ≤ π/32`.

#### Hyperbolic and inverse hyperbolic functions

The general hyperbolic kernels use exponentials. Near overflow,
`Double64` `sinh` and `cosh` evaluate the exponential in `Float128` and
scale before converting the result. This extends their finite range to
about 710.476 in input magnitude. [Float128 and Quadmath](glossary.md#glossary-float128)

The inverse hyperbolic kernels in `src/elementary/archyperbolic.jl` preserve relative
precision near sensitive points and avoid squaring large arguments.

For the odd functions `asinh` and `atanh`, evaluate at `a = abs(x)`
and restore the sign.

| Function | Central form or form near 1 | Other route |
|:---------|:----------------------------|:------------|
| `asinh` | `log1p(a + a²/(1+√(1+a²)))` | `log(a) + ln2` for large magnitudes |
| `acosh` | `log1p(u + √(u(2+u)))`, with `u = x - 1` exact near 1 | `log(x) + ln2` for large arguments |
| `atanh` | `½·log1p(2a/(1-a))` for [heads](glossary.md#glossary-head) through `½` in magnitude | `½·(log1p(a) - log1p(-a))` beyond that split on the real domain |

`asinh` and `acosh` switch to the logarithmic form at a head magnitude
of `4 / eps(T)`, where `T` is the word type. To retain small offsets
from a unit magnitude, `asech` forms `(1-x)/x` and `acoth` forms
`2/(abs(x)-1)`. `acsch` normally evaluates `asinh(inv(x))`. For
subnormal `Double64` inputs, it uses a scaled logarithm.

#### Special functions

For `agm` in the core and `ellipk` in the SpecialFunctions extension, the [AGM iteration](glossary.md#glossary-agm)
stops when the gap `|a-b|` stops shrinking. This stopping rule tracks
the [roundoff floor](glossary.md#glossary-roundoff-floor) at the operand scale.

The error, gamma, and Bessel functions use `Float128` from Quadmath.
Its 113-bit significand exceeds `Double64` working precision.

### Faster Double64 elementary kernels

The kernels below use a short reduced interval or a bounded direct
approximation. The extra speed comes from fewer pair operations
and less [reconstruction](glossary.md#glossary-range-reduction). Near a root, pole, or [format limit](glossary.md#glossary-exponent), the
accuracy of the reduced argument or the available output spacing
determines which path is appropriate.

#### Exponentials and logarithms

**`exp` and `exp2`** use two-word values of [`2^(j/128)`](glossary.md#glossary-scalar-reduction-indices).
For `exp`, a high-word estimate selects the integer index. A three-part
`ln(2)/128` then reduces the original argument in natural units,
including its low word. The first product is exact in the
admitted range because its constant head is shortened. `exp2` uses
an exact [dyadic center](glossary.md#glossary-dyadic) and a polynomial in base-2 units instead.
Both evaluate a degree-nine polynomial and reconstruct with one
pair multiplication and one exact power-of-two scale.
The fast input-head ranges are `[-670, 709.78]` for `exp` and
`[-966, 1023]` for `exp2`. Near overflow, `exp` compares both input
words with the overflow threshold and applies the same fine reduction
with a split power-of-two scale to finite results. The low-range paths
use a separate reduction and subnormal rounding.

**`expm1`** carries the exponential offset from one for Double64 heads
with magnitude through one. A tiny argument returns directly before
any halving can quantize away the input. Otherwise the reduced
polynomial omits its constant term and three fused updates
[`q ← 2q + q²`](glossary.md#glossary-exp-offset) carry the offset through reconstruction. If the reduction
selects an integer [`n`](glossary.md#glossary-scalar-reduction-indices), the final expression is `(2^n - 1) + 2^n*q`.
For `n = 0`, the result is simply `q`.

**`log` and `log2`** use 128 exact dyadic mantissa centers and store
anchors in the requested base for heads between `2^-500` and `2^500`.
They evaluate an [odd series](glossary.md#glossary-series) on [`t = (m-c)/(m+c)`](glossary.md#glossary-log-reduced-variables). Normalizing the
numerator before the reciprocal refinement is essential when its high
word is small. Using the upper [binade](glossary.md#glossary-binade)'s anchors relative to the
next power of two keeps the exponent contribution and residual from
nearly cancelling. In the near-one interval, the numerator `x - 1`
is formed directly. A second residual correction accounts for the
tail of the denominator and the rounding of the first quotient
correction.

**`log1p`** shares the [compensated quotient](glossary.md#glossary-compensated) with numerator `x` and
denominator `2 + x` for Double64 heads with magnitude through 0.125.
The outer part of this interval retains more terms and more
pair coefficients. Forming `x` or `x - 1` directly
also lets the natural logarithm return the first-order term when it is
too small to halve without losing representable bits.

#### Trigonometric and hyperbolic approximations

**`atan`** reduces by reciprocal for magnitudes above one and uses
17 dyadic anchors at `j/16` on the unit interval. The tangent
subtraction formula leaves a reduced argument of magnitude about
`1/32`. Nine odd correction terms replace the former square-root
half-angle step. The highest-degree terms use one word and the
remaining terms retain two. Tiny inputs return directly, preserving
the sign and avoiding underflow from an intermediate halving.

**`sinh`, `cosh`, `tanh`, and `tan`** use direct bounded
approximations. `sinh` and `cosh` evaluate odd and even Taylor series
for magnitudes through one, with one-word coefficients only in
the highest terms. The tangent functions use the same rational
correction derived from the [continued fraction](glossary.md#glossary-continued-fraction) for `tanh(x)/x`.
They change the sign of the squared argument to select circular
or hyperbolic tangent. Keeping the correction separate from `x`
protects relative accuracy at zero. The rational ranges extend to
one for `tanh` and one-half for `tan`. Outside that interval,
`tan` keeps its circular reduction where the reduced sine and cosine
are safely away from zero. The wider path uses Float128 when it
can store both input words exactly. Otherwise a local MPFR
calculation includes the low word in the [argument reduction](glossary.md#glossary-range-reduction).

### Inspect a route

`DoubleFloats.route(f, x)` returns the declared scalar [route](glossary.md#glossary-route) selected for
an input. For several scalar arguments, the query accepts arguments of
the same type. `DoubleFloats.guarantee(f, T)` summarizes the declared
scalar chain. An absent declaration returns `nothing`.

A combined guarantee uses the weakest [tier](glossary.md#glossary-tier) and the largest bound when
the approximate routes share an error metric. The measured intervals
and preconditions describe the scope of that evidence.

```jldoctest
julia> using DoubleFloats

julia> DoubleFloats.guarantee(acoth, Double64).bound
2.225
```

The declared host elementary routes with sampled forward-error bounds
use 2.225 working units. The [Accuracy Report](accuracy_report.md) also
reports grid-based errors for quantization-limited results.

#### Double64 scalar benchmarks

See the [Benchmark Report](benchmark_report.md) for measured workloads,
input fixtures, and timings.

### Faster Double32 elementary kernels

A Double32 value consists of two Float32 words. For [ordinary scalar](glossary.md#glossary-scalar-vector-matrix)
calls on this format, a single Float64 evaluation provides additional
working precision when the input conversion is exact. The guard
bounds the head and the magnitude of the low word, then subtracts the
head from the Float64 sum to check that this recovers the low word
exactly. The output is split into a rounded Float32 head and its
residual, rounded to Float32.

| Scalar operations | Admitted high words |
|:---|:---|
| `exp` | −64 to 80 |
| `exp2` | −96 to 112 |
| `exp10` | −5 to 5 |
| `expm1` | Magnitudes from `2^-40` to 20 |
| `log`, `log2` | 0.125 to 0.875 or 1.125 to `10^6` |
| `log10` | 0.0625 to `10^6` |
| `log1p` | −0.5 to 50, magnitude at least `2^-40` |
| `sin`, `cos` | Magnitudes from `2^-10` to 4 |
| `tan` | Magnitudes from `2^-40` to 4 |
| `cot`, `csc` | Magnitudes from `2^-10` to 4 |
| `sec` | −4 to 4 |
| `sinpi` | Magnitudes from `2^-40` to 2.999, apart from 0.999 to 1.001 and 1.999 to 2.001 |
| `cospi` | −3 to 3 |
| `asin` | Magnitudes from `2^-40` to 0.999 |
| `acos` | −0.999 to 0.999 |
| `atan` | Magnitudes from `2^-40` to 1000 |
| `acot` | Magnitudes from `2^-40` to 20 |
| `acsc` | Magnitudes from 1.01 to 20 |
| `sinh`, `cosh` | Magnitudes from `2^-40` to 20 |
| `tanh` | Magnitudes from `2^-40` to 12 |
| `coth` | Magnitudes from `2^-10` to 12 |
| `csch` | Magnitudes from `2^-10` to 20 |
| `sech` | −20 to 20 |
| `asinh` | Magnitudes from `2^-40` to 1000 |
| `acosh` | 1.01 to 1000 |
| `atanh` | Magnitudes from `2^-40` to 0.999 |

Each range leaves out the arguments whose result can be a negative zero,
infinite, NaN, or beyond the `Float32` range, and was measured on 200,000
arguments: the largest error is between 0.123 and 0.140 unit. The
measurements are in `docs/reports/double32-float64.md`, written by
`test/tools/qualify32.jl`, which reads the same table the code is
generated from. `asec`, `asech`, `acsch`, and `acoth` do not take this
route: `asech` measured 0.44 unit and `acoth` 0.150.

A sparse low word can determine the whole answer near a root. For
example, converting `Double32(1.0f0, Float32(2^-60))` to Float64
rounds it to one. The logarithm uses the two-word path for that
input. Exponential underflow and overflow use dedicated format-limit
paths. Exact zero arguments to the odd functions and `log1p` keep their
stored sign. The [native Double32 batches](#Native-Double32-batches)
work directly on both Float32 words, on narrower ranges of their own.

## Vector evaluation

### [Elementary vector kernels](@id elementary-vector-kernels)

The [User Guide](userguide.md#Elementwise-operations-on-vectors) describes
`DoubleFloats.simdmap!`, including axes, overlapping inputs, and exceptions.
The driver checks storage and element types once per call. The batch kernels
reuse the scalar coefficients and error-free transforms without reassociation
or [`@fastmath`](glossary.md#glossary-fastmath). They operate on the ordinary interleaved arrays of high and
low words.

For a native route, the driver checks both words in blocks of up to
32 or 64 elements, depending on the operation. The intervals below
bound the high word. The low word must be
finite and at most half the high word's binade [ulp](glossary.md#glossary-ulp) in magnitude. The
bounds leave room for the low word and nested intermediate operations.
Vectors shorter than 64 elements take the scalar path.

| Input type and operations | Native ranges and result |
|:---|:---|
| [`Double32`](glossary.md#glossary-doublefloat) `atan`, `tan`, `sinh`, `tanh`, `log2`, `log1p` | See [Native Double32 batches](#Native-Double32-batches) for the head ranges and arithmetic. |
| `Double64` `exp2` | Heads on −966 to −0.001 or 0.001 to 1023. |
| `Double64` `exp`, `exp10` | `exp` on −670 to −0.001 or 0.001 to 709.78. `exp10` uses three-word base conversion on absolute heads from 0.001 to 300. |
| `Double64` `log2`, `log`, `log10` | Direct regime strictly between 15/16 and 17/16. Outside that interval, `log2` and `log` use the 128-center table for heads from `2^-500` to `2^500`. `log10` uses the 32-center table from `2^-915` through the largest finite head. |
| `Double64` `log1p`, `expm1` | `log1p` on 0.005–0.05. `expm1` uses an offset kernel with fixed integer reduction on `[2^-5, 2^-4)`, direct offset reconstruction on `[0.5, 1]`, and exponential subtraction on `(1, 670]`. These ranges refer to absolute heads. |
| `Double64` power | Scalar `Int` exponent `5` with bases on 0.5–1.5, or vector `Double64` exponents on 0.2–0.9 with bases on 1.1–1.5. |
| `Double64` `sin`, `cos`, `sincos` | Absolute head from 0.005 up to 6.28125 radians, exclusive of the upper bound. `sincos` writes a tuple. |
| `Double64` `tan` | Rational kernel for absolute heads on 0.005–0.5. Above 0.5 through the wider circular range, it excludes 0.11 radians around pole heads and a small window around π. |
| `Double64` `cis` | Absolute heads on 0.005–0.09 and strictly between the direct Taylor cutoff (approximately 0.09817) and 6.28125. Writes a complex result. |
| `Double64` `hypot` | Both absolute heads on 0.25–8. |
| `Double64` `inv` | Absolute head from `2^-256` through `2^256`. |
| `Double64` `cot`, unary `atan` | Positive heads on 0.005–0.09 for `cot` and from 0.005 up to one, exclusive, for `atan`. |
| `Double64` hyperbolic functions | `sinh`, `cosh`, `tanh`, `csch`, `sech`, and `coth` on positive heads on 1.1–5. `sinh`, `cosh`, and `tanh` also have a direct path for absolute heads on 0.005–1. |
| `Double64` inverse hyperbolic functions | `asinh` on 0.005–0.045, `acosh` on 1.00002–1.001, `atanh` on 0.005–0.025, `acsch` on 30–50, `asech` on 0.999–0.99998, and `acoth` on 40–100. |
| `ComplexDF64` `square`, `abs2`, `exp`, `sinh`, `cosh` | Real head on 1.1–5 and imaginary head on 0.005–0.09. `abs2` writes a real result. |
| `ComplexDF64` `sin`, `cos`, `tan`, `cot`, `DoubleFloats.csc`, `DoubleFloats.sec` | Imaginary head on 1.1–5. Real head on 0.005–0.09 for `sin` and `cos`, or 0.005–0.045 for the other four. |
| `ComplexDF64` `tanh`, `coth`, `csch`, `sech` | Real head on 1.1–5 and imaginary head on 0.005–0.045. |

Mixed blocks normally use the scalar loop, which preserves exception
order. The circular kernels prefer the small-angle route and then
try the wider circular reduction. The wider route reuses the three-word
π reductions and resolves the table sector using both input words.
For `exp2`, ordinary `expm1`, `sin`, `cos`, `tan`, and wider `cis`, a [block](glossary.md#glossary-batch)
with at most one eighth of its lanes excluded can evaluate safe
substitute inputs with [SIMD](glossary.md#glossary-simd) and then
repair those lanes with the original scalar calls. This requires every
excluded input to pass a wider check that makes the scalar calls and
assignments safe. Blocks containing a potential domain error go through
the scalar loop before any element of the block is written.

The pi-scaled trig functions, binary `atan` and `DoubleFloats.atanxy`,
and the inverse circular functions other than unary `Double64` and `Double32` `atan`
use the existing scalar algorithms inside the batch. The same applies
to complex `sqrt`, `log`, and the inverse complex functions. This preserves
special values, signed zeros, argument quadrants, and complex branch cuts.
[Threaded](glossary.md#glossary-threading) calls use contiguous chunks.
Supported unary functions generally start at 4,096 elements.
`Double64` hypotenuse uses a 16,384-element threshold. Reciprocal and
the supported integer-power calls use a 65,536-element threshold.

### Native Double32 batches

The six native batch kernels operate directly on both Float32 words,
including sparse low words that would be rounded away in a Float64 sum.
Each was derived for a range of the high word: magnitudes from `2^-40`
to 0.5 for `tan`, to 1 for `atan`, `sinh`, and `tanh`, to 0.0625 for
`log1p`, and 0.125 to 0.875 or 1.125 to 8 for `log2`. A block with a
high word outside the range is evaluated by the scalar method, so there
the batch and the scalar call return the same words. `atan`
reduces around the nearest dyadic center `j/16` and evaluates a short
odd polynomial. `sinh` uses a tapered odd Taylor series. `tan` and
`tanh` share a shortened continued fraction, with the sign of the
squared argument distinguishing the two functions. `log2` reuses
the existing Float32 table and returns exact integers on powers of two.
`log1p` uses a [compensated quotient](glossary.md#glossary-compensated) `t = x/(2+x)` followed by a
[five-term odd series](glossary.md#glossary-series) for the natural logarithm. Its short interval
keeps `abs(t) < 0.033`, allowing the three highest coefficients to use
single Float32 words.

The shared driver uses a native loop on eligible dense blocks and scalar
calls elsewhere. `expm1` benefits from the guarded scalar route in
batches. See the [Accuracy Report](accuracy_report.md#Double32-vector-kernels)
for sampled errors.

### Batch benchmarks

The [Benchmark Report](benchmark_report.md) compares scalar and batch
calls on specified inputs. When measuring your own workload, include
admission and fallback costs. Input types, vector length, storage and
the distribution of eligible inputs across blocks affect the result.

#### Double32 benchmarks

The Double32 batch benchmarks reuse an allocated destination. Compare
their results with the [Accuracy Report](accuracy_report.md) for the
sampled native routes and input ranges.

### To be well-balanced

Choose the time and error bounds that matter to the workload. Measure
both the scalar and batch calls on the same inputs, including cases
near admission boundaries. Use the available lattice spacing for
quantization-limited results near underflow.

## Linear algebra

### Factorizations and matrix equations

[LAPACK](glossary.md#glossary-blas-lapack) covers only `Float32/64` and their complexes, so DoubleFloats
uses generic Julia [factorizations](glossary.md#glossary-factorization). Load both GenericLinearAlgebra and GenericSchur for the extension-backed methods.

- `lu`, `qr`, `\`: LinearAlgebra's generic kernels.
- [`eigen`](glossary.md#glossary-eigen), `eigvals`, [`schur`](glossary.md#glossary-schur), `hessenberg`: [GenericSchur](glossary.md#glossary-schur) (QR iteration).
  DoubleFloats owns explicit `eigen`/`eigvals` methods
  (in the GenericLinearAlgebra extension) that pin this routing, detect
  hermitian input (tridiagonalization + symmetric QR: real eigenvalues,
  orthonormal vectors), and normalize output conventions to match the
  LAPACK route (real `Eigen` for a real spectrum, `(real, imag)` sorting,
  unit-norm vectors).
- `svd`: GenericLinearAlgebra.
- `sylvester`/`lyap` (`sylvester.jl`): Bartels–Stewart — Schur
  factorizations of both operands, triangular back-substitution,
  transform back.
- `lq`: the generic Householder QR of the adjoint, repackaged as an
  `LQ` factorization (`A = L·Q ⟺ A′ = Q_qr·R`), with the missing
  `LQPackedQ` materialization/multiplication kernels supplied for
  DoubleFloat element types.

### [Matrix functions](@id matrix-function-kernels)

See [Linear Algebra](linearalgebra.md#Functions-of-whole-matrices) for
function domains and a worked example. The dedicated implementations in
`src/linalg/matfun.jl` can handle [defective inputs](glossary.md#glossary-jordan). Structure checks apply
to the stored matrix. For a skipped entry, both words of each component
must be zero.

#### Polynomial evaluation and triangular structure

- **Exponential and trig/hyperbolic families.** The exponential uses
  [scaling and squaring](glossary.md#glossary-scaling-squaring) with a degree-34 Taylor polynomial evaluated by
  [Paterson–Stockmeyer](glossary.md#glossary-paterson-stockmeyer). For ordinary real `Double64` input with a
  positive one-norm up to `2^-7`, it uses degree 15. The circular and
  hyperbolic pairs share their powers and apply double-angle formulas.
  `cos` and `cosh` use the even polynomial alone.
- **Triangular products.** For eligible dense `Double64` and
  `ComplexDF64` triangles from size 64 and with input one-norm at most
  8, the polynomial and reconstruction products skip structurally zero
  entries. The products retain ascending accumulation order and check
  both words before using the [packed arithmetic](glossary.md#glossary-packed). Lower triangles are
  handled by transpose. `tan` and `tanh` also use triangular right
  division when the computed denominator is triangular and its
  distance from [identity](glossary.md#glossary-identity-matrix) in the one-norm is at most 0.5.

#### Square roots, logarithms, and powers

- **Square root.** A triangular input uses the [Björck–Hammarling recurrence](glossary.md#glossary-bjorck-hammarling) on the original matrix. In the near-identity envelope
  [`‖T - I‖₁ ≤ 0.625`](glossary.md#glossary-matrix-bound), eligible triangles from size 96 use blocks of
  width 12. Rectangular updates pack directly from views, reusing
  per-call buffers, and the off-diagonal blocks are obtained by
  [triangular Sylvester solves](glossary.md#glossary-sylvester). The point recurrence handles small
  and excluded cases.
- **Logarithm.** The triangular route takes square roots until
  `‖T - I‖₁ ≤ 1/4` or the iteration cap is reached. It forms
  `G = (T - I)/(T + I)` by a triangular right solve and evaluates the
  atanh series. For eligible triangles, products use dense packed
  multiplication from size 24 and triangular packed multiplication
  from size 64. The inverse scaling uses the blocked square root
  whenever the current factor qualifies.
- **Schur reconstruction.** General `sqrt` and `log` use complex
  Schur factors. Eligible `ComplexDF64` factors from size 16 use a
  materialized adjoint in the packed reconstruction. The real-input
  result still goes through the usual imaginary-roundoff check.
- **Fractional powers.** The usual `exp(p * log(A))` route can use
  the triangular optimizations in both stages. For ordinary
  nonsingular real `Double64` triangles in the near-identity
  envelope above, an exact exponent of one-half uses `sqrt`
  directly. The existing logarithm branch handles singular cases.

#### Diagonal and symmetric matrices

Ordinary real `Double64` diagonal inputs use scalar diagonal
evaluations for `exp`, `sqrt`, `log`, and the sine/cosine and
hyperbolic sine/cosine families when the absolute diagonal heads
are on `[2^-64, 8]`.
The `sqrt` and `log` diagonal routes require positive entries.
For ordinary real symmetric inputs from size 32 with
one-norm at most 0.875, `exp` and the same paired and single-output
trig and hyperbolic functions use the polynomial drivers.
Other eligible symmetric/Hermitian inputs use [eigendecomposition](glossary.md#glossary-eigen).

The general routes retain the type and branch conventions for
`sqrt`, `log`, and matrix powers. `cbrt`, `sinpi`/`cospi`, and the
matrix inverse circular and hyperbolic functions still use
[eigen-diagonalization](glossary.md#glossary-jordan), which requires a diagonalizable argument.

#### Matrix benchmarks

See the [Benchmark Report](benchmark_report.md) for the matrix fixtures
and timings. Size, structure, and element type determine which
specialized paths are eligible.
