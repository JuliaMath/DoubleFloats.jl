# Checkpoint

Progress record for the 2.0 transformation. The plan is `apothic.md`; the
design is `apothecary.md`; what the source still lacks is in
`apoth_remains.md` (an audit of 2026-11-26, now largely overtaken); the
working sequence of steps is `apoth_completing.md`; **what to do next,
task by task, is `nextpoints.md`**;
`Double32` on devices with only 32-bit floats is in `gpu32_meld.md`, which
melds `apothic_gpu32.md`, `gpu32.md`, and `gpu32_gpt.md`.
Updated at the end of each work item.

## State

- Date: 2026-12-02
- Branches: `stage0` (draft pull request #328 against `main`, all checks
  green) and `stage1` (draft pull request #329), stacked on it
- `main`: 1.13.3 (pull request #327 merged as `9c61406a`)
- `release-1.13`: `b186e440`, the 1.13.3 baseline
- Registration of 1.13.3: JuliaRegistries/General#177768 is open and
  blocked. AutoMerge objects that 1.13.3 skips 1.13.0. It merges if the
  package author comments `[merge approved]` there.

## Stage 0 — ground

| Item | Status | Commits | Evidence |
|:--|:--|:--|:--|
| W0.1 Branches, version, compat | done | `21ea3bcd` | Suite passes from a fresh resolve on Julia 1.13.3; lowest admitted dependency versions load |
| W0.2 CI matrix | done | `88ba4035`, `9ec52ac5` | Nine test jobs pass on #328: Julia 1.12, current, pre-release on Linux, macOS (ARM), Windows |
| W0.3 Test layout and support | done | `4f7ae0d5`, `cb13130f`, `327f5cb3` | Same 140 test sets with the same counts as before, plus `test support` |
| W0.4 Golden corpus | done | `0ea66d94`, `067ffaa4`, `cb79391c` | 483 subjects recorded from `release-1.13`. CI: identical on Linux, macOS ARM, Windows with Julia 1.12.0, 1.13.4, 1.14 beta (one subject removed, see findings) |
| W0.5 Benchmark suite | done | `acab47e4`, benchmark fix | 179 benchmarks; `release-1.13` against the working tree: every ratio between 0.95 and 1.05. CI job passes |
| W0.6 Line endings and formatting | done | `e01825b1`, `00d5f7bc`, `53da9379` | Corpus and suite unchanged; benchmark ratios 0.95 to 1.05 |
| W0.7 Source tree | done, with two splits deferred (below) | `66f38363` through `c3c90aef` (15 commits) | Corpus identical after every commit; suite passes; layering lint reports no upward use |
| W0.8 Sealed constructor | done | this commit range | Corpus identical; suite passes; benchmark ratios 0.98 to 1.06 against `release-1.13` |
| W0.9 Explicit imports | done; type loops deferred | `492b93fa`, `96beebb2` | Corpus identical; suite passes on Julia 1.12 and 1.13; four ExplicitImports checks pass; shadowed names unchanged; benchmark ratios 0.95 to 1.10 |
| W0.10 Contributor guide | done | this commit | `CONTRIBUTING.md` |

**Gate 0 holds.** On #328: nine test jobs (Julia 1.12.0, 1.13.4, 1.14 beta
on Linux, ARM macOS, Windows), docs, invalidations, and the benchmark
comparison all pass. The corpus is identical to 1.13.3 on all nine.

## Stage 1 — correctness

Conformance: all 392 properties hold. N-44 added nine properties and
closed their keys in `test/conformance/broken.txt`.

| Item | Status | Commits | Evidence |
|:--|:--|:--|:--|
| W1.1 Conformance suite | done | `86911e12` | 266 properties written; 112 did not hold |
| W1.3a Pair constructor normalizes | done | `9e2f00b4` | Nine properties now hold; corpus changed on four subjects, each explained; benchmarks 0.94 to 1.07 |
| modf (found on the way) | done | `4f6f1288` | Three properties now hold; corpus changed on `modf` only |
| W1.3c Nested-type methods; bound the struct (step 1) | done | `4db4dae7` drop, then the fix | Three keys gone (100 left); corpus unchanged; suite passes |
| W1.3b Exact construction from integers, rationals, `BigFloat` (step 2) | done | `b80189fd` add, `548fee62` fix, `ae957aee` drop, then the `normalize` rename | 13 keys gone (63 left); 11 new properties; corpus: `fromint`, sign of zero through widening, normalized narrowing, `+0` low words; tuple and two-integer forms removed (D18, D19); `normalize` is `_unit_pair` with an alias (D17); suite passes. `Double64(::Int)` costs 1.0 ns, was 0.28 |
| W1.2a Comparison on one type (step 4, done before step 2) | done | `d8c048cd` fix, then the drop of tuple comparisons | 28 keys gone (76 left, with 4 added for step 2); corpus changed on comparison subjects only; suite passes |
| Conversion between widths (step 3) | done | add, then this fix | Four keys added and gone (63 left); `_round_to` and the narrowing constructor; corpus: 50 `Double32` subjects, every one computed in `Double64` or a conversion, none for `Double16` or `Double64`; suite passes; `Double32` elementary error 0.131 to 0.125 |
| W1.4a `decompose`, `Rational` (step 5) | done | this commit | Six keys gone (57 left); new `contract/decompose.jl`; corpus unchanged; suite passes |
| W1.4b `hash` (step 7) | done | this commit | Twelve keys gone (39 left; three went with step 2); new `contract/hash.jl`; fast arm 1.2 ns, slow arm 120 ns; corpus unchanged |
| W1.2b Exact mixed comparison (step 6) | done | this commit | Six keys gone (51 left); nine properties added and holding; `Double32 == Double64` works; ambiguities 12 to 5; corpus unchanged; `x < 0.5` costs 0.28 ns (1.13: 0.15 to 0.41); exact `BigFloat(x)` |
| W1.6a Integer conversion throws (step 9, with the host half of M5a) | done | this commit | Six keys gone (25 left); two properties added; no `BigFloat` on the path for integers of at most 64 bits; one parametric method each for `floor`, `ceil`, `trunc`, `round` to an integer type; corpus unchanged |
| W1.6b `rationalize` (step 10) | done by step 8 | `40b4c1a8` | The package defines no `rationalize`; `Base`'s method is right now that `floor` is. `rationalize(Double64(1)/3)` is `1//3` for the three types. No change of its own |
| W1.5 Parsing (step 11) | done | this commit | Seven keys gone (18 left); `io/parse.jl` rewritten, 105 lines to 45, no `setprecision`; one property was wrong for `Double32` and is corrected; one added; corpus unchanged |
| W1.8 Promotion (step 12, second half) | done | this commit | Five keys gone: **none left**. Four parametric rules replace 27; the three-operand mixed methods are gone; seven `Float64` literals in generic complex code, found by a tripwire on `Double32` with `Float64`, are word-typed; `atan` with an integer keeps the pair's type; corpus unchanged |
| W1.7c Macros, `csc`/`sec`, `DomainError` (step 14) | done | this commit | Four keys gone (14 left); one property added; 16 throw sites carry the value and a constant message; corpus unchanged |
| W1.7b `rand`, `randpm` (step 13) | done | this commit | Three keys gone (11 left); two properties added: on the grid, mean and variance within five standard errors over 100,000 draws; `randn`'s loop condition parsed as `s >= (1 | iszero(s))` and is corrected; corpus unchanged |
| W1.7a `isapprox` (step 12, first half) | done | this commit | Six keys gone (5 left, all promotion); the package's four methods deleted, `Base`'s applies (D20); one unit test relied on the silent `1e-32` absolute tolerance at `sinpi` of an integer and now states its tolerances |
| W1.9 Aqua, ambiguities, piracy | done | Gate 1 series | N-01 to N-06. Five ambiguities reduced to zero. Aqua and the ExplicitImports public-name checks pass. JET passes 101 concrete signatures per pair type |
| M0 `KernelAbstractions` weak; `test/gpu32/` environment | in part | uncommitted | Suite passes from a fresh resolve without it |
| M1 Device probe, survey file, P-F32 harness | done | Gate 1 series | CPU and RTX 5090 pass all runtime assertions. The offline CUDA survey classifies 173 signatures. The host corpus tripwire passes |
| M2 Error-free transformations with ranges; `two_sum_ord_` | done | this commit | Docstrings state the exact range of each core in both underflow modes; `test/eft32.jl` passes for `Float32`, `Float64`, `Float16`, and again in a child process with subnormals flushed; that run fails, as it should, when given the gradual ranges |
| M3 Exact oracle, special-value table, grid keys | done for arithmetic | this commit | `test/conformance/arith.jl`: `+ - * /` on a grid of special, top-binade, and threshold-crossing operands, judged by exact rationals; `floor`, `ceil`, `trunc`, `round`. 27 properties, 17 keyed broken (56 keys in all). The special-value table for elementary functions is written with M8 |
| Rounding on the exact pair (step 8; the rounding half of M4a) | done | this commit | New `arith/totals.jl`: `floor_w`, `ceil_w`, `trunc_w`, `round_w` and two tie rules, generic in the word type, no branch. 13 keys gone (43 left). Corpus: `floor`, `ceil`, `trunc`, `round`, and `mod`, `rem` with their mixed forms, all three types |
| M4a Total `+ * /` | done for two pairs | this commit | `add_w`, `mul_w`, `div_w` and guarded `add_g`, `mul_g`, `div_g` in `arith/totals.jl`; operators of all three types on the guarded forms. 12 keys gone (31 left). 200,000 random operands per operation and word type: 0 NaN, 0 wrong class, guarded equal to select-only in every bit. Corpus: 2,104 signs of zero, 2,680 non-finite forms, 685 NaN to a value, 29 class corrections, 1,142 last-bit changes, all of the last in division by lifted numerators. `Double64` chains 37 to 40% faster than 1.13 |
| M5a Integer conversion from the pair | host done with step 9 | | The device form, `Int32` from `Float32` words with no wider integer and no throw, is written with the carrier (M6) |

### Gate 1 continuation (2026-12-02)

- N-01 and N-02. The Base rational constructor signature and StaticArrays
  eigensolver dispatch accounted for the five ambiguities. All three
  `clamp` methods differ from Base on the conformance grid, so they keep
  their behavior in `contract/clamp.jl`. The interpolation test checks
  that the fourth point of the eleven-point range is exactly `Double64(3//10)`.
- N-03 to N-06. Replaced `Base.uinttype`, pinned the actual non-public
  names in the quality suite, removed two undefined exports, and made the
  raw-word FMA kernels internal. JET exposed defects in `ulp(::Type)` and
  the tuple form of `ldexps`. The concrete-signature suite avoids broad
  package-analysis reports that combine different word types, plus reports
  for unconstrained internal Printf buffer arguments. The core, contract,
  and arithmetic type loops are gone.
- N-07 and N-08. The KernelAbstractions CPU backend returns gradual
  underflow for operands and results and passes all nine Boolean checks.
  The offline SM 7.5 survey records 108 native, 26 using Float64, and 39
  compilation failures. The RTX 5090 likewise returns gradual underflow
  for operands and results and passes all nine Boolean checks. The
  narrower-pair corpus tripwire passes in a fresh process.
- N-09. All 36 gradual tests pass. The flushed run keys division residual
  error for small Float32 and Float64 numerators (25 and 15 inputs on the
  local CPU). Guarded and select-only results agree bit for bit. The word
  suite found directed ties with low words larger than one half and
  Float16 rounding past the overflow threshold. Both are corrected and
  the existing golden corpus is unchanged.
  The ARM macOS diagnostic also found Float16 division accuracy losses
  in the flushed child process. In the reported case, downscaling a
  top-binade numerator made the divisor's low word subnormal. This
  scaling case and a divisor tail that is subnormal on input are keyed
  when the backend flushes native Float16.
- N-44. The maintainer chose to preserve native CUDA compilation. The
  exact algorithm divides integers on the representable lattice. Float32
  and Float16 use nine and two UInt32 limbs respectively. Float64 uses
  UInt128 for compact operands and BigInt for a wide exponent span. The
  exact remainder is rounded within the strict magnitude bound. Special
  values follow the Float64 convention of Julia 1.13 on all supported
  versions. The nine new properties pass, and the 24 golden subjects
  changed are all `mod` and `rem` signatures. The CUDA survey adds native
  `divrem(Double32, Double32)` and `fldmod(Double32, Double32)`. The
  CUDA runtime returns identical words to the CPU on eight exact
  quotient and remainder cases.

N-10 found 57,526 differing inputs over 209 subjects against
`release-1.13`. The groups below partition those inputs. The
non-finite and zero-sign differences in complex operations and arithmetic
follow from the total word kernels and canonical non-finite forms.

| Subjects affected | Inputs | Cause |
|:--|--:|:--|
| Comparisons | 96 | Exact ordering, including NaN, zero signs, and infinities |
| Construction, conversion, and round trip | 57 | Exact integer conversion, narrowing, signed zero, and parsing |
| Rounding and `modf` | 5,728 | Round the exact pair and preserve the sign of zero |
| `mod` and `rem`, including mixed forms | 22,381 | Exact quotient and remainder |
| Arithmetic | 2,127 | Total operations and the lifted division paths |
| Double64 `acoth` | 569 | Word-over-pair division |
| Double64 complex functions | 2,334 | Zero signs (701), non-finite forms (1,442), and NaN to a value (191) |
| Other Double16 and Double32 functions | 24,234 | Normalized narrowing of wider results and inherited arithmetic changes, including 19,010 finite differences and 5,224 zero or non-finite differences |

N-11 measured 19 ratios above 1.2 in two rounds against `release-1.13`.
`NEWS.md` records the workloads and causes. A CPU tripwire on the
Double32 matrix-vector benchmark reached neither division nor mixed
Float64 multiplication. At size 16, substituting the former addition
lowered the median from 1,113 to 975 ns, substituting multiplication
lowered it to 1,032 ns, and both substitutions lowered it to 910 ns.
Double32 LU and solve were each 1.18× the 1.13.3 timing. Restoring the
former division reduced LU from 7.16 to 6.82 μs and solve from 8.51 to
8.48 μs.

Julia 1.13.3 passes the full suite. Julia 1.12.7 passes the host
suite, including all 392 conformance properties, with the CPU device
probe excluded because the local depot lacks its LLVM artifact for 1.12.

Gate 1's correctness and device checks pass. The published tag is
`2.0.0-alpha.1`. The stacked branch targets `stage0`.

## Stage 2 — text

- N-13 and N-14. The digit generator checks candidates against the parser
  and starts near the spacing of the low word. An exact terminating
  decimal bounds the output when the words are widely separated. A
  parser fix preserves the least subnormal as a remote low word. Decimal
  exchange preserves the sign of the value's zero and canonicalizes a
  negative-zero low word and NaN payloads. The six changed golden
  subjects are `string` and decimal round trip for each width.
- N-15 to N-17. Scalar `repr` uses the corresponding string macro, rank-one
  and rank-two displays use six significant digits in compact contexts,
  and `Printf` receives the exact value. Typed output writes both words.
  The manual examples build. There were no doctest blocks to regenerate.

Local digit-generation medians on Julia 1.13.3 were 27 ns for
`Double64(2)`, 4.4 μs for `Double64(1)/3`, 4.7 μs for
`Double64(1.0, 2.0^-200)`, and 20.3 μs for a largest finite high word
with the least subnormal low word. The local suites pass 404 conformance
properties. There are no keys in `test/conformance/broken.txt`.

Against `2.0.0-alpha.1`, the two-round benchmark found two ratios
above 1.2. Printing the 64-value text sample rose from 12.26 to
240.95 μs for Double32 and from 11.88 to 283.97 μs for Double64.
Double64 parsing fell from 76.39 to 26.23 μs. The longer print times
include the round-trip verification and decimal generation for both
words.

The hosted comparison against 1.13.3 passed with the approved per-workload
limits. Other workloads use the 1.3× limit. Documentation and all nine
platform jobs passed on `bfeb1a20`. The Linux Julia 1.12.0 job initially
failed the mixed-width `Double16` ordering property and passed on retry
at the same commit. All 404 properties also passed locally on Julia
1.12.0 with the CI version of JET. The RTX 5090 survey and runtime checks
passed.

**Gate 2 holds.** Published `2.0.0-alpha.2` at `bfeb1a20`.

## Stage 3 — contract

- N-18. Added route records, inlined unary and binary evaluation, and
  qualified `route` and `guarantee` queries. Existing batch kernels can
  supply a route's predicate and evaluator. The route tests discover
  declarations from `methods(routes)` and run the six properties on the
  toy scalar chain and batch fixture. Production route declarations start
  in later items.
- Focused verification on Julia 1.12.0 and 1.13.3 passed all 108 route
  assertions and both layering checks. The three-route scalar chain
  inlined without allocating. On Julia 1.13.3 the 256-input toy sweep had
  a median of 146 ns with each implementation, with zero allocations.
- N-19, multiplication. The LLVM lint identified single-use products in
  the guarded and unchecked multiplication and division kernels, in cube
  through multiplication, and in batched `hypot` through both kernels.
  Eight unchecked cores were renamed in a mechanical commit. Fusion of
  the multiplication cross terms cleared the multiplication and cube
  lint failures. Gradual and flushed multiplication tests passed. The
  CPU and RTX 5090 agreed on 4,950 Double32 results using the corpus NaN
  convention. The 256-pair core benchmark measured 1.03×, 0.95×, and
  0.95× the former time for Float16, Float32, and Float64 respectively.
  The focused corpus changed 104 arithmetic and dependent subjects.
- N-19 complete. The quotient correction uses one explicit `fma`, clearing
  the remaining failures in division and batched `hypot`. Both Horner
  overloads and reciprocal already passed the lint. All 32 P-CONTRACT
  checks pass on Julia 1.12.0 and 1.13.3, including the exact widened-half
  product used by Julia 1.12 to lower Float16 `fma`. The RTX 5090 and CPU
  agreed on 4,950 pairs per operation. The focused scalar-to-batch tests
  passed 1,088 assertions and the 256-pair division core ran at 1.01× the
  former time for all three widths. Division re-recorded 43 dependent
  corpus subjects. The two known flushed-division exceptions remain keyed
  for N-23.
- N-20 complete. Added word totals and guarded entry points for roots,
  reciprocal, square, cube, `hypot`, `fma`, exponent scaling, `frexp`, and
  integer powers. Reciprocal keeps its bounded kernel after division with
  numerator one took 623 ns against 260 ns for 256 bounded Double64 inputs.
  The scalar and batch square roots share normalization. The range grid
  passed 20,406 assertions on Julia 1.12.0 and 1.13.3, and the affected batch
  checks passed 1,088 assertions. The 15 affected CUDA signatures kept
  their status or improved. `cbrt(Double32)` is now native. Re-recorded 61
  changed subjects out of 259 arithmetic and dependent corpus subjects.
  In the focused 256-value sweep, `cbrt` was 2.0–8.0× faster. `frexp`
  took 1.9–4.1× as long, Double16 `sqrt` took 3.5× as long, and Double32
  `ldexp` took 2.1× as long. All measured paths remained allocation-free.
- N-21 complete. Registered scalar arithmetic guarantees and removed the
  unused tuple kernels. The live multiplication is Algorithm 11, and the
  `5u²` bound follows from Muller and Rideau's Theorem 2.7. The
  [arithmetic audit](../docs/reports/arithmetic.md) records the schedule, proof
  conditions, and sampled maxima, including the wider FMA ceilings.
  The route suite passed 420,465 focused checks on Julia 1.12.0 and 1.13.3.
  All 48 direct arithmetic corpus subjects matched. The focused Double64
  division route and guarantee queries measured 7.6 ns and 1.1 μs.
- N-22 complete. `floatmin_full` provides both gradual and flushed floors
  for the three widths, and precision reflection lives together. The
  route fixtures apply the absolute lattice tolerance below the gradual
  floor. The focused reflection checks passed on Julia 1.12.0 and
  1.13.3, and the flushed multiplication and division checks preserved
  the two known division exceptions. A dynamic-mode Double32 lookup took
  1.8 ns with zero allocations.
- N-23 arithmetic carrier complete. `GPUDouble32` uses two Float32 words,
  supports the arithmetic word layer and saturating integer conversions,
  and has typed text, hashing, and arithmetic route guarantees. The
  larger lift cleared the Float32 flushed-division exception. The
  Float64 exception remains. The host passed 7,694 carrier assertions and
  140,163 focused route properties. On the RTX 5090, 33 P-F32 signatures
  passed, along with 20 transport, broadcast, reduction, and arithmetic
  checks. A shared cube-root seed made the tested CPU and CUDA words
  agree and changed one Double32 corpus subject. The 64-step Horner sweep
  over 1,048,576 inputs took 90.2 μs with the carrier and 90.4 μs with raw
  word tuples. Elementary route coverage is in N-25 and later gates.
- N-24 complete. The generator certifies a Cody–Waite limit of 2,048 with
  six words of π/2 and a 576-bit Payne–Hanek table. The continued-fraction
  quadrant check and the signed floor-sum checks for all ten class cuts
  pass. The constants regenerate byte for byte and all 7,485 focused
  checks pass on Julia 1.12.0 and 1.13.3. A warm regeneration, including
  certificates and file output, took 6.0 ms.
- N-25, native exponentials and logarithms complete. The eight Float32
  methods select named routes and avoid host precision refinement. All
  80,078 checks passed in each underflow mode. The worst error was below
  1.48 units, against 2.2. All eight CUDA signatures passed P-F32 and
  matched host words on the device fixtures. The
  [native report](../docs/reports/native-explog.md) records per-operation errors
  and timings. The host family conversions continue in N-25.
- N-25, host exponential, logarithmic and power changes reverted at
  the maintainer's request. Their implementations are back to
  `9fce42b3`. The earlier native Float32 exponential and logarithmic
  kernels remain in use. All 52 focused corpus digests match.
- N-25, host hyperbolic functions. The six Double64 entry points use
  the [hyperbolic routes](../docs/reports/host-hyperbolic.md), including the
  Float128 overflow shoulder and the reciprocal limits. All 30
  focused corpus subjects retained their words. The focused suite
  passed 120,339 checks in each underflow mode on Julia 1.13.3 and
  in gradual mode on 1.12.0. The 18 benchmark sweeps across the
  three widths used no allocations and took 0.98 to 1.07 times
  their previous median times.
- The maintainer reset the elementary forward-error ceiling to 2.225
  working units. The focused host fast-path tests passed 6,344 checks.
  In each underflow mode the declared host hyperbolic routes passed
  120,339 checks and the native exponential and logarithmic suite
  passed 80,078. Its largest sampled error was 1.473718 units.
- N-25, host trigonometric declarations complete for Double64 `sin`,
  `cos`, `tan`, `cot`, and `sincos`, and for `sinpi` and `cospi`
  at all three widths. The circular sine and cosine paths reevaluate
  tiny residues with Float128 or MPFR. The wide paths preserve low
  words that do not fit in Float128. Cotangent checks the tangent
  before applying its pole convention. The π-scaled kernels reduce
  both words modulo two before multiplying by π, preserving tiny
  offsets and returning exact zeros at the roots.
- On Julia 1.13.3, 673,622 focused route property checks and 213,015
  entry point checks passed in each underflow mode. The independent
  BigFloat sweep peaked at 1.109569 working units in both modes,
  against 2.225. The sweep covered Taylor, circular, wide, and
  near-integer and half-integer inputs. The focused properties also
  covered adjacent quadrant residues and widely separated words.
  The checks use an absolute tolerance below the working-precision
  floor for each underflow mode.
  The finite scalar corpus inputs passed the accuracy checks at
  all three widths in each mode, with a peak of 1.017717 units
  outside the cotangent pole convention. The gradual golden run
  matched all 481 subjects after recording 20 changes in the
  corrected functions and their dependents.
- The 80 benchmark cases used 256 inputs per sweep and compared
  median times with `88c6d347`. Ordinary scalar and SIMD cases
  used zero allocations and ranged from 0.73 to 1.07 times baseline.
  For Double64 heads from `1e50` to `1e100` with low word `0.25`,
  MPFR fallback took
  2.10–2.56 μs per call for sine and cosine and 4.74 μs for
  `sincos` (4.8–5.9 times baseline). Cotangent took 2.77 μs
  per call (33 times baseline) on this band, where the previous
  pole test returned a spurious infinity.
- The full Julia 1.13.3 suite hit the baseline `BitInteger` public
  import check. With that name allowed in the test invocation and
  a writable POCL cache, the run recorded 1,856,782 passes and the
  baseline Double64 `floatmin2` failure.
- N-45 recheck on Julia 1.13.3. One million inputs in each of three
  bands per width and underflow mode put the largest observed
  `acoth` error at 2.220671 units on Double64 in both modes. The
  margin to 2.225 is 0.004329 units. The separate structured
  `1 + 2^-k` sweep exposed 52 Double64 overflows for
  `1023 <= k <= 1074` in gradual mode. The quotient
  `2 / (x - 1)` overflows despite a finite exact result.
- N-45 near-pole fix. For a Double64 head of ±1 and a stored
  subnormal offset, `acoth` decodes the offset at normal scale and
  evaluates the logarithm without the overflowing quotient. The
  regression covers both signs, the smallest offset and the normal
  boundary, exact poles, domain errors, and scalar/batch word agreement.
  A 100,000-case sweep in each underflow mode peaked at 0.760707
  working units. All 481 corpus subjects matched. Median scalar
  times for ordinary cases were 36–42 ns per input before and
  after the fix. The subnormal-offset cases took 52 ns per input
  with zero allocations.
- N-28 complete under the maintainer's Gate 3 ruling. The [RTX 5090
  report](../docs/reports/device/rtx5090-gate3.md) records all ten checks passing,
  gradual underflow, and captured LLVM IR free of Float64 or wider
  floating-point operations. The host oracle also avoids Float64, using
  exact rationals and MPFR. The release-candidate hardware criterion is
  tracked separately in the release plan.
- N-25, inverse, widened and complex families. The real inverse
  circular kernels use the half-angle identity near ±1. The inverse
  hyperbolic kernels decode subnormal offsets before they enter
  arithmetic. Double16 and Double32 widening and the Double32
  Float64 fast paths have records. The complex routes widen
  cancellation-prone computations and retain the original bounded
  batch rectangles. A 100,000-input sweep in each underflow mode put
  the ordinary Double64 complex `acos` and `acosh` window below 1.73
  working units. The real inverse and complex route properties passed
  at 2.225 in both modes.
- N-45's Double64 `acoth` pole, reciprocal-offset, and batch routes
  are declared. The batch route passed word comparison with the
  scalar method throughout the sampled band. The three-width
  2.220671-unit sweep and the 0.760707-unit subnormal sweep are
  recorded above.
- N-26, batch execution uses the registry. Block selection and
  lane repair live in `batch/blocks.jl`. The focused batch suite
  passed 506,771 checks in each underflow mode on Julia 1.13.3.
  All 481 corpus subjects matched after recording 20 inverse
  trigonometric and hyperbolic changes and affected complex subjects.
  The batch subjects retained their bits.
- N-27, the qualified surface includes `simdmap`, `simdmap!` and
  `isnormalized`. The allocating batch API infers the destination
  element type and uses the same kernels as the destination form.
- Gate 3 qualification. The full Julia 1.13.3 suite passes after
  correcting the `floatmin2` test oracle to use exact exponent
  arithmetic and listing the existing `Base.BitInteger` dependency.
  Documenter built the API reference with doctests and
  `checkdocs = :exports`. In 256-input sweeps, ordinary real inverse
  and batch paths were within 7% of the starting revision. The real
  endpoint `acos` path took 246 ns per input, compared with 213 ns.
  The corrected ordinary complex `acos` and `acosh` cases took
  0.89 and 0.93 μs per input, compared with 0.62 and 0.67 μs.
  The maintainer ruled to remove the twelve audited exports.
  Nine unused definitions were removed. `isnonzero`, `issquare`,
  and `matrixfunction` have internal callers and are private.
  The beta tag awaits a release commit.

## Audit of the source (2026-11-26)

No source change. Two documents were written.

- `apoth_remains.md`: every requirement of the two plans checked against
  `src/` on `stage1`, by running a probe where behaviour is observable and
  by search where it is not. It agrees with all 103 keys of
  `test/conformance/broken.txt`. Of the ledger rows that concern `src/`,
  F2 is done and F3, F4, F17 are partly done; nothing of Stages 2 to 4 is
  started.
- `apoth_completing.md`: forty steps from here to the release candidate,
  each with design, implementation sites, tests to write first, the
  predicted corpus change, and what a reviewer checks.

Found by the audit, in neither plan (rows N1 to N10 of
`apoth_completing.md` §3.2):

- `Float32(x::Double64)` rounds twice: `Float32(Double64(1 + 2^-24, 2^-80))`
  is `1.0` and should be `1.0000001`. Apothecary §4.2 says it is correct.
- `Double32(x::Double64)` and `Double16(x)` keep only the high word.
- `hi = F(x)`, `lo = F(x - hi)` (apothecary §3.3) is not always a
  normalized pair; the words must pass through the normalizing constructor.
- `Double32(1) == Double64(1)` is an ambiguity error.
- `_tan_wide` is an eighth `Float128` path in the core, with no work item.
- `normalize(x, y)` in the source scales two values to unit hypotenuse; the
  plans list `normalize` as if it normalized a pair.
- The "Algorithm 12, at most 5u²" comment heads commented-out code; the
  live `mul_fpdd_dd` is a different algorithm with no citation.
- `convert(DoubleFloat{T}, ::Tuple{T,T})` builds a value from client words
  without normalizing.
- 17 of 18 `DomainError` throws pass the message as the offending value.
- `Base.decompose` throws for all three types, not only `Double64`.

Prototypes run for the sequence, all against `BigFloat`: correct rounding
to a narrower float and the narrowing constructor (0 wrong of 200,000
each); `round` with ties to even (0 of 200,000); `<=` (0 of 289 pairs);
the `rand` grid from integer bits for `Float64` and `Float16`.

Order changed from `apothic.md`: the struct parameter is bounded and the
nested-type methods dropped (W1.3c) before exact construction (W1.3b), so
the steps after it do not have to work around those methods. Two steps
are new in Stage 1: conversion between widths, and `round`.

The ignored root `Manifest.toml` pins a GenericLinearAlgebra that does not
precompile on Julia 1.13.3; `julia --project=.` cannot load the package
until it is deleted or updated.

## Double32 on 32-bit devices (2026-11-26)

No source change by this work. `apothic_gpu32.md` holds the design and a
thirteen-step plan (G1 to G13) for `Double32` on GPUs that have no
`Float64`. Measured on one NVIDIA GPU with CUDA.jl, by searching the
compiled device code for `double`; nothing was run on Metal or any other
backend, and every statement about them is marked *confirm* there.

- Arithmetic, comparison, rounding, `sqrt`, reductions, and the matrix
  product compile to `Float32` only. No elementary function does: each
  reaches `Float64`, `Float128`, `BigFloat`, or MPFR.
- Native `Float32` kernels for `exp2`, `log2`, `sinh`, `tan`, `tanh`,
  `atan`, `log1p` are in the source and bypassed by the scalar path.
  Called directly they are within 2.2 units of `ε_D`; the `Float64` route
  is within 0.13.
- The operators are 13 to 21 times slower on the device than the
  branch-free kernels they wrap.
- CPU and device bits differ (`*` on 17% of inputs, `inv` on 29%): the
  device fuses `a*b + c`. With explicit `fma` 20,000 of 20,000 agree.
- `trunc`, `floor`, `ceil` are wrong when the high word is an integer of
  2^24 or more and the low word has a fraction.
- `*` returns NaN on overflow; `+` returns NaN for some finite sums in
  the top binade.
- The promotion ruling makes `x * 0.5` reach `Double64`; device code must
  write `0.5f0`.

Not run: trigonometric range reduction (a sketch only), the inverse
trigonometric, hyperbolic, and power designs, the top-binade fix for the
branch-free operators, and the effect of the rewrites on `Double64`.

Two further documents on the same question are in `docs/`, written
outside this work: `gpu32.md` and `gpu32_gpt.md`. Both propose a separate
type `GPUDouble32 <: MultipartFloat` with Metal as the first target;
`gpu32_gpt.md` reviews `apothic_gpu32.md`. `apothic_gpu32.md` keeps
`Double32 = DoubleFloat{Float32}` and adds no type. The three are not
reconciled.

`KernelAbstractions` was added to `[deps]` and `[compat]` and imported in
`src/DoubleFloats.jl`; nothing uses it yet. The package loads with it.
All three documents assume GPU packages stay optional, so a hard
dependency is a choice still to be made.

## The GPU documents melded (2026-11-26)

No source change. `gpu32_meld.md` supersedes `apothic_gpu32.md`,
`gpu32.md`, and `gpu32_gpt.md` for planning. It resolves the type
question: two carriers, `Double32` on the host and
`GPUDouble32 <: MultipartFloat` on the device, over one layer of word
kernels. Seven levels (machine model, word algebra, pair algebra,
reduced kernels, semantics, carriers, back ends), then fourteen steps M0
to M14.

Run for it, on the CPU and the RTX 5090:

- Total, select-only `+ * /` on words: 0 NaN and 0 wrong class in
  4,000,000 trials including the top binade; errors 0.50, 0.90, 1.27.
  This closes the two operator defects left as a sketch.
- `floor`, `ceil`, `trunc`, `round` on the exact pair: 0 wrong of
  400,000 each.
- Device bits equal CPU bits; a guarded schedule equals the select-only
  one bit for bit.
- On the device, select-only is 6 to 8 times today's operators and
  steady; guarded falls to 2.3 when lanes diverge. On the CPU, guarded
  is faster than today and select-only about 40% slower. So the carrier
  chooses the schedule.
- With flushing emulated by `set_zero_subnormals(true)`, full precision
  needs a result of at least `2^-78`, not `2^-102`.

Not run: Metal; every range reducer; the reduction certificates; the
exact integer oracle.

## Rulings D21 to D30 made (2026-11-27)

The maintainer accepted every recommendation of `gpu32_meld.md` §7.
Recorded as R9 in apothecary §2.

| Ruling | Outcome |
|:--|:--|
| D26 | Two carriers: `Double32` on the host, `GPUDouble32` on the device, over one word layer |
| D21 | Withdrawn: `Double32` keeps its routes, the `Float64` route included |
| D22 | That route is a declared route, scalar and batch |
| D23 | `GPUDouble32` is "native, `Float32` words only"; `Double32`'s wording is unchanged |
| D24 | `GPUDouble32` returns NaN for a domain error; `Double32` throws |
| D25 | Lattice bound below the floor; the floor is `2^-102` with gradual underflow, `2^-78` when flushing |
| D27 | Exact packing on the device deferred; the exact oracle is host test code |
| D28 | `KernelAbstractions` is a weak dependency |
| D29 | The arithmetic corrections reach `Double64` through the shared kernels |

Done with the rulings:

- `config`: `KernelAbstractions` moved from `[deps]` to `[weakdeps]` in
  `Project.toml` and its import removed from `src/DoubleFloats.jl`. The
  whole suite passes from a fresh resolve on Julia 1.13.3. The extension
  that uses it comes with step M1.
- apothecary: R9; rows D21 to D29 in §2.2; `floatmin_full` for a flushing
  device in §3.4; a new §3.5 on the device carrier; the contraction rule
  in §6.4; the extension in §8.2; `GPUDouble32` and `devicecheck` in the
  surface and the support table of §9; ledger rows G1 to G8; source
  practice for kernels in §8.4 (also in `CONTRIBUTING.md`).
- `apothic.md`: the tree, the test suites, the CI job, a new §4.8 on what
  the carrier requires of the structure, two risks.
- `apoth_completing.md`: changes 11 to 13; a new §4.1 placing M0 to M14
  in the forty steps; amendments to steps 8, 9, 14, 15, 22, 23, 24, 25,
  27, 39, 40.
- `gpu32_meld.md` §7 states the rulings as made, with what each rejected,
  and §7.1 lists what each set in motion.
- `apothic_gpu32.md`, `gpu32.md`, `gpu32_gpt.md` each carry a note that
  the meld supersedes them and which of their statements no longer hold.

**D30, ruled the same day: the device carrier gates 2.0.** The recording
above had assumed it would not; the maintainer ruled that it does.
Recorded as R10 and release criterion 9 in apothecary.

- Scope: every family gates (ruled 2026-11-27, after a first recording
  that deferred some). The device set is every real function `Double32`
  has, real powers included. Complex and special functions are outside
  it and have no `GPUDouble32` method.
- Stages: M0–M3, M4a, M5a at Gate 1; M4b, M5b, M6–M8, M13 at Gate 3;
  M9, M11, M12 at Gate 4; M10 and M14 at the release candidate. M4 and M5 were
  split so that corrections of wrong results land in the correctness
  stage and last-bit changes land with the arithmetic audit.
- Criterion 9 (d): qualify `GPUDouble32` on the candidate commit
  without using `Float64` in device code and commit the record. Gate 3
  requires an earlier Float32-only `devicecheck` run.
- Performance: four gating floors, each resting on a number measured on
  the CUDA control (the device arithmetic floor is 4 times the 1.13
  operators, ruled by the maintainer with 3 considered); the remaining budgets are measured and published,
  and a miss needs a ruling.
- `GPUDouble32` is exported.
- Criterion 9 (f), added in review: on the host the type meets the
  ordering, conversion, text, `hash`, and docstring criteria the other
  types meet.

D31, ruled the same day: `GPUDouble32` has an exported string macro,
`@gpu32_str`; `repr` of a scalar is `gpu32"…"`. Recorded as R11. It
lands with the type at M6; no source exists for it yet.

A review of all ten modified files followed. Corrected: a stale sentence
here; two spellings of the flushing form of `floatmin_full`; the claim
that complex functions on the carrier are a `MethodError` (`Base`'s
generic methods may run; they are unqualified, with no route); criterion
9 (b), which had required equal words from both carriers for functions
where `Double32` takes a different route; steps 9, 14, and 15, which the
rulings touched and the first pass had not amended; the flushed test run
made its own process, since the mode belongs to the thread. The
prototype scripts, until then temporary, are kept in
`benchmark/studies/gpu32/`; the adopted forms of `+` and `*` were rerun
together there and agree with the recorded results.

Files changed for D30: apothecary (R10, D30, §9, §11, ledger, §13),
`apothic.md` (stage tables, gates, CI job, §4.8, risks),
`apoth_completing.md` (§4.1 and steps 15, 27, 39, 40), `gpu32_meld.md`
(§5.2, §6, §7, §8).

## Findings so far

- Step 12. With promotion no longer narrowing, a `Float64` literal in
  code generic over the word type sends a `Double32` through `Double64`
  and back: slower, and different in the last bit. Text search for
  literals gives hundreds of candidates, nearly all harmless
  (comparisons, `Double64`-only methods). The reliable finder was a
  tripwire: methods for `Double32` and `Double16` with a wider float,
  defined in a scratch session, that record the calling line and run the
  whole corpus. Seven sites, all in `elementary/complex.jl`. The
  tripwire belongs in the test suite as the host form of P-F32; it sees
  only what the corpus exercises.
- `Base.atan(y::Real, x::Real)` promotes through `float`, so an integer
  second argument became a `Float64` and `atan(Double32, Int)` a
  `Double64`. The package now has that method itself. Other two-argument
  functions were checked through the corpus (`hypot`, `^`, `mod`, `rem`
  with integers are unchanged).

- A mistake of mine: the script that runs the suite returned success
  whatever the suite did, so one commit (the word-and-pair operators)
  was made with a failing unit test. The batch kernel of `acoth` repeats
  the scalar expression `2.0 / (x - 1)` step by step and must return the
  scalar's bits; the scalar division had changed and the kernel had not.
  Found on the next run, the kernel brought into line, the commit
  amended, and the script made to return the suite's status.
- So: a batch kernel that mirrors a scalar expression is a second copy of
  that expression. Any change to a scalar operation has to be checked
  against `test/unit/simd_elementary.jl`, which compares them bit for bit.

- Benchmarks against `release-1.13` after M4a (179 subjects). Faster:
  `Double64` and `Double32` arithmetic, `sum`, `dot`, `abs`, `sqrt`,
  `floor` as scalars, by 23 to 39%; `round` by 17 to 74%; matrix `exp`
  by 17%. Slower, each a stated cost of a correction: `<` and `isless`
  by 35 to 55%, `sort` by 19%; `Double32` functions computed in
  `Double64` (`log`, `log10`, `log1p`, `log2`, `asinh`, `atanh`, `cosh`,
  `sinh`, `tanh`) by 16 to 41%, the cost of exact widening and
  narrowing, 3 ns on a 20 ns function; `Double64` `floor` over an array
  1.9 times (1.05 ns against 0.55: the guarded form does not
  vectorize); `Double32` `A * v`, `lu`, `A \ v` at 16 by 18 to 27%, not
  yet examined. `BigFloat(x)` was 4.3 times slower through the scoped
  precision; it now adds at the current precision when that is exact,
  and is 39 ns.

- M4a, three corrections to `gpu32_meld.md` §3.2 made in the source:
  (1) Scaling for `+` and `*` is applied only where the high words alone
  overflow, not from `floatmax/8` up. The earlier rule scaled operands
  that needed none and lost a low word far below a large high word:
  `floatmax + 2^-1074` came back without its low word.
  (2) `div_w` scales numerator and divisor by the same power of two and
  does not scale the quotient back. Scaling the numerator alone
  overflowed the quotient for `Float16`, which has 29 binades.
  (3) The lift threshold is `floatmin * 2^(p+2)`, what `two_prod_` needs
  with gradual underflow, not `2^(2p+2)`. A flushing device needs the
  larger one; it is a parameter of the device carrier, not of the host.
- The guarded forms must keep the total form out of line. With it inlined
  a chain of `Double64` additions took 681 ns against 436 ns in 1.13;
  out of line, and with the unordered sum of the high words on the fast
  path, 264 ns. The unordered sum cannot give an ordinary wrong result:
  where it overflows inside, the result is NaN and the total form runs.
- Select-only rounding is slow on the host after an operation the
  compiler cannot vectorize: `floor(x / y)` took 9.6 ns against 2.7 ns in
  1.13. The host takes a guarded form, one rounding of the high word
  when it has a fraction: 3.7 ns. The device will take the select form.
- The operators that take a pair and one machine word were put on the
  whole range while doing step 12, which needed them: they run their
  short kernel and take the total form unless the result is ordinary.
  Twelve grid properties were added for them. A word times a pair and a
  word over a pair now use the two-pair forms: the short kernels
  (`mul_fpdd_dd`, `dvi_fpdd_dd`) returned pairs that were not normalized
  and lost the low word near `floatmax`. `1.5 / x` went from 10 ns to
  2.7 ns and from 0.50 to 0.29 units of error. `acoth(Double64)` changes
  in the last bit on 568 of 4,941 inputs (sampled maximum 1.95 units
  after, 1.78 before). Still to do in M5b: `sqrt`, `inv`, `fma`,
  `hypot`, `cbrt`.

- Step 8. The old `ceil` and `trunc` were wrong at zero: `ceil(0.0)` and
  `trunc(-0.0)` returned `1.0`, because a zero low word counted as a
  fraction. So `mod(0, y)` returned `y`. The old `floor` took a low word
  of `-0.0` for a negative fraction, which made `floor` of an exact
  integer one too small, and by accident corrected `mod` where the
  quotient had rounded up to that integer.
- `mod` and `rem` are `x - fld(x, y) * y`. Where `x / y` rounds to an
  integer the result is off by one multiple of `y`: 95 of 20,000 ordinary
  operands for `Double64` after step 8 (889 before). In neither plan.
  An exact remainder needs its own algorithm; candidate for a ledger row.
- `LinearAlgebra.floatmin2(Double32)` was the constant `2^-39`. Its
  defining formula gives `2^-40`; the constant had been taken from that
  formula when `trunc(-40.0)` returned `-39`. The `Double64` constant
  was `2^-458` for the same reason, where the formula gives `2^-459`.
  Both corrected with step 8.
- The `rationalize` keys for `Double64` and `Double16` went with step 8,
  ahead of step 10: `rationalize` is built on `floor`.

- The arithmetic grid of M3 found, beyond G-3, G-4, G-5, on all three
  types: (1) the sign of a zero result is lost: `-0.0 + -0.0`,
  `0.0 * -0.0`, and `-0.0 / 1.0` are `+0.0`; (2) division by a value just
  above `sqrt(floatmax)` of a numerator at `floatmax` returns `-Inf` for a
  finite positive quotient (`q * y` overflows inside the kernel);
  (3) division of a numerator near `floatmin` loses half the precision of
  a quotient well inside the range (the product's error term is
  subnormal). (2) and (3) mean `div_w` of `gpu32_meld.md` §3.2 must scale
  the numerator at both ends of the range; its prototype did not, and its
  tests did not reach those operands. `*` returns NaN on 139 of 1,024
  grid pairs for `Double64`.
- `test/support/reference.jl` `exactbig` adds two `BigFloat` values at
  the current precision, so it rounds a pair with a remote low word. The
  conformance suites use exact rationals and are not affected; the unit
  suites use it only on ordinary pairs. To be replaced by the package's
  own exact `BigFloat(x)`.

- Stage 1 work, 2026-11-27. Step 4 was done before step 2: exact
  construction stores a zero low word in every non-finite value, and the
  old `<=` read that word, so two NaN values became ordered. Fixing
  comparison first removed the interaction.
- The plans said `Double32(x::Double64)` kept "only the high word" and
  that its low word was zero. It kept the high `Float64` word, as a full
  `Double32` pair: 48 bits of a 53-bit value. Step 3 therefore improves
  the last bit, not the last 24. The measured `Double32` error was
  already 0.131 units and is now 0.125.
- Widening a pair lost the sign of zero (`two_sum(-0.0, 0.0)` is `+0.0`).
  Every `Double32` and `Double16` function computed in `Double64`
  therefore returned `+0.0` at `-0.0`, and `cot(-0.0)` returned `Inf`.
  Fixed with exact construction.
- A value just below the overflow threshold must convert to the largest
  finite pair. The remainder rounds up to half a unit of the largest
  word, and the normalizing constructor then, rightly for those two
  words, returns infinity. Conversions go through `_nearest_pair`, which
  takes the low word next below. This is the "plateau" of
  `gpu32_meld.md` §3.2, met first on the host.
- Branch-free `<` and `isless` are right and slow in a sort: a sort of 64
  values took 0.69 μs against 0.26 μs in 1.13. Deciding on the high
  words first gives 0.33 μs. Elementwise `<` costs 0.65 ns against 0.49.
  The device carrier will want the branch-free forms.
- Benchmarks after step 2 against `release-1.13`: seven ratios above 1.2,
  all comparison (`<`, `isless`, `sort`) before the change just above,
  and `Double32` `acosh`, `atanh` at 1.24 and 1.28, not yet explained.
- Dropping the tuple constructors found three internal users the search
  pattern missed, two through the corpus and one (`rem2pi`) only through
  a unit test. A call with a tuple held in a variable cannot be found by
  text search. JET at step 15 is the check that none remains.

- Versions 1.13.0 to 1.13.3 had never been pushed. They are now on `main`.
- Quadmath works on ARM macOS (the test suite passes there). That *confirm*
  item of apothecary §8.1 is closed for that platform.
- The test suite's override of `Base.isapprox` for IEEE floats was never
  reached by any test. Removed.
- The invalidations check fails on #328 with 158 against 156 on `main`,
  although the branch changes no source. Local measurement gives 157 for
  the branch and 159 for `main`. All counted invalidations come from
  dependencies. The check is unchanged; the cause of the ±2 is not found.
- Some source and test files have CRLF line endings. W0.6 settles one
  convention.
- The corpus is the same on x86_64 Linux, ARM macOS, and Windows for a
  given Julia version. Scalar results do not depend on the platform.
- Three things made the first corpus depend on the Julia version, all in
  the corpus code and none in the package: the printed form of `BigFloat`
  (`e-05` on 1.12, `e-5` on 1.13); `ldexp` on a subnormal `Float32`, which
  returns different values on Julia 1.12 and 1.13; and matrix products
  through LinearAlgebra's generic kernels (2x2 products differ on 1.12,
  matrix-vector products differ from 1.14). The corpus now avoids all three.
  Consequence: matrix-vector and 2x2 products of `Double32` are not
  bit-protected by the corpus; their unit tests remain.
- `string(Double32(hi, 0))` prints six digits and the same head with a
  nonzero low word prints 35. Display is Stage 2 work; noted here because
  the corpus exposed it.
- A 16x16 `Double32` matrix product takes 16 μs against 2.6 μs for
  `Double64`: `Double32` does not reach the compensated product kernel.
  Not in the plan; candidate for a later item.
- The benchmark baseline is not a stored file. Timings from another machine
  are not comparable, so `benchmark/compare.jl` runs both versions on the
  same machine and the CI job compares each pull request with
  `release-1.13`. `apothic.md` is updated to say so.
- Same-source noise on the local machine is about ±6%; the local threshold
  is 1.2 and the CI threshold 1.3.
- Julia 1.12 was installed locally (juliaup channel `1.12`) to diagnose
  the corpus.

- `sqrt` of a `ComplexDF64` is computed through `Float128`
  (`ComplexDF64ComplexF128`). On ARM macOS with Julia 1.12.0 its bits
  differ from every other platform and version in the matrix. This is a
  seventh `Float128` path in the core, not listed in apothecary F18, and
  direct evidence for R3: a result that depends on the platform's
  libquadmath cannot carry a bound. Removed from the corpus; to be added to
  the R3 list.
- With one evaluation per sample, sub-microsecond benchmarks showed ±25%
  on identical source. The comparison now calibrates evaluations.
  `tune!` was tried and took more than ten minutes.
- The formatter leaves a trailing `;` where two statements shared a line.
  To be cleaned by hand as files are touched in W0.7 and W0.9.

- W0.7 as done: every source file is in its layer directory; ten operation
  files became `arith/kernels.jl` and `arith/operators.jl`; the include
  list is in layer order. Deferred: splitting `elementary/explog.jl`,
  `elementary/trig.jl`, and `core/type.jl` into the smaller files of
  `apothic.md` §3.1. The first two are rewritten family by family in W3.4,
  and `core/type.jl` is rewritten in W0.8 and W1.3, so splitting them now
  would be done twice.
- The layering lint moved the route records below arithmetic. With the
  batch records in the batch layer, more than sixty uses in `arith/` and
  `elementary/` reached upward. Layers are now: eft, core, routes, arith,
  contract, constants, elementary, batch, io, random, linalg. `apothic.md`
  §2.1 is updated.
- `elementary/templated.jl` holds the `Double32` and `Double16` functions
  computed in `Double64`, not nested-type methods. It is kept, as
  `elementary/widened.jl`. The plan is corrected.
- `type/intraconstructors.jl` was never included by anything. Removed.
- `two_cbrt` sat with the error-free transformations but calls
  `DoubleFloat` arithmetic. Moved to `arith/operators.jl`.
- The plan's "prefix loading" check was vacuous: a package that loads has
  already loaded every prefix. `apothic.md` §2.2 now says so.

- W0.8: the struct already had two inner constructors, an untyped one that
  normalizes (`DoubleFloat(hi, lo)`) and a typed one that does not
  (`Double64(hi, lo)`). Both are now outer methods over `unsafe_double`.
- Eight of the 506 rewritten sites passed words of another type (`Float64`
  literals to a `Double32`), and three more passed integers; the old typed
  constructor converted each word. `unsafe_double` has a method that does
  the same, restricted to machine floats and integers.
- Not rewritten: constructions through a type variable (`T(hi, lo)`,
  `typeof(x)(hi, lo)`). They reach the public constructor and will be
  normalized after W1.3a. The corpus will show whether any of them mattered;
  the benchmarks will show the cost.
- A mistake of mine worth recording: I killed my own shell twice with
  `pkill -f` on a pattern that matched the command line.

- W0.9: 336 definitions qualified, the module file fell from 308 lines to
  about 200. Deferred: replacing `@eval` loops over the three types with
  parametric methods. Most of them are constructors and conversions that
  W1.3 rewrites.
- `csc` and `sec` are this package's own functions, not methods of
  `Base.csc` and `Base.sec`: the old import list did not name them. A
  caller's `csc(x)` reaches Base's generic method, not the package's. Kept
  as found (a `move` must not change it); to be made Base methods as a
  `fix` in Stage 1.
- `normalize` shadows `LinearAlgebra.normalize` in the same way.
- `ispositive` and `isnegative` are Base functions only from Julia 1.13.
  The conditional import stays, and their definitions stay unqualified.
- The package uses 33 names that are not public in their modules, among
  them `Base.decompose`, `Base._cpow`, `Base.lerpi`, `Base.rtoldefault`,
  `Base.mightalias`, `Base.uinttype`, `Base.MPFR.libmpfr`,
  `Printf.ini_dec`, `Printf.fix_dec`, and several LinearAlgebra types.
  Each is a way for a Julia release to break the package. Not checked in
  CI yet; to be reduced, then checked, in W1.9.

- The constructor as first designed was wrong. `two_sum(-0.0, 0.0)` is
  `0.0`, so normalizing with `two_sum` alone lost negative zero; the corpus
  changed on 125 subjects. The constructor now leaves the words as given
  when the low word is zero. `apothecary.md` §3.3 said "identity on a
  normalized pair (verified)"; it was not verified on signed zeros. It is
  corrected.
- Internal code passes a meaningless low word with a non-finite high word
  (`Double64(big(Inf))` built `(Inf, NaN)`). A constructor that summed the
  words turned `parse(Double64, "Inf")` into `NaN`. The rule is now the one
  D1 states for readers: a high word that is not finite is the value.
- Defects the conformance suite found that were in no earlier list:
  `round(Double64(2.5))` is 3, not 2 (ties do not go to even);
  `isapprox(x, y)` uses a default tolerance near `eps^(1/4)`, far looser
  than `sqrt(eps)`; `isapprox(NaN, NaN)` is `true`; `NaN <= NaN` is `true`;
  `modf` split a value just below an integer the wrong way (fixed);
  `parse(Double64, "1.000…0001")` with sixty zeros drops the low word when
  a failed parse earlier in the session has changed the global `BigFloat`
  precision.
- That last one made an existing unit test fail when the conformance suite
  ran before it: a bad parse lowered the global precision and
  `Int128(Double64(a))` then lost bits. Each conformance property now
  restores the precision. The defect itself is C4, due in W1.5.
- `Int128(Double64(n)) == n` fails for about 18% of random 128-bit
  integers that fit in 106 bits (F4, due in W1.3b).

## Open

Decisions that are the maintainer's:

1. Registration of 1.13.3. Either comment `[merge approved]` on
   JuliaRegistries/General#177768, or register the release as 1.13.0.
2. Merging #328 (`stage0`) into `main`, which makes `main` the 2.0
   development line (R5). Gate 0 holds.

3. (Closed 2026-11-27: D17 to D20 ruled as recommended, R12. `normalize`
   becomes internal `_unit_pair` with a deprecated alias; tuple `convert`
   and comparisons go, tuple constructors become internal `pack`;
   `DoubleFloat(::Integer, ::Integer)` goes; `isapprox` takes `Base`'s
   default tolerance. Steps 2 and 12 no longer wait.)

4. (Closed 2026-11-27: rulings D21 to D29 made.)
5. (Closed 2026-11-27: D30, it gates.)
6. (Closed 2026-11-27: D31, a string macro `@gpu32_str`.)
7. **Float32-only device qualification for the release candidate.** The
   RTX 5090 is eligible under criterion 9 (d) when the qualification
   device code meets P-F32. The Gate 3 probe passed there. The full
   release-candidate qualification is still open.

The `5u²` multiplication bound and Quadmath on ARM macOS are confirmed.
No-FMA corpus identity is open after the emulated Ivy Bridge run.
[Confirmation evidence](../docs/reports/release-readiness.md#confirmations)

Installed locally during this work: juliaup channels `1.10` and `1.12`.

## Gate 4 working checkpoint

- N-29 retired the 12 audited legacy exports. The nine unused
  definitions were deleted. Internal callers still use `isnonzero`,
  `issquare`, and `matrixfunction`.
- Negation preserves the sign change of a stored subnormal low word
  under both underflow modes. This also keeps the near-pole `acoth`
  result finite when the input is negated.
- N-30 added the replacement harness. N-31 qualified native host
  π-scaled methods in both underflow modes, changed seven corpus
  subjects, and accelerated the five host entry points. N-32 qualified
  and adopted native Double64 `asec` and `acot`; both corpus subjects
  changed. R3 retains the other Float128 paths.
- N-33 passed one million inputs per reduction band and underflow
  mode. N-34 passed the host MPFR sweeps for the π-scaled, inverse,
  hyperbolic, and reciprocal `GPUDouble32` methods. The offline CUDA
  survey compiled all 30 new signatures using Float32.
- N-35 added the bounded real-power route. It passed one million
  cases in each of seven input classes and underflow modes, with a
  maximum of 0.125 working units. The carrier compiles it without
  Float64 on the offline CUDA control.
- N-36 moved Schur-dependent matrix code and special functions into
  extensions. N-37 is inapplicable under R3. N-38 added dependency-free
  precompile declarations. N-39 qualified the compatibility warnings
  and moved the Unicode operators from exports to the qualified API.
- N-40 carries the explicit broadcast API under D8. The standalone
  carrier compilation audit passed all 77 checked signatures. On
  candidate `00bb1776`, all nine hosted test jobs, documentation and
  the host benchmark passed. The RTX 5090 control passed the device
  probe and real-power word comparison. Reciprocal circular and
  hyperbolic functions differed in the low word. CUDA fused
  multiply-add reached 0.97× release throughput against a 4× floor
  on both runs. Add met its word-kernel floor on the second run.
  [Closure checks](../docs/reports/gate4-closure.md)
- The local CUDA follow-up fixed reciprocal word identity and preserved
  the shared `Double32` FMA results. All 195 CUDA checks passed. FMA
  reached 5.65× and 5.72× release throughput, with both runs clearing
  the add, multiply, zero-lane and word-kernel floors.
  [Follow-up measurements](../docs/reports/gate4-closure.md#local-follow-up)

The full Julia 1.13.3 suite passed, including the golden corpus and
the POCL device probe with an isolated cache. All 179 shared host
benchmarks met their limits against 1.13.3. The independent flushed
route run passed 4,305,922 checks. Accuracy and timing data are in
[the Gate 4 report](../docs/reports/gate4-replacements.md).

## Next

Gate 4 closed on `d0c287ca`, tagged `2.0.0-beta.2`, with hosted CI and
the RTX 5090 qualification passing on that commit. All 179 host
benchmarks and 195 CUDA checks passed. CUDA FMA reached
5.57× the 1.13.3 throughput.
[Final Gate 4 results](../docs/reports/gate4-closure.md#final-gate-4-qualification)

The release candidate continues with [N-41](nextpoints.md#n-41-device-qualification-without-using-float64-m10).

The [release-readiness report](../docs/reports/release-readiness.md)
records the downstream test outcomes and the rulings checked on
`bbfe8988`. The upgrade guide and device manual passed Documenter.
The planning files now live in `planning/`. The conformance suite
will stay in this repository for 2.0. D13, D22, the software-FMA
corpus comparison, and final device qualification remain open. The
downstream run also found a near-zero `BigFloat` conversion regression
and Double64 real-harmonic bit differences in SphericalFunctions.

Previous state on 2026-11-27, branch `stage1`:

- Done: steps 1 to 14 of `apoth_completing.md` (in the order 1, 4, 2, 3,
  5, 6, 7, 8, 9, 10, 11, 14, 13, 12), M2, M3, M4a, the host half of M5a,
  and the word-and-pair operators of M5b.
- Conformance: 383 properties, all hold. The key file is empty; it had
  103 keys at the start, and 108 properties were added on the way.
- Suite passes from a fresh resolve on Julia 1.13.3. Tree clean. Nothing
  pushed since `d1a0a4a4`.
- For Gate 1 there remain `[N-01]` to `[N-12]`: step 15 (ambiguities,
  Aqua, JET, non-public names, `@eval` loops), M1 (`devicecheck`, the
  survey file), the word suite for the total operations in both
  underflow modes, and the corpus and benchmark audits.
- `[N-28]`, the first probe with Float32-only device code, needs only
  `[N-07]` and the hardware, and should be done as soon as there is a
  device.

Ruled 2026-11-27 on the three items that had no place: `mod` and `rem`
are to be exact (`[N-44]`, in Gate 1, ledger N11); `acoth` is to be
supported with a bound like any other function (`[N-45]`, in Gate 3,
ledger N12); the test helper `exactbig` is the package's own exact
`BigFloat(x)` (done).

The working tools of the session are in `test/tools/` with a README:
`setup.jl`, `suite.jl`, `conformance.jl`, `corpusdiff.jl`, `classify.jl`,
`tripwire.jl`. Each was run from there once and gives what the scratch
version gave.
