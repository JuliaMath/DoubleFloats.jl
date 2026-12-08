# Recovering CPU performance in DoubleFloats 2.0

This review covers all 71 benchmarks whose unrounded 2.0.0 time reached
110% of the time measured for 1.12.0, out of 275 shared CPU workloads.
Both versions ran on Julia 1.12.7,
on one pinned Intel Core i9-14900K performance core, with one BLAS
thread. The 1.12.0 tag is `c8491416` and the 2.0.0 candidate is
`ce2fe980`. The original comparison used the same stored input words and
dependency versions and took the best warmed sample in two rounds per
version. A focused rerun reproduced 70 of 71 ratios at or above 1.10.
The exception was `Double32` broadcast `cos`, which measured 0.987×
on the rerun. The proposed sine and cosine route still ran faster on
that workload.

The inventory at the end uses the original timings to determine
membership. The prototype column gives a warmed trial against the
2.0.0 implementation. It measures the same workload unless the row
explicitly describes a caller-level substitution. Some prototypes share
changes, so their results measure the combination. A measured speedup
qualifies the tested inputs. The implementation notes specify the
checks and fallback needed for the rest of the public domain.

Seventy workloads have a tested route that saved at least 5% of the
current time in the focused probes. In 54 cases, the alternate also
matched or beat the original 1.12.0 time. These comparisons to 1.12.0
use the published baseline from the earlier run. For `Double32`
construction from raw words, the tested public-constructor alternatives
saved at most a few percent. Keep the existing constructor and avoid
rebuilding pairs at call sites that already have a normalized value.

The scratch checks included 64,509 assertions against 384-bit references
and exact comparisons, representative signed-zero and subnormal checks
with flushing enabled, 3,104 additional formatting and matrix checks,
and four LU inputs per width with pivot and high-precision residual
checks. The elemental references used three seeds per function.
Independent scratch probes checked exact result words for the bounded
broadcasts. Ratios close to a measurement boundary merit another run on
the finished implementation.

## Resolve the golden corpus differences

The CPU implementation trial changed 35 of 481 golden subjects on
Julia 1.12.7. A clean checkout at `b386bfac` matched all 481. An
isolated checkout also matched all 481 after restoring the previous
scalar arithmetic, hypotenuse, and elementary methods. That checkout
retained the exact widening helper used by BigFloat and the other
preliminary changes.

An input-by-input comparison found 14,137 changed results. Against a
384-bit reference, 11,558 were closer, 2,466 were farther away, and 113
had the same error. The changed entries exhibited no signed-zero,
exception, or finite/nonfinite differences. The table gives maxima over
changed entries in units of
`max(abs(reference) * 2^(2 - 2precision(word)), nextfloat(zero(word)) / 2)`.
For complex results it uses the magnitude of the complex difference.
These units compare the prototype with the baseline. Each route still
needs to satisfy its documented accuracy criterion.

| Changed subjects | Entries | Worst new error | Resolution |
| --- | ---: | ---: | --- |
| Double16 `+`, `*`, `/` with pair and mixed inputs | 3,439 | 0.997 | One Float64 calculation and narrowing replaces the sequence of half-word operations. Every changed entry improved or tied. Verify midpoint and cancellation cases before accepting the new bits. |
| Double16 powers and `tanpi` | 2,494 | 1.484 | These inherit the changed arithmetic. Check near integer powers, reduction boundaries, poles, and signed zeros. |
| Double16 `sqrt` | 433 | 0.175 | Float32 evaluation and the half-word split change rounding. Keep the domain and subnormal fallbacks. Test squared rounding midpoints and both ends of the admitted range. |
| Double16 `hypot` with pair and mixed inputs | 2,779 | 2.203 | The pair-to-pair results improved on every changed entry. Correct the mixed Float16 call as described below. |
| Double32 `inv`, `hypot`, and complex `abs` | 3,273 | 0.124 | Exact widening and one split change the low word. Reject inputs with an unrecoverable low word. Check rounding, operand reversal for `hypot`, subnormals, and signed zeros. |
| Double32 `sin`, `cos`, `log10`, `sincos`, and SIMD `sin`/`cos` | 1,172 | 0.129 | Rounding a Float64 result before splitting adds error. Only one changed entry got closer to the reference. Record the admitted range and measured error in the route metadata before enabling the fast path. |
| Double32 complex `exp`, `sin`, `cos`, `tan`, `sinh`, `cosh`, and `tanh` | 547 | 7.265 | These inherit the changed real functions. Correct the cancellation in complex `tan` as described below. Check the real and imaginary errors individually before accepting new complex entries. |

**Mixed Double16 hypotenuse.** Add symmetric methods for
`hypot(::Double16, ::Float16)` and its reverse. Within the pair route's
admitted range, wrap the Float16 as a zero-tail Double16 and use the
same hypotenuse kernel. Use the existing generic path outside that range.
Julia's generic mixed call evaluates its own hypotenuse, where the
arithmetic changes can introduce intermediate rounding. For
`x = Double16(Float16(0.09814453125), Float16(-1.3709068298339844e-5))`
and `y = HI(x)`, the error dropped from 2.2025 units to 0.0492. The
same probe resolved all six changed entries above two units. Test operand
reversal, opposite signs, zeros, infinities, and admission boundaries.

**Double32 complex tangent.** The denominator
`cos(2real(z)) + cosh(2imag(z))` can lose many bits near real poles.
Keep the guard in the complex kernel. When a finite input gives a
small denominator, evaluate in `Complex{Double64}` and narrow once.
A scratch probe using `0 < abs(HI(denominator)) < 1/8` brought the
worst finite comparable result over the full tangent subject down
from 276.563 to 1.096 units. Many of the large errors were already
present in the baseline. The implementation also admits a rounded-zero
denominator for finite inputs. In the wider path it computes the
denominator as `cos(real(z))^2 + sinh(imag(z))^2` to avoid cancellation.
Complex `tanh` uses the same wider calculation after rotating its input. [Complex kernels](../src/elementary/complex.jl)

Keep the current corpus while correcting these routes. Use
`test/golden/diff.jl` to review the final differing inputs. Test
normalization, midpoint rounding, signed zeros, domain errors, and
subnormals in both underflow modes independently from the hashes.
After those checks pass, regenerate only the intentionally changed
subjects in the same change as their implementation. Require bit
identity for the other subjects. Run the CPU suite on Julia 1.10 and
1.12, then rerun the CPU benchmarks on Julia 1.12. The inventory below
still reports the original prototype timings.

## 1. Widening to Float64 and BigFloat

**Float64 widening for Double32.** In
[`convert.jl`](../src/contract/convert.jl), the vector loop inherits a
Float32 subnormal check on each word. In
[`constructors.jl`](../src/core/constructors.jl), decode a subnormal
word as its mantissa bits times the constant `0x1p-149`, with the sign
inserted in the Float64 result. Select that value for exponent-zero
words and the hardware conversion for the others. This avoids a
general `ldexp` call. Keep the final zero select so a negative-zero
high word survives. The branch-free scalar decoder, compiled in the
original broadcast, took about 0.65 µs per 1,024 values. A dense host
loop that reads the underflow mode once and uses direct conversions in
gradual mode took 0.20 µs. Use the bit decoder for flush mode and for
callers whose mode is unknown. Check on platforms where the runtime
mode query can distinguish flushing of operands as well as results.
A per-block exponent check is an alternative where that query is
unavailable.

**Float64 widening for Double16.** A Float64 holds the exact sum of two
finite half words across their full exponent span. In a dense block
with finite nonzero heads, convert both words and add in Float64. Route
blocks with zero or nonfinite heads through the existing converter. The
guarded loop took 0.80 µs per 1,024, down from 1.13 µs. A per-value
integer sign repair took 1.77 µs. Test both signs of zero, legacy
nonfinite representations, and low subnormals in the fallback.

**BigFloat.** Avoid decoding both mantissas for the common case in
`_exact_precision`. For ordinary nonzero words, the exponent span plus
the word precision and a carry bit is a sufficient upper bound. Use the
requested ambient precision directly when it meets that bound. An
ambient precision of at least 41 bits covers the full finite half-word
span. When a half or single pair sums exactly into a Float64, construct
one BigFloat from that sum. Verify exactness for a single pair by
recovering both addends in Float64. Otherwise keep the current in-place
`mpfr_add_d` path for a normal low word. The gain there comes from
skipping the exact bit-span calculation when the bound suffices.
Retain exact bit-span calculation and subnormal decoding for the
fallback. The explicit-precision overload needs its current
single-rounding behavior when the requested precision is smaller than
the actual span. For the default overload, refine the upper bound to
the current exact requirement when the ambient precision falls short.
This preserves the result precision as well as the value.

## 2. Round-trip decimal formatting

[`digits.jl`](../src/io/digits.jl) formats and reparses several
candidate strings for ordinary nonzero low words. From the word
exponents and low-word spacing, select one decimal length slightly
above the estimated round-trip requirement. Format once, parse once,
and accept only when the stored words match. Keep the current exact
decimal fallback for wide exponent gaps, binade boundaries, and a
failed candidate. Keep the existing signed-zero, infinity, and NaN
paths. The scratch fast path used scientific notation and took
65–75 µs per 64 values, down from 222–273 µs. Pass accepted digits to
`_print_decimal` to retain the package's fixed and scientific notation
policy. The timing covers the candidate route before that rendering
step. The candidate can add significant digits while preserving the
documented round trip.

For a compact implementation with the current notation policy,
construct the decimal acceptance interval directly. Intersect the
high-word nearest-even interval with the low-word nearest-even
interval shifted by the high word. Track open and closed midpoint
endpoints, and handle carries into an adjacent high word using the
existing renderer as the fallback. Search for the smallest decimal
coefficient within that interval using cached powers of five and
integer scaling. The common half and single paths fit fixed-width
integer intermediates with suitable range guards. Use a wider integer
product or the exact fallback for double pairs and distant low words.
This avoids repeatedly allocating a string and parsing it just to
check the interval. The interval printer itself still needs timing and
midpoint verification.

## 3. Comparisons, sorting, and abs

**Double16 equality and sorting.** Implement `==` with UInt16 word
tests. Treat the two zero signs as equal for numeric equality, keep
NaN unordered, and ignore the low word of the same infinity. For
`isequal` and sort, transform each half word to an unsigned monotone
key. Canonicalize NaN high words at the end, retain the high zero sign,
canonicalize a zero low word, and ignore the low word of a nonfinite
head. Concatenate the two keys. The measured `isequal` uses a single
key comparison. For dense default sorting, decorate once with
`(key, original index)`, sort the integers, and gather the original
values. The index preserves stable ordering for equal keys, including
NaN payloads. The key comparator alone made sorting slower. Limit the
specialization to the supported contiguous vector and default order,
and leave custom orders, partial sorts, and arbitrary arrays on Base's
paths.

**Mixed less-than.** In [`compare.jl`](../src/contract/compare.jl),
keep the exact residual comparison `lo < y - hi` in the wider word
type. Select the ordinary result or the direct high-word comparison for
nonfinite heads with `ifelse` to let the loop vectorize. The
Double16, Double32, and Double64 rows recovered most or all of the
original time. Converting a Double64 pair to one Float64 first loses a
remote low word and can change the result.

**Same-width less-than and total order.** Test the heads first and
select the low-word comparison on an equal finite head. The measured
vector form improved `<` at both widths and still preserves the
numeric treatment of signed zeros. Total order also needs NaNs last
and negative zero before positive zero. For Double32, compare the
heads with `!isnan(a) & !(b <= a)` and merge in the equal-head case
without branching. The negated comparison covers both `a < b` and
an unordered right head when the left head is numeric. For Double64,
test head equality first. On a tie, compare the low words only for
finite heads and order the two high zero signs. Otherwise use the same
negated comparison. These versions agreed with the existing method
for NaNs, infinities, signed zeros, equal-head low-word ties, and all
benchmark inputs. Measure sorting separately before changing its
comparator. A packed UInt64 key for Double32 and a separate admission
scan both cost more than the current comparison pass.

**Abs.** In [`reflection.jl`](../src/core/reflection.jl), compute a
sign mask from the high word. Clear or toggle signs through an XOR,
with the mask removed for a NaN high word and for a zero or NaN low
word. Integer masks distinguish stored subnormals from zero in flush
mode. This reproduces the high-NaN payload and low-zero sign behavior
of the current method and allows LLVM to vectorize the entire loop.
The UInt16 form also avoids promoting the half comparisons.

## 4. Constructing pairs, promotion, and fused arithmetic

**Two-word construction.** For Double16, order the two words by
magnitude and use the existing ordered Fast2Sum transform. It saves
three floating-point operations relative to the checked general
TwoSum. Keep constructor policy for signed zeros, NaNs, and overflow;
the finite result of the sum is the condition under which the
transform is exact. On Double32, the ordered sum, an exponent test
for normalized inputs, and an early return when the sum equals a
finite high word all produced little improvement in the full
construction-and-reduction workload. The benchmark rebuilds pairs
from normalized inputs and sums the resulting pairs, so the timings
include the cost of the reduction.
Where a caller already holds a canonical pair and constructs it again
from `HILO(x)`, keep `x` directly. If raw word provenance is unavailable,
the public constructor still needs normalization. An admitted private
constructor can reuse the existing `unsafe_double` only where a
caller has already proved the invariant.

**Double32 plus Float64.** Preserve the Double64 result. Widen both
stored Float32 words and normalize them with the ordered transform,
then use the Double64 pair-plus-word addition. For cases where the sum
of the input words is exactly representable in Float64, a specialized
route may replace widening with that one word and use an error-free
sum with the other Float64 operand. Test the recovered low word before
taking this route. The scratch combination of the vector-friendly
widening and ordered normalization recovered the sampled mixed
addition without restoring 1.12.0's narrower result type.

**Double16 and Double32 FMA.** In
[`fma.jl`](../src/arith/fma.jl), the common positive path can run the
existing `_fma_pair` schedule with unchecked error-free transforms if
the head product is normal, the product and addend leave exponent
headroom, and their signs rule out leading cancellation. Form the
head product once and reuse it for its FMA residual. Send deep
cancellation, overflow, subnormal products, signed zeros, and
nonfinite inputs through the existing checked path. The scratch
guard was restricted to positive heads, which covers this benchmark.
A production admission test can also accept same-sign negative
products and addends after checking the corresponding headroom. Keep
the public host entry point separate from the device FMA.

**Double16 add, multiply, divide, and hypot.** Combine the finite
half words exactly in Float64. In the tested ordinary range, add
exactly, or use a machine product, quotient, or
`sqrt(fma(a,a,b*b))`, then round the result into the half pair once.
The 53-bit intermediate leaves margin over the 22-bit target.
Check the admitted exponents so output and intermediates stay away
from range boundaries. Use existing total operations for extreme
ratios, signed zeros, and special values. Addition is exact before
narrowing for finite half pairs. For multiplication, division, and
hypot qualify the forward error against MPFR, including outputs close
to a rounding boundary. Apply the mixed Float16 hypotenuse dispatch
described in the golden corpus review. Double32 hypot can use the same machine
hypotenuse when both input sums are exact in Float64, using the
existing exact-combination check and pair split. Cold paths retain
the current scaled hypotenuse.

## 5. Guarded CPU broadcasts and reciprocal

The direct benchmark is an in-place broadcast into a dense vector.
Current scalar methods in [`totals.jl`](../src/arith/totals.jl)
check range, specials, or signed zero per element. For a supported,
alias-safe broadcast form, check an entire block with simple SIMD
predicates, then write the block with the existing checked-range
arithmetic core inside a straight loop. Use ordinary Julia broadcast
for failed blocks, nontrivial aliasing, and generic fused expressions
until equivalent semantics are implemented. The scratch prototypes
checked a full vector. In production, blocks keep the cost of an
exceptional element local and support tail slices. Reuse the route
checks and block driver already used by `simdmap!`. The Double32
square-root route already has both pieces. Reusing that route for a
plain broadcast would extend the existing path to the benchmark's
entry point. [Batch driver](../src/batch/simdmap.jl) · [Double32 batch routes](../src/batch/double32.jl)

- **Floor, Double32 and Double64.** For a finite head with magnitude
  below 128, compute `floor(hi)` once. Subtract one only when the
  head is integral and the low word is strictly negative. Use raw
  low-word bits to distinguish a negative subnormal from negative
  zero. Preserve the sign of an exact zero. Use full-range floor for
  large integer heads where an integer result can occupy two words.
  Retain scalar floor's current hot path where it is faster.
- **Square root, Double32.** Use `_sqrt_normalized` for admitted
  positive heads and keep the same host root intrinsic and residual
  correction. Reuse the domain checks for negative inputs and scaled
  square root below the normal bound.
- **Divide, Double32 and Double64.** On bounded nonzero heads use
  `div_pair_core`; its unscaled intermediates and the quotient
  head fit the admitted range. Keep `div_g` and its Float32
  flush-mode handling for the rest. The direct block probes matched
  both output words for every benchmark input.
- **Multiply, Double64.** Keep the canonical magnitude ordering used
  by `_ordered_mul_words` and by downstream bit-identity checks.
  Implement the equal-magnitude tie rule with masks *inside the
  admitted vector loop*. Applying that rewrite to the general
  scalar method alone made the broadcast slower.
- **Reciprocal, Double32 and Double64.** Use `unsafe_inv_core` in
  blocks with bounded nonzero heads. Keep the total division fallback
  for zero, overflow, underflow, and nonfinite inputs. For individual
  Double32 reciprocals with an exactly representable Float64 input,
  one hardware reciprocal and the existing result split also
  improved the reduction benchmark. A remote low word takes the
  current pair path.

## 6. Elementary routes for Double16 and Double32

**Double16 transcendental functions.** For the ordinary input ranges
used by `sin`, `cos`, `tan`, `exp10`, `log`, `log2`,
`log10`, and `log1p`, combine the two half words exactly into a
Float64, run the corresponding machine function, and narrow once.
Use the broader Double64 pair route at special values, domain
boundaries, and outside the certified normal range. The probes used
`2^-10 ≤ |x.hi| ≤ 4` for trigonometric functions,
`1/16 ≤ x.hi ≤ 32` for logarithms,
`2^-10 ≤ |x.hi| ≤ 1/2` for `log1p`, and `[-3,3]` for `exp10`.
Apply operation-specific boundary tests, including cancellation
near one in the logarithms and poles in tangent. Preserve the
explicit signed-zero policy and check input admissibility from both
words. The Float64 calculation has roughly 31 bits in reserve over
the nominal half-pair precision.

**Double16 square root.** Where the two words sum exactly to one
Float32 and the value is in a moderate positive range, use a Float32
square root. Split it into half words and normalize that result with
a Float32 sum and error recovery. Using Float64 and the generic
constructor inside the broadcast failed to improve this case. The
Float32 split measured a gain in both the reduction and the guarded
vector loop. Keep the existing domain exception and scaled
subnormal path. Check exact halfway cases and round-trip normalization
of the stored half words.

**Double32 sine, cosine, and log10.** Adapt the existing
[`_double32_exact`](../src/elementary/double32.jl) then split pattern.
Prove that widening keeps the entire input by recovering the low word
after the Float64 addition. Use widening that preserves subnormal words
when denormals-are-zero mode is active, or exclude those words from
the fast path. Stay in a certified region.
The probes admitted `2^-10 ≤ |x.hi| ≤ 4` for sine and cosine and
`1/16 ≤ x.hi ≤ 32` for log10. Apply the Float64 library function
once. Use the widened pair or native two-word logarithm for a
distant low word or any range or rounding-sensitive case where the
error budget has not been verified. The three-seed oracle probe
found errors below 0.13 working units in the sampled routes, where a
unit is `max(abs(reference) * 2^-46, 2^-150)`.
Before shipping, record the new route bounds and test wide
argument reduction and neighborhoods of roots. Include the complex
consumers and apply the tangent guard described in the golden corpus review.

## 7. Matrix products, exponential, LU, and solves

**Double16 and Double32 matrix multiplication.** Widen each input
pair exactly to Double64. Reuse the packed two-plane multiplication
in [`matmul.jl`](../src/linalg/matmul.jl) and round each result
once to the requested narrow pair type. A guard must establish
finite normalized operands, exponent headroom for products and
partial sums, and supported destination and scaling semantics.
Reuse the existing scalar path when the guard fails. Size the
crossover so a tiny matrix can avoid packing overhead. The
prototype checked matrix residuals with BigFloat and took about
10.5 µs for the Double16 case and 5.0 µs for the Double32 case.

**Double32 and Double64 matrix-vector product.** The dense GEMM
packing threshold makes a one-column product use a scalar path.
Initialize an accumulator plane for each word, traverse contiguous
columns of the input matrix, broadcast one vector operand across
the rows in that column, and use the existing fused two-word
accumulation step. For Double32, widen each stored word directly
inside the SIMD loop and narrow the result pairs at the end.
Packing full temporary matrix planes for the Double32 matrix-vector
workload cost more than the original. Use an admitted
finite-range path and preserve `mul!` aliasing and scale
semantics in the fallback.

**Double16 and Double32 matrix exponential.** Widen once and run
the existing polynomial and scaling-and-squaring evaluation in
Double64. Reuse the wider matrix multiplication throughout and
narrow only the final matrix. Avoid deciding the polynomial degree
from the output type alone. A later degree reduction must bound the
tail at the scaled norm and account for squaring amplification.
Retain the existing handling of diagonal structure, nonfinite
inputs, and exceptional scaling. The measured wider evaluation
agreed with a 70-term BigFloat reference and reduced both
8×8 workloads substantially.

**Double32 and Double64 LU and backslash.** Keep row-maximum
partial pivoting. Split a small dense matrix into word planes,
choose pivots by high-word magnitude and settle ties with the
sign-adjusted low word, and scale the column by one pair reciprocal.
Vectorize the rank-one update as an ordered word-pair product then
pair subtraction down each contiguous column. Preserve the
packed `LU` representation and pivot vector, and reuse the
existing triangular solve. In production, monitor the pivot and
update envelope at each step, since element growth can escape an
initial range bound. Fall back to the generic implementation on a
singular pivot, nonfinite values, an unsupported pivot strategy,
or a failed guard. Fill out the checked `lu!` and `allowsingular`
behavior before public dispatch. The scratch prototype preserved
the pivot vector and passed high-precision factorization and
solve residual checks for four seeds at both widths. Widening
Double32 LU to Double64 and back took longer than the current
implementation. The panel update avoids that cost.

## Workload inventory

Times are in microseconds per workload. Arithmetic, scalar reductions,
and broadcasts use 1,024 elements. BigFloat and string conversion use
64 elements. The Float64 conversions use 1,024. Matrix dimensions
are in the names. The two original columns and their ratio come from
the original benchmark. Each probe column compares a new 2.0.0
measurement with its alternate in the same fixture. A small probe
improvement may leave some of the original slowdown in place.

| Type | Group | Operation | 1.12.0 | 2.0.0 | Ratio | Probe current → alternate | Implementation |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| Double16 | arithmetic | `/` | 76.058 | 85.590 | 1.125× | 85.633 → 68.863 | [Float64 operation, split once](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | arithmetic | `fma` | 116.915 | 129.874 | 1.111× | 129.927 → 105.056 | [Guarded FMA core](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | arithmetic | `from words` | 37.478 | 48.173 | 1.285× | 48.183 → 40.832 | [Ordered Fast2Sum](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | arithmetic | `hypot` | 201.420 | 222.722 | 1.106× | 222.732 → 71.003 | [Float64 operation, split once](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | binary broadcast | `*` | 24.702 | 29.660 | 1.201× | 29.681 → 27.180 | [Float64 operation, split once](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | binary broadcast | `+` | 36.754 | 41.050 | 1.117× | 41.288 → 26.481 | [Float64 operation, split once](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | binary broadcast | `hypot` | 164.340 | 181.545 | 1.105× | 181.562 → 34.568 | [Float64 operation, split once](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double16 | broadcast | `abs` | 1.022 | 1.905 | 1.865× | 1.908 → 0.100 | [Integer sign mask](#3-comparisons-sorting-and-abs) |
| Double16 | broadcast | `cos` | 91.346 | 113.170 | 1.239× | 112.747 → 23.437 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `exp10` | 72.280 | 92.031 | 1.273× | 92.626 → 26.162 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `log` | 62.355 | 71.481 | 1.146× | 71.555 → 36.414 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `log10` | 62.970 | 85.068 | 1.351× | 85.012 → 37.670 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `log1p` | 70.479 | 91.505 | 1.298× | 91.389 → 30.376 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `log2` | 59.896 | 71.147 | 1.188× | 71.047 → 37.292 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `sin` | 89.298 | 111.052 | 1.244× | 112.204 → 23.217 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `sqrt` | 24.862 | 33.356 | 1.342× | 33.351 → 26.844 | [Float32 root and half split](#6-elementary-routes-for-double16-and-double32) |
| Double16 | broadcast | `tan` | 110.192 | 124.401 | 1.129× | 125.273 → 31.549 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | compare | `==` | 0.716 | 3.321 | 4.636× | 3.320 → 0.352 | [Half-word integer comparison](#3-comparisons-sorting-and-abs) |
| Double16 | compare | `isequal` | 1.855 | 4.201 | 2.264× | 4.199 → 0.625 | [Half-word integer comparison](#3-comparisons-sorting-and-abs) |
| Double16 | compare | `sort` | 9.832 | 17.760 | 1.806× | 17.641 → 10.775 | [Precompute stable sort keys](#3-comparisons-sorting-and-abs) |
| Double16 | compare | `x < Float64` | 3.022 | 6.074 | 2.010× | 6.072 → 3.009 | [Masked residual comparison](#3-comparisons-sorting-and-abs) |
| Double16 | matrix | `A * B, 16` | 314.097 | 375.899 | 1.197× | 376.121 → 10.492 | [Widen into packed GEMM](#7-matrix-products-exponential-lu-and-solves) |
| Double16 | matrix | `exp(A), 8` | 638.985 | 779.763 | 1.220× | 779.843 → 53.128 | [Widen the full evaluation](#7-matrix-products-exponential-lu-and-solves) |
| Double16 | scalar | `cos` | 116.712 | 130.989 | 1.122× | 130.657 → 59.831 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | scalar | `exp10` | 97.329 | 112.578 | 1.157× | 113.253 → 63.076 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | scalar | `log10` | 91.379 | 102.601 | 1.123× | 102.722 → 74.284 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | scalar | `sin` | 115.218 | 130.042 | 1.129× | 130.372 → 60.936 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double16 | scalar | `sqrt` | 60.312 | 68.210 | 1.131× | 68.216 → 48.298 | [Float32 root and half split](#6-elementary-routes-for-double16-and-double32) |
| Double16 | text | `BigFloat` | 2.854 | 3.294 | 1.154× | 3.367 → 2.542 | [Bound exact precision](#1-widening-to-float64-and-bigfloat) |
| Double16 | text | `Float64` | 0.362 | 1.133 | 3.130× | 1.133 → 0.801 | [Block widening](#1-widening-to-float64-and-bigfloat) |
| Double16 | text | `string` | 11.197 | 221.710 | 19.801× | 222.184 → 64.751 | [One verified decimal candidate](#2-round-trip-decimal-formatting) |
| Double32 | arithmetic | `fma` | 7.024 | 9.966 | 1.419× | 10.018 → 6.633 | [Guarded FMA core](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double32 | arithmetic | `from words` | 5.241 | 6.438 | 1.228× | 6.455 → 6.382 | [Few percent in probes](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double32 | arithmetic | `x + Float64` | 6.830 | 7.925 | 1.160× | 7.932 → 6.998 | [Exact widening, ordered sum](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double32 | binary broadcast | `/` | 1.825 | 2.430 | 1.332× | 2.443 → 0.564 | [Checked block, pair division](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double32 | binary broadcast | `hypot` | 14.900 | 16.949 | 1.138× | 15.878 → 5.338 | [Exact widening, machine hypot](#4-constructing-pairs-promotion-and-fused-arithmetic) |
| Double32 | broadcast | `abs` | 0.519 | 0.739 | 1.424× | 1.252 → 0.159 | [Integer sign mask](#3-comparisons-sorting-and-abs) |
| Double32 | broadcast | `cos` † | 72.525 | 81.728 | 1.127× | 81.513 → 11.338 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double32 | broadcast | `floor` | 0.545 | 0.797 | 1.464× | 0.807 → 0.280 | [Checked block, one word floor](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double32 | broadcast | `inv` | 3.426 | 3.900 | 1.138× | 3.903 → 0.584 | [Checked block, reciprocal core](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double32 | broadcast | `log10` | 36.052 | 43.341 | 1.202× | 43.331 → 9.842 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double32 | broadcast | `sin` | 72.107 | 80.686 | 1.119× | 80.892 → 11.312 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double32 | broadcast | `sqrt` | 1.080 | 1.267 | 1.174× | 1.272 → 0.395 | [Checked block, normalized root](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double32 | compare | `<` | 0.314 | 0.670 | 2.133× | 0.670 → 0.371 | [Masked low-word tie](#3-comparisons-sorting-and-abs) |
| Double32 | compare | `isless` | 0.314 | 0.502 | 1.599× | 0.503 → 0.446 | [Branch-free unordered test](#3-comparisons-sorting-and-abs) |
| Double32 | compare | `x < Float64` | 0.218 | 0.421 | 1.932× | 0.420 → 0.206 | [Masked residual comparison](#3-comparisons-sorting-and-abs) |
| Double32 | matrix | `A * B, 16` | 16.302 | 29.755 | 1.825× | 29.778 → 5.025 | [Widen into packed GEMM](#7-matrix-products-exponential-lu-and-solves) |
| Double32 | matrix | `A * v, 16` | 0.874 | 1.088 | 1.245× | 1.087 → 0.203 | [Column-wise pair accumulation](#7-matrix-products-exponential-lu-and-solves) |
| Double32 | matrix | `A \ v, 16` | 7.301 | 8.535 | 1.169× | 8.455 → 3.511 | [Vectorized LU panels](#7-matrix-products-exponential-lu-and-solves) |
| Double32 | matrix | `exp(A), 8` | 193.206 | 217.861 | 1.128× | 217.557 → 51.843 | [Widen the full evaluation](#7-matrix-products-exponential-lu-and-solves) |
| Double32 | matrix | `lu, 16` | 6.170 | 7.109 | 1.152× | 7.082 → 2.114 | [Vectorized LU panels](#7-matrix-products-exponential-lu-and-solves) |
| Double32 | scalar | `cos` | 75.539 | 84.709 | 1.121× | 85.082 → 14.626 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double32 | scalar | `inv` | 7.196 | 8.479 | 1.178× | 8.498 → 6.676 | [Exact widening, machine reciprocal](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double32 | scalar | `log10` | 45.116 | 53.165 | 1.178× | 53.237 → 13.706 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double32 | scalar | `sin` | 75.143 | 83.777 | 1.115× | 84.106 → 14.636 | [Guarded Float64 elementary route](#6-elementary-routes-for-double16-and-double32) |
| Double32 | text | `BigFloat` | 2.579 | 3.345 | 1.297× | 3.430 → 1.013 | [Bound exact precision](#1-widening-to-float64-and-bigfloat) |
| Double32 | text | `Float64` | 0.116 | 3.193 | 27.510× | 3.137 → 0.197 | [Block widening](#1-widening-to-float64-and-bigfloat) |
| Double32 | text | `string` | 10.579 | 235.115 | 22.225× | 233.876 → 68.471 | [One verified decimal candidate](#2-round-trip-decimal-formatting) |
| Double64 | binary broadcast | `*` | 1.632 | 2.423 | 1.484× | 2.521 → 1.300 | [Masked product ordering](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double64 | binary broadcast | `/` | 2.043 | 2.668 | 1.306× | 2.666 → 1.162 | [Checked block, pair division](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double64 | broadcast | `abs` | 0.439 | 0.738 | 1.681× | 0.743 → 0.368 | [Integer sign mask](#3-comparisons-sorting-and-abs) |
| Double64 | broadcast | `floor` | 0.460 | 1.297 | 2.821× | 1.295 → 0.521 | [Checked block, one word floor](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double64 | broadcast | `inv` | 3.573 | 4.875 | 1.364× | 5.049 → 1.174 | [Checked block, reciprocal core](#5-guarded-cpu-broadcasts-and-reciprocal) |
| Double64 | compare | `<` | 0.468 | 0.686 | 1.465× | 0.686 → 0.595 | [Masked low-word tie](#3-comparisons-sorting-and-abs) |
| Double64 | compare | `isless` | 0.468 | 0.865 | 1.847× | 0.865 → 0.758 | [Equal-head test first](#3-comparisons-sorting-and-abs) |
| Double64 | compare | `x < Float64` | 0.289 | 0.414 | 1.431× | 0.415 → 0.250 | [Masked residual comparison](#3-comparisons-sorting-and-abs) |
| Double64 | matrix | `A * v, 16` | 1.018 | 1.313 | 1.290× | 1.313 → 0.145 | [Column-wise pair accumulation](#7-matrix-products-exponential-lu-and-solves) |
| Double64 | matrix | `A \ v, 16` | 8.334 | 10.111 | 1.213× | 10.069 → 4.441 | [Vectorized LU panels](#7-matrix-products-exponential-lu-and-solves) |
| Double64 | matrix | `lu, 16` | 7.001 | 8.418 | 1.202× | 8.463 → 2.851 | [Vectorized LU panels](#7-matrix-products-exponential-lu-and-solves) |
| Double64 | text | `BigFloat` | 2.510 | 3.239 | 1.290× | 3.298 → 3.057 | [Bound exact precision](#1-widening-to-float64-and-bigfloat) |
| Double64 | text | `string` | 10.614 | 273.725 | 25.789× | 272.857 → 74.877 | [One verified decimal candidate](#2-round-trip-decimal-formatting) |

† The focused rerun put this workload below the 1.10× cutoff.

## Implemented CPU paths

The integrated rerun on Julia 1.12.7 used the same input digests,
performance core, and thread settings as the focused baseline. Of
the 71 rows, 66 saved at least 5% relative to the unmodified 2.0.0
candidate and 53 matched or beat the focused 1.12.0 baseline.
Double32 construction from words, Double32 broadcast `inv`, Double32
`isless`, Double64 `<`, and Double64 BigFloat conversion moved by less
than 5%. The scalar Double32 reciprocal was about 17% faster.

The regenerated corpus changes 39 subjects. It includes the 35
arithmetic and elementary subjects reviewed above, the Double32
matrix exponential at size eight, and the three decimal formatting
subjects. The round-trip conversion subjects kept their previous
checksums. The GPUDouble32 carrier still checks the original word
kernels for reciprocal and hypotenuse independently of the widened
host routes.

| Workload | Before (µs) | Implemented (µs) |
| --- | ---: | ---: |
| Double16 matrix product, 16×16 | 375.855 | 11.366 |
| Double16 matrix exponential, 8×8 | 779.826 | 53.677 |
| Double32 matrix product, 16×16 | 29.732 | 5.976 |
| Double32 LU, 16×16 | 7.103 | 2.843 |
| Double64 solve, 16×16 | 10.111 | 5.284 |
| Double32 Float64 broadcast, 1,024 values | 3.139 | 0.194 |
| Double32 string conversion, 64 values | 234.860 | 149.158 |
| Double32 mixed Float64 addition, 1,024 values | 7.932 | 6.760 |

The decimal route verifies a single candidate before using the existing
renderer. The exact decimal-interval printer in section 2 remains a
separate design. The allocating dense matrix products use guarded
packing. Explicit `mul!` calls with scaling continue to use the
existing methods. The in-place LU path stages its word planes
before committing successful factors and falls back through the
version's LinearAlgebra implementation if admission fails.

The golden corpus, conformance tests, and route checks passed on
Julia 1.10.14 and 1.12.7. The remainder of the suite passed on both
versions with KernelAbstractions 0.9.48's CPU backend. The POCL probe
in KernelAbstractions 0.10.9 returned `CLError(30)` in this environment.
The same error reproduced on the clean baseline.
