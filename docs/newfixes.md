# Performance fixes for operations slower in 2.0 than in 1.12

This file lists every operation that `docs/reports/relspeedup2.md`, as first run on commit `fdb00d94`, shows more
than 5% slower in the 2.0 tree than in DoubleFloats 1.12.0 (Julia 1.12.7, one
pinned core, minimum times), worst first. Each entry gives the cause, the fix,
and what an implementer needs to write it. Code that more than one entry uses
is written once, in "Shared components", and the entries refer to it by
letter.

Rules that every fix follows:

- **Accuracy stays within the 2.0 guidelines.** A fix may not change a result
  that 2.0 documents as exact or correctly rounded. Where the entry says
  "bit-identical", a prototype was compared word for word with the current tree.
  The three decisions below are the only places where a fix changes result
  bits, and each states by how much.
- **Target: within 10% of the 1.12.0 time.** Each entry states the measured
  prototype time. Where two attempts did not reach the target, the entry says
  so, gives the best time reached, and puts the fast path first.
- **Times** are nanoseconds per call over 1024 inputs, measured with the
  `benchmark/studies/relspeedup.jl` loop and inputs, on the same machine as the
  report. "1.12" and "2.0 now" are the report's figures.

## Implementation record (2026-12-08)

Components A to K are in `src/`, with tests in `test/unit/guarded_kernels.jl`.
The full test suite passes on Julia 1.12.7. Implementing them showed three
places where this document was wrong; the components below are corrected,
and the entries carry a note where their text no longer holds.

1. **Product kernel (decision 3, component D).** Algorithm 10 fails the
   package's contraction rule (`test/contraction.jl`, P-CONTRACT): its two
   plain cross products feed one sum, which a device compiler may fuse, so a
   device could return other words than the host. The kernel implemented is
   Algorithm 11 in both operand orders with the mean of the two cross sums.
   It is symmetric in the operands and under negation, every cross product
   is used by a fused operation alone, and its result lies between the two
   results of Algorithm 11, so the published `5u²` bound applies as it
   stands and the open item "confirm the bound for Algorithm 10" is gone.
   Largest error measured: 2.98 u² (Double64), 3.07 u² (Double32).
   (Taking the smaller of the two cross sums was tried first; it is not
   symmetric under negation, and `test/conformance/arith.jl` rejected it.)
2. **Quotient without an upper bound on the numerator (entries 12, 13, 20,
   21; components A, C, E, F).** The claim that the bare core returns the
   total form's words for every numerator at or above `floatmax/8` is false
   when a low word is near the subnormal range: the total form scales the
   operands by 1/4, and that scaling then rounds. 9% of a directed test set
   differed (for example `(-8.848e307, 0) / (-7, -8.4e-323)`), and so did
   the Float16 quotients of the golden corpus. Implemented: the hot path
   tests `_small ≤ |xh| < _big` with one unsigned compare, and the cold exit
   returns the bare core's result for a larger numerator only where both low
   words are zero or large enough for the scaling to be exact. 0 mismatches
   on the directed set for all three word types.
3. **`rem(x, y, RoundNearest)` (entry 5).** The kernel's remainder is
   rounded to a pair, so subtracting `|y|` from it rounds twice; the sketch
   in entry 5 gave a low word off by a few units for 3 to 5% of test pairs.
   Implemented from two exact remainders of the kernel (truncating, and one
   quotient further from zero), a pair comparison that decides every case
   not next to a tie, and for those the remainder against `|y|/2`. Compared
   with exact rational arithmetic: 0 mismatches of 66,625 (Double64 and
   Double32) and 21,132 (Double16) pairs, ties and near-ties included.

Smaller differences from the text below:

- `_pair32` is in `src/arith/operators.jl`, because `inv` is called while
  the package loads.
- `_flushes_subnormals` on other architectures multiplies a value read from
  a `Ref`, which is not folded at compilation. It was not run there.
- `_add_rare` halves the operands into two values that also carry its
  finiteness test, so that no product has a sum as its only use.
- `_panel_product` (`src/arith/batchops.jl`) no longer orders its operands.
- `rem(x, y, RoundDown)` and `rem(x, y, RoundUp)` forward to the kernel.
- The `GPUDouble32` quotient and remainder, first left on the limb kernel,
  now run the generic kernel on their Float32 words (no Float64 tier; the
  kernel's signatures take `Union{DoubleFloat,GPUDouble32}`). A device may
  flush subnormal numbers, and the kernel's error-free transforms hold there
  only if no nonzero intermediate is subnormal. Every intermediate is a
  multiple of the last place of the last nonzero word of an operand, so the
  remainder kernel runs where that word is at least `floatmin * 2^(p-1)` in
  both operands (`_dr_flush_safe`, a test on the integer bits) and the limb
  kernel takes the rest; the quotient tiers need no such test. Against the
  exact integer division, 600,576 pairs in three modes: 0 mismatches of
  9,609,216 comparisons with gradual underflow; with subnormals flushed, 0 of
  5,356,784 on the pairs the kernel accepts, and on the others the new path
  is never wrong where the limb kernel is right (the limb kernel itself is
  not exact there, as before). All 78 `GPUDouble32` signatures of the
  carrier survey compile without Float64. Times on the host, ns per call,
  new against the limb kernel: `div` 1.10 against 59.8 (x 0.5 to 20), 3.52
  against 127.9 (x 1e3 to 1e6), 37.5 against 256.0 (x 1e6 to 1e12), 25.5
  against 143.7 (wide, signed); `mod` 17.3 against 60.9, 18.9 against 126.4,
  63.5 against 242.3, 55.1 against 143.9.
- The Float64 tier of the Double32 quotient and remainder (component H) had
  turned 27 Double32 signatures of the CUDA compilation survey
  (`test/gpu32/survey.jl`) from "native" to "uses Float64", which the survey
  rejects. `ext/DoubleFloatsCUDAExt.jl` now overlays `_quotrem_fast` and
  `_div_exact` for Double32 on the device with the carrier's kernel; both
  are exact, so device and host words agree, and the 27 are native again.
  Three entries fail the survey on the tree before this work as well and
  are left: `inv(Double32)`, `hypot(Double32,Double32)` and
  `abs(Complex{Double32})` use Float64 where `status.txt` says native.
- **The remainder below 2^49, shortened (after the first regenerated
  report).** `mod` was the one target of entries 1 to 10 not met (Double64
  16.5 ns against 9.7 for 1.12.0; Double32 9.6 against 8.3), and `rem` was at
  parity. Three causes, all in the one-pass tier of `_quotrem_fast_words`:
  the residual carried seven exact words where four suffice; the public
  `two_sum` and `_dr_pair` brought a test for non-finite sums and a tie
  analysis that the tier does not need; and the result went through the
  normalizing constructor although the tier had just proved it normalized.
  Component H.1 now has the short residual (its high part is one `fma`,
  proved exact on each call by `|d| <= bh`), one rounding test, and
  `_dr_pack`. The earlier one-pass block, the multi-pass driver and the
  integer division are the general route, out of line
  (`_quotrem_general_words`). The Double32 Float64 form uses `two_sum_` and
  calls `_bounded_remainder` only when the remainder's pair equals `|y|`.
  The threshold has one name, `_dr_qmax(F) = 2^(p-4)`, and is unchanged: it
  follows from the proof (the trial integer must be one word and within one
  of the true quotient), and a failed test costs time only. No limit on the
  divisor is needed. Against the exact integer division: 0 mismatches of
  2,430,720 comparisons (three modes, quotient, remainder with and without
  the quotient; near-integer quotients, exact multiples, both sides of the
  threshold, sparse low words). Times, ns: Double64 `rem` 16.6 to 5.45, `mod`
  16.5 to 5.71 (17.4 to 6.44 with random signs); Double32 `rem` 9.5 to 6.30,
  `mod` 9.6 to 6.85. Above the threshold the remainder is as before within
  4% (x 1e15 to 1e18: 48.6 to 50.3 ns, cause not found; tiny divisor 35.0 to
  30.9; wide 86.9 to 84.3).
- **The quotient above 2^49: second tier without its branch, and a third
  tier (component H.1 and H.2).** After the first fixes `div`, `fld` and
  `cld` were faster than 1.12.0 below 2^49 and slower above: 10.5 ns against
  5.2 to 6.4 for quotients of 2^49 to 2^61, and 69 ns against 4.4 to 5.8 on
  the wide row. Causes: (1) the second tier branched on whether the pair
  quotient's high word is an integer, true for about half of 2^49 to 2^61
  and so mispredicted; it also divided the high words a second time and went
  through the guarded operator and the normalizing constructor; (2) a
  quotient of 2^96 or more, 377 of the 1024 pairs of the wide row, had no
  tier and ran the remainder kernel, several passes each; (3) a small
  quotient close to an integer went straight to the remainder kernel.
  Now: the second tier is branch-free and takes every quotient from 1 to
  2^96; a third tier corrects the pair quotient once from its exact residual
  and proves the nearest pair of the integer part for any larger quotient;
  Double32 does both in Float64 from an exact two-word quotient. Everything
  past the first tier is one function out of line, so the first tier keeps
  its time (1.23 to 1.28 ns; a second call site made it 4.7). The
  `GPUDouble32` carrier runs the generic tiers on Float32 words. Against the
  exact integer division: prototype, 0 mismatches of 9,025,161 quotients;
  source, 0 of 2,429,163 on the host and 0 of 1,784,196 on the carrier, half
  of those with subnormals flushed. The directed operands are integer-pair
  quotients up to 2^600 with small, large, zero and half-last-place low
  words, the exact multiple, one step to either side and half a divisor
  beyond; `test/unit/guarded_kernels.jl` has a testset of them. Of the
  benchmark pairs, 4 of 1024 on the Double64 wide row and 20 to 29 of 1024
  on the two larger Double32 rows still reach the exact residual. Times, ns
  (`div` / `fld` / `cld`): Double64 x 1e15 to 1e18, 10.5 to 5.93 / 5.97 /
  6.06; tiny divisor, 6.6 to 6.9 to 4.04 / 4.24 / 4.27; wide, 69 to 6.40 /
  6.52 / 6.50. Double32 x 1e3 to 1e6, 3.5 to 3.7 to 2.94 / 3.04 / 3.11; wide,
  20 to 3.90 / 4.04 / 4.06. The margin `eps3 = 2^(10-3p) zh` of the third
  tier has an argument (component H.1) and these tests behind it, and no
  written proof of the constant.
- Full suite and both CUDA surveys were run on the final source: suite
  passes; carrier 78 of 78 native; the Double32 survey has the same three
  failures as before and no new one.
- **`/`, `*`, `sqrt` and `inv` looked at again (after the fifth run).** Five
  rows were below 1.12.0. One change was made, four were not.
  - *Double32 `inv` outside 0.0625 to 32 (3.39 and 3.50 ns against 3.37):
    changed, decision 4.* `Base.inv(::Double32)` and the batch kernel's
    admission test use `_inv_float64`, which is `_bounded_float64` with
    bounds of 2^-70 and 2^70; `_bounded_float64` keeps its bounds for
    `hypot` and the mixed-type operations. The upper bound keeps the low
    word of the reciprocal's pair normal, so nothing on the route is
    subnormal. 2.88 and 2.89 ns (1.17×); the row inside the old window is
    unchanged at 2.88. On 400,000 signed arguments over 1e-21 to 1e21:
    results normalized, low words zero or normal, batch equal to scalar.
    The golden corpus changes in the key `inv/Double32` and in no other.
    On a CUDA device `inv(Double32)` already failed the compilation survey
    for using Float64 (one of the three failures present before this work),
    and still does.
  - *Double64 `/` with a numerator below `_small` (13.9 ns against 9.5): not
    changed.* 86 of the row's 1024 numerators are below the threshold and
    each takes 144 ns; the others take 1.7 ns. Their low words are subnormal,
    and the bare core runs on them before the test sends them to the total
    form, so the processor's subnormal handling is paid twice (1.12.0: about
    82 ns each). Testing the numerator's lower end before the core gives
    7.35 ns for the row (1.29×) and the same words as `div_w` on 1,200,392
    operand pairs for each of Float64, Float32 (flushed and not) and Float16,
    but ordinary Double64 `/` goes from 1.56 to 1.63 ns. Four other
    arrangements cost the ordinary path more (1.67 to 2.18 ns). Left as it
    is: the ordinary path matters more than a numerator below 8e-292.
  - *Double32 `/` with a numerator at or above `_big` (2.04 ns against
    1.79): not changed.* The 0.36 ns over the ordinary path is the exit's
    two tests of the low words, which the result needs (item 2 above). One
    unsigned compare for each test gave 1.92 ns and moved ordinary Double64
    `/` to 1.65 ns in the prototype.
  - *Double32 `*` with an underflowing product (18.8 ns against 17.7): not
    changed.* Of 1024 products 786 are zero (8.7 ns each; 1.12.0 9.0) and
    238 subnormal (47.2; 1.12.0 46.3). Class by class the versions agree;
    the remaining 1 ns is a branch between the two classes that the mix
    makes unpredictable.
  - *Double32 `sqrt` (1.16 to 1.20 ns against 1.06 to 1.08): not changed,
    entry 32 stands.* One Float64 square root in place of the Float32 root
    and division measured 1.095 ns bare, still behind 1.12.0, and 1.8 to
    2.1 ns in each of four forms that also return zero, infinity and NaN
    correctly. It would change 31% of the result words (worst error 0.27 of
    a last place against 1.34) and end the agreement of the scalar function
    with the batch kernel and the device.
- `test/golden/corpus.toml` is regenerated. A copy of the tree before the
  change, given the new product kernel alone, produced the same checksums
  for all 481 keys, so the kernel is the only cause of the differences.
- Found while testing, present before this work, and now fixed: with
  subnormals flushed to zero, `add_g` and `add_w` differed in the last bit of
  the high word for about 1 in 2,000 sums with high words near the bottom of
  the range (neither was the more accurate: 111 against 90 closer to the
  exact sum for Double64, 225 against 210 for Double32, both within 1.5
  `floatmin`). The cause is the one step in which the two cores differ, the
  sum of the high words: unordered in `add_pair_core`, ordered in `add_core`.
  The two partial errors of the unordered sum can each be subnormal, and be
  flushed, while their sum is not. That needs both high words below
  `floatmin * 2^(2p+2)`, so `add_g` now tests its result against
  `floatmin * 2^(2p+3)` (`_sum_floor`, with `_sum_ordinary_bits`; one integer
  compare in place of the test for zero, so the hot path is no longer), and
  below it `_add_rare` reads the control register: flushing, it returns
  `add_w`'s words; otherwise the core's. For Float16 the floor is the least
  positive number. 0 mismatches on 2,400,000 directed sums per word type
  with subnormals flushed. `+` and `-` are unchanged in time (Double64 1.96
  and 1.95 ns, Double32 1.89 and 1.93 ns; exact cancellation 2.00 and 1.94,
  1.99 and 2.00), and sums with results below the floor measure as on 1.12
  (19.2 against 20.4 ns, 16.6 against 16.6 ns: the processor's handling of
  subnormal intermediates dominates both). The pair-with-word sums keep
  their own cores and tests.

- **The division kernel on a device (after `docs/benchtable.md` was first
  written).** On an RTX 5090, seven of the fifteen `GPUDouble32` quotient
  and remainder rows took 0.16 to 0.96 ns per element where the others took
  0.010 to 0.016.
  - *What was measured.* Each benchmark input was classed by the route it
    takes, and each class timed alone on the device. The inlined tiers cost
    0.009 to 0.016 ns per element; the one-pass general residual 0.04 to
    0.06; the multi-pass driver `_dr_steps` 0.13 to 0.55; the limb kernel
    1.05. A device runs its elements in groups of 32 that share control
    flow, so a group costs what its slowest element costs: 9% of the
    elements of the row "x 1e3 to 1e6" took `_dr_steps`, and the row took
    0.26 ns, the time of that route. In the wide rows 16 of 1024 elements
    took the limb kernel.
  - *Cause 1: the public `two_sum`.* `_resid2`, `_resid4`, `_dr_pair` and
    `_dr_steps` used it, and it tests every sum for a non-finite result:
    about thirty data-dependent branches a pass. The kernel's guards already
    exclude a non-finite sum (component H.1), so the sums are now
    `two_sum_`. On the device `_dr_steps` went from 0.13 to 0.55 ns to 0.034
    to 0.048, the one-pass residual to 0.021. On the host the large-quotient
    remainders gained 6 to 25% (Double64 `rem`, wide, 71.9 to 60.5 ns; x 1e15
    to 1e18, 50.3 to 47.0; Double32 `rem`, wide, 21.9 to 16.6, `mod` 33.0 to
    25.8). An earlier trial that changed `_dr_pair` alone had slowed the
    host; changing all four together does not.
  - *Cause 2: the bound `qf < floatmax 2^-2p` on the quotient.* For Float32
    words that is 2^80, and above it both `_quotrem_general_words` and
    `_div_wide_words` sent the operands on toward the limb kernel. Nothing in
    the kernel needs the bound: a trial quotient is at most `qf`, and its
    product with the divisor is within a rounding of the running remainder.
    Both tests are now `qf < Inf`; the bound on `|HI(x)|` stays. On the
    device the 16 elements went from 1.05 ns to 0.014 (quotient, third tier)
    and 0.05 (remainder). On the host Double32 `div`, `fld` and `cld` on the
    wide row went from 3.91 to 4.05 ns to 3.23 to 3.38, now faster than
    1.12.0.
  - *Result.* The seven rows take 0.026 to 0.051 ns per element, 6 to 21
    times less (`rem` wide 0.88 to 0.041, `mod` wide 0.96 to 0.051, `div`
    wide 0.46 to 0.026, `rem` and `mod` for x 1e3 to 1e6 0.26 and 0.16 to
    0.027). No result changes: both routes are exact.
  - *Checks.* Against the exact integer division, three modes, quotient and
    remainder: 0 mismatches of 896,190 for Double32 words and for the
    carrier with quotients of 2^60 to 2^127, 0 of 375,390 for the carrier
    over quotients up to 2^200 of range, 0 of 900,000 for Double64, 0 of
    60,000 for Double64 with quotients of 2^880 to 2^1020, and 0 of
    2,430,720 on the earlier set. On the device, `div`, `fld`, `cld`, `rem`
    and `mod` of 392,289 pairs, as `GPUDouble32` and as `Double32`: every
    word equal to the host's exact kernel. A testset for quotients beyond
    `floatmax 2^-2p` was added to `test/unit/guarded_kernels.jl` (pair and
    carrier, flushed and not). The suite passes; the carrier survey (78 of
    78) and the full survey (201 and 3) are unchanged.
  - *Not done.* A Float64 tier for the carrier on CUDA, as Double32 has on
    the host, would shorten the remainder for large quotients further. The
    carrier is documented and tested as using Float32 words and fixed-width
    integers only, so it was left.

Times of the implemented tree, nanoseconds per call:

| Operation and inputs | 1.12 | 2.0 before | Implemented |
|----------------------|------|------------|-------------|
| Double64 `+`, 0.5 to 2 / exact cancellation | 2.24 / 2.24 | 2.12 / 7.00 | 2.02 / 2.10 |
| Double64 `-`, 0.5 to 2 / exact cancellation | 2.21 / 2.21 | 2.16 / 7.08 | 1.97 / 2.08 |
| Double64 `*`, 0.5 to 2 / wide / overflow / underflow | 1.61 / 1.60 / 6.54 / 1.60 | 2.34 / 2.31 / 7.76 / 12.01 | 1.04 / 1.04 / 1.67 / 1.24 |
| Double64 `/`, 0.5 to 2 / wide / overflow / large numerator | 1.97 / 1.97 / 6.26 / 1.97 | 2.60 / 2.60 / 9.82 / 7.27 | 1.57 / 1.56 / 2.19 / 1.56 |
| Double64 `x + 1.5`, `x - 1.5`, `x * 1.5`, `x / 1.5` | 1.92 / 1.92 / 1.51 / 2.06 | 2.34 / 2.34 / 4.42 / 3.15 | 1.77 / 1.77 / 0.67 / 1.72 |
| Double64 `inv`, 0.1 to 2 / wide | 3.56 / 3.56 | 4.24 / 4.26 | 3.12 / 3.11 |
| Double64 `hypot`, 0.5 to 2 / wide | 16.3 / 21.5 | 15.4 / 21.7 | 14.5 / 4.0 |
| Double64 `tan`, 0.6 to 1.5 / -6.2 to 6.2 | 85.1 / 103.0 | 93.3 / 108.7 | 81.3 / 96.8 |
| Double64 `asinh`, -5 to 5 / -64 to 64 | 74.9 / 75.1 | 79.8 / 81.1 | 63.1 / 66.3 |
| Double64 `div`, `fld`, `cld`, x 0.5 to 20 | 3.4 to 5.5 | 47 to 51 | 1.28 / 1.42 / 1.42 |
| Double64 `div`, `fld`, `cld`, x 1e15 to 1e18 | 6.4 / 5.2 / 5.2 | 1283 to 1387 | 5.93 / 5.97 / 6.06 |
| Double64 `div`, `fld`, `cld`, wide, signed | 6.0 / 5.1 / 4.9 | 1519 to 1577 | 6.35 / 6.42 / 6.42 |
| Double64 `rem`, `mod`, x 0.5 to 20 | 17.0 / 9.7 | 47 / 48 | 5.45 / 5.71 |
| Double32 `+`, 0.5 to 2 / exact cancellation | 2.06 / 2.05 | 2.12 / 5.97 | 2.05 / 2.19 |
| Double32 `-`, 0.5 to 2 / exact cancellation | 2.04 / 2.04 | 2.08 / 6.03 | 2.09 / 2.27 |
| Double32 `*`, 0.5 to 2 / wide / overflow / underflow | 1.42 / 1.45 / 3.98 / 17.73 | 1.60 / 1.62 / 4.24 / 30.83 | 1.19 / 1.24 / 1.64 / 18.9 |
| Double32 `/`, 0.5 to 2 / wide / overflow / large numerator | 1.79 / 1.79 / 2.65 / 1.79 | 2.38 / 2.38 / 5.94 / 5.71 | 1.69 / 1.69 / 2.02 / 1.70 |
| Double32 `x + 1.5`, `x - 1.5`, `x * 1.5`, `x / 1.5` | 1.87 / 1.87 / 1.60 / 2.50 | 2.18 / 2.18 / 1.60 / 3.33 | 1.78 / 1.81 / 1.29 / 2.01 |
| Double32 `inv`, 0.1 to 20 / 1e-20 to 1e-3 / 1e3 to 1e20 | 3.36 / 3.37 / 3.37 | 3.18 / 4.16 / 4.24 | 2.88 / 2.88 / 2.89 |
| Double32 `hypot`, 0.5 to 2 / wide | 14.5 / 34.8 | 6.4 / 38.0 | 6.5 / 12.0 |
| Double32 `log10`, 1e-30 to 0.05 / 50 to 1e30 | 34.9 / 35.0 | 43.5 / 43.7 | 35.6 / 36.0 |
| Double32 `exp`, -87 to -65 / 81 to 88 | 37.9 / 37.9 | 46.1 / 31.0 | 23.2 / 23.0 |
| Double32 `cos`, `sin`, 1e-6 to 1e-4 | 37.9 / 37.7 | 45.8 / 44.8 | 38.2 / 36.3 |
| Double32 `log2`, 0.9 to 1.1 / 10 to 1e30 | 30.3 / 32.2 | 34.8 / 31.8 | 26.2 / 23.9 |
| Double32 `log`, 0.9 to 1.1 / 10 to 1e30 | 32.3 / 35.0 | 34.5 / 31.7 | 26.1 / 24.1 |
| Double32 `tan`, 0.6 to 1.5 | 89.5 | 100.5 | 86.1 |
| Double32 `asinh`, -5 to 5 / 1e10 to 1e30 | 83.4 / 58.0 | 91.5 / 60.4 | 69.1 / 45.9 |
| Double32 `div`, `fld`, `cld`, x 0.5 to 20 | 3.6 / 2.9 / 2.9 | 59 to 63 | 1.10 / 1.21 / 1.25 |
| Double32 `div`, `fld`, `cld`, wide, signed | 4.6 / 3.5 / 3.6 | 141 to 146 | 3.23 / 3.38 / 3.35 |
| Double32 `rem`, `mod`, x 0.5 to 20 | 10.0 / 8.3 | 60 / 64 | 6.30 / 6.85 |

Every row is within 10% of 1.12.0 except Double32 `-` on exact cancellation
(11% slower), Double32 `sqrt` (entry 32, unchanged), and the quotient for
large quotients: Double64 `fld` and `cld` for x in 1e15 to 1e18 (15 to 17%
slower), and the wide rows of Double64 (`div` 5% slower, `fld` and `cld` 27
to 32% slower; the 1.12.0 time of these rows moved by up to 17% between
runs). The wide rows of Double32 are faster than 1.12.0 since the seventh
run. The quotient and remainder rows
are from the fifth benchmark run, the Double32 `inv` row from the sixth and
the two wide quotient rows from the [seventh run](https://github.com/JuliaMath/DoubleFloats.jl/blob/031e9f27b6324a0a83ee48b44a834dbd9eb3d484/docs/reports/relspeedup2.md).
The other rows are from the runs made when each change was implemented. The times in the entries
and in "The merged form, verified and timed" are those of the prototypes,
measured with Algorithm 10 as the product kernel and without the upper
numerator bound; where they differ from this table, this table is what the
source does.

## Decisions taken (2026-12-08)

Three choices were left open while the entries were written. They are now
settled, and the entries are written for the settled form.

1. **Double32 results that come from a Double64 kernel are narrowed with the
   plain two-conversion split** (component I; entry 23, step 2), on the argument ranges
   measured for each function. This affects entries 23, 25, 26, 28, 30, 31, 33
   and 37. The plain split can return the other neighbour when the remainder
   is exactly a `Float32` midpoint after its first rounding, which changes the
   last bit of the low word and moves the error from just under to just over
   half a unit of that bit. No such case occurred in more than 23 million
   function results measured; the expected rate is about one result in 2^29.
2. **The far-magnitude exit of `hypot` applies to every word type**
   (component K; entry 35). Results are unchanged. Measured alone, Double64
   `hypot` on arguments of similar size becomes about 2 ns slower (15.3 to
   17.5 ns) and on arguments of very different size more than twice as fast
   (21.9 to 8.2 ns). With the other components applied the slower case does
   not appear: the two rows measured 12.4 and 3.6 ns.
3. **The product kernel is a symmetric one, for every word type** (component
   D). It changes the last bits of products relative to 2.0 as it stood and
   removes the operand ordering. The decision named Algorithm 10 (entry 11,
   Fix B); what is implemented is the symmetric form of Algorithm 11, chosen
   when Algorithm 10 turned out to break the contraction rule (see
   "Implementation record").
4. **The Double32 reciprocal takes its Float64 route for high words of 2^-70
   to 2^70 in magnitude** (entry 22, where it was left as an option), in
   place of 0.0625 to 32. Taken later the same day. In the added range the
   result is the nearest pair of the correctly rounded Float64 reciprocal,
   which differs from the pair kernel's result in the last bits for about
   half of the arguments (101,280 and 101,119 of 200,000 on 1e-20 to 1e-3
   and 1e3 to 1e20) and is the more accurate: worst error 0.70 of a last
   place against 1.34 to 1.40.

**How decision 3 interacts with "bit-identical".** Every entry that compares a
fix with "the current code" compares two forms built on the same product
kernel. Changing the kernel changes the low bits of every result that
contains a pair product (`*`, `hypot`, `tan`, `asinh`, the elementary
functions), in the current code and in the fixed code alike. The fixes that
contain a product were verified again on the symmetric kernel where the proof
of the fix depends on it: the exits of the product itself (entry 11) and the
`hypot` exit (entry 35). The others (entries 34 and 36) replace guarded
operators by the unguarded kernels those operators call, which is the same
substitution on either kernel. All of them were then run together on the
symmetric kernel ("The merged form, verified and timed"). Implement decision
3 first, regenerate any test that pins product bits, and then apply the rest.

## Ranked list

Ratio is the 1.12.0 time divided by the 2.0 time in the worst domain measured.

| # | Operation | Worst ratio | Entry |
|---|-----------|-------------|-------|
| 1 | Double64 `cld` | 0.003 | written |
| 2 | Double64 `fld` | 0.003 | written |
| 3 | Double64 `div` | 0.004 | written |
| 4 | Double64 `mod` | 0.007 | written |
| 5 | Double64 `rem` | 0.011 | written |
| 6 | Double32 `fld` | 0.022 | written |
| 7 | Double32 `cld` | 0.023 | written |
| 8 | Double32 `div` | 0.031 | written |
| 9 | Double32 `mod` | 0.060 | written |
| 10 | Double32 `rem` | 0.076 | written |
| 11 | Double64 `*` | 0.133 | written |
| 12 | Double32 `/` | 0.138 | written |
| 13 | Double64 `/` | 0.270 | written |
| 14 | Double64 `-` | 0.312 | written |
| 15 | Double64 `+` | 0.320 | written |
| 16 | Double32 `-` | 0.337 | written |
| 17 | Double64 `* word` | 0.341 | written |
| 18 | Double32 `+` | 0.344 | written |
| 19 | Double32 `*` | 0.575 | written |
| 20 | Double64 `/ word` | 0.653 | written |
| 21 | Double32 `/ word` | 0.751 | written |
| 22 | Double32 `inv` | 0.794 | written |
| 23 | Double32 `log10` | 0.801 | written |
| 24 | Double64 `+ word`, `- word` | 0.821 | written |
| 25 | Double32 `exp` | 0.822 | written |
| 26 | Double32 `cos` | 0.828 | written |
| 27 | Double64 `inv` | 0.835 | written |
| 28 | Double32 `sin` | 0.840 | written |
| 29 | Double32 `+ word`, `- word` | 0.855 | written |
| 30 | Double32 `log2` | 0.870 | written |
| 31 | Double32 `tan` | 0.891 | written |
| 32 | Double32 `sqrt` | 0.896 | written |
| 33 | Double32 `asinh` | 0.912 | written |
| 34 | Double64 `tan` | 0.912 | written |
| 35 | Double32 `hypot` | 0.916 | written |
| 36 | Double64 `asinh` | 0.926 | written |
| 37 | Double32 `log` | 0.936 | written |

---

## How this document is organized

The fixes share a small number of building blocks. Each block is written
once, in "Shared components" below, in the form it has when every fix is
applied together. The numbered entries that follow give, for each slow
operation, the cause, the components it uses, what is specific to it, how it
was verified, and the measured result. Where an entry and a component
disagree on code, the component is right: it is the merged form, and the
merged form is the one that was verified as a whole (see "The merged form,
verified and timed").

| Component | What it is | Used by entries |
|-----------|------------|-----------------|
| A | Range tests on integer bits | 11 to 13, 17, 19 to 22, 27, and through I: 23 to 37 |
| B | Flush-mode test from the control register | 12, 13, 20, 21 |
| C | Cold exits for results that are zero, infinite or NaN | 11 to 22, 24, 27, 29 |
| D | The symmetric product kernel | 11, 19, and every result that contains a pair product |
| E | The guarded pair kernels `add_g`, `mul_g`, `div_g`, `inv_g` | 11 to 16, 18, 19, 22, 27 |
| F | Pair-with-word operators | 15, 17, 20, 21, 24, 29 |
| G | Inlined operator methods | 11 to 21, 24, 29 |
| H | Exact quotient and remainder | 1 to 10 |
| I | Double32 through `Float64` and Double64 | 6 to 10, 22, 23, 25, 26, 28, 30, 31, 33, 37 |
| J | Unguarded kernels inside elementary functions | 31, 33, 34, 36 |
| K | The far-magnitude exit of `hypot` | 35 |

**Order of implementation.** D first (it changes product bits; regenerate
pinned results once; done, `test/golden/corpus.toml`). Then A, B, C, E, F, G together: they are one change to
`src/arith/totals.jl` and `src/arith/operators.jl`. Then H, I, J, K in any
order; each is independent of the others, and I and J use A and D.

## Shared components

### A. Range tests on integer bits (`src/arith/totals.jl`)

```julia
@inline _magbits(x::F) where {F<:IEEEFloat} = reinterpret(Unsigned, abs(x))

# 0 < |z| < Inf: finite and nonzero, NaN excluded. One unsigned compare.
@inline function _ordinary_bits(z::F) where {F<:IEEEFloat}
    b = _magbits(z)
    return (b - one(b)) < (reinterpret(Unsigned, F(Inf)) - one(b))
end

# _small(F) <= |xh| < _big(F), false for NaN. One unsigned compare.
@inline function _midrange_bits(xh::F) where {F<:IEEEFloat}
    lo = reinterpret(Unsigned, _small(F))
    return (_magbits(xh) - lo) < (reinterpret(Unsigned, _big(F)) - lo)
end
```

`_ordinary_bits(z)` selects exactly what `_ordinary(z)` selects: zero has
magnitude bits 0 and wraps below the range, and infinity and every NaN have
bits at or above those of `Inf`. `_midrange_bits` is the numerator test of
the quotient, both ends in one compare.

Where it pays and where it does not, as measured:

| Guard on | Integer test | Entry |
|----------|--------------|-------|
| quotient of two pairs, quotient by a word | large gain (Double32 pairs 2.19 to 1.69 ns, Double64 by a word 2.56 to 1.72 ns, both bounds kept) | 12, 20 |
| product of two pairs, product by a word | gain once the operand ordering is gone | 11, 19 |
| reciprocal | gain, and more as a test on the argument | 27 |
| sum of two pairs, sum with a word | no measurable difference; `_ordinary` is kept | 14, 24 |
| square root | loss (1.17 to 1.32 ns); the floating-point test is kept | 32 |

### B. Flush-mode test (`src/arith/totals.jl`)

```julia
# Whether the processor flushes subnormal numbers, read from its control
# register. The arithmetic probe stays for other architectures.
@inline function _flushes_subnormals()
    @static if Sys.ARCH === :x86_64 || Sys.ARCH === :i686
        r = Ref{UInt32}(0)
        GC.@preserve r ccall("llvm.x86.sse.stmxcsr", llvmcall, Cvoid, (Ptr{UInt32},),
            Base.unsafe_convert(Ptr{UInt32}, r))
        return (r[] & 0x00008040) != 0          # FTZ (bit 15) or DAZ (bit 6)
    else
        return iszero(_FLUSH_PROBE[] * 0.5f0)    # read from memory: not folded
    end
end
const _FLUSH_PROBE = Ref(reinterpret(Float32, 0x00800001))

# The operands for which the Float32 division needs the flush-mode form.
@inline _flush_band(xh::Float32, yh::Float32) = (abs(xh) < Float32(0x1p-78)) & (abs(yh) < Float32(0x1p76))
@inline _flush_band(xh::F, yh::F) where {F<:IEEEFloat} = false
```

`_needs_flush_division` stays as it is inside `div_w`, which devices use. Entry 12 explains why the
register gives the same answer as the probe.

### C. Cold exits (`src/arith/totals.jl`)

A guarded kernel runs its bare core and tests the result. These functions are
what it calls when the test fails. Each settles the two frequent cases, a
zero result and a result that is certainly infinite, with one or two word
operations, and calls the existing total form (`_add_slow`, `_mul_slow`,
`_div_slow`) for the rest.

```julia
# 2^emax·(1 + 8ε): half the sum or product of two high words at or above this
# means the pair result exceeds the largest pair.
@inline _certain_overflow(::Type{F}) where {F<:IEEEFloat} =
    ldexp(one(F), exponent(floatmax(F))) * (1 + 8eps(F))

# `z` is the result of `add_pair_core` on these operands; its high word is
# zero, infinite or NaN, or nonzero below `_sum_floor` (see the
# implementation record).
@inline function _add_rare(z::Tuple{F,F}, xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    h0 = xh + yh
    iszero(z[1]) && return (h0, z[2])
    isfinite(z[1]) && return _flushes_subnormals() ? _add_slow(xh, xl, yh, yl) : z
    # Both halvings are exact. The halves also carry the finiteness test,
    # so that no product has a sum as its only use (the contraction rule).
    hx, hy = xh * F(0.5), yh * F(0.5)
    (isfinite(hx) & isfinite(hy) & (abs(hx + hy) >= _certain_overflow(F))) &&
        return (copysign(F(Inf), h0), zero(F))
    return _add_slow(xh, xl, yh, yl)
end

# `z` is the result of `mul_pair_core` on these operands.
@inline function _mul_rare(z::Tuple{F,F}, xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    h0 = xh * yh
    iszero(z[1]) && return (h0, z[2])
    t = (xh * F(0.5)) * yh
    (isfinite(xh) & isfinite(yh) & (abs(t) >= _certain_overflow(F))) &&
        return (copysign(F(Inf), h0), zero(F))
    return _mul_slow(xh, xl, yh, yl)
end

# The quotient core's result is not ordinary, or the numerator is small.
@inline function _div_rare(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    (_flush_band(xh, yh) && _flushes_subnormals()) && return _div_slow(xh, xl, yh, yl)
    h0 = xh / yh
    isfinite(h0) || return (h0, zero(F))
    return _div_slow(xh, xl, yh, yl)
end

# A low word that keeps every bit, and lets the core keep every bit, when
# `div_w` scales the operands by 1/4: zero, or at least floatmin 2^k.
@inline _scales_exactly(w::F, k::Int) where {F<:IEEEFloat} = iszero(w) | (abs(w) >= ldexp(floatmin(F), k))

# `z` is the result of `div_pair_core`, and the numerator is outside
# [_small, _big) or `z` is not ordinary. For a numerator at or above `_big`
# the total form scales both operands by 1/4; its result is `z` provided no
# scaled quantity falls among the subnormal numbers.
@inline function _div_rare(z::Tuple{F,F}, xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    p = precision(F)
    if _ordinary_bits(z[1]) & (_magbits(xh) >= reinterpret(Unsigned, _big(F))) &
       _scales_exactly(xl, p + 3) & _scales_exactly(yl, 2p + 4)
        return z
    end
    return _div_rare(xh, xl, yh, yl)
end

# The same exits for a pair with a word (component F). Out of line, and the
# two-pair core is run here so that the exit sees the words the total form
# would return.
@noinline _add_rare_word(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat} =
    _add_rare(add_pair_core((xh, xl), (yh, yl)), xh, xl, yh, yl)
@noinline _mul_rare_word(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat} =
    _mul_rare(mul_pair_core((xh, xl), (yh, yl)), xh, xl, yh, yl)
@noinline _div_rare_word(xh::F, xl::F, y::F) where {F<:IEEEFloat} =
    _div_rare(div_pair_core((xh, xl), (y, zero(F))), xh, xl, y, zero(F))
```

Rules that hold for all of them:

- **The exits add nothing to the hot path.** They sit behind a test that is
  already there.
- **`_add_rare` and `_mul_rare` must be given the two-pair core's result.**
  The zero exit returns `(h0, z[2])`, and `z[2]` has to be the low word the
  total form computes. A pair-with-word core can leave a zero low word of the
  other sign: with the word core's result passed in, 3% of a test set of word
  products differed from the current operator, every one in the sign of a zero
  low word. Hence the `_word` forms, which recompute with the two-pair core.
  They are cold, so the second core costs nothing measurable.
- **The overflow exit is required with the zero exit, not an extra.** With the
  zero exit alone the overflow row of Double64 `+` rose from 7.1 to 10.8 ns
  (entry 14).
- **Why the two thresholds of the large-numerator exit.** The high words and
  the terms formed from them are far above the subnormal range. A low word
  of the numerator enters one sum, whose result is a multiple of its last
  place: `floatmin·2^(p+3)` keeps that at `16·floatmin` or more. A low word
  of the divisor enters one fused product with the quotient, which is at
  least 1/8 here; the result is a multiple of the product of their last
  places, and `floatmin·2^(2p+4)` keeps that at `4·floatmin` or more. For
  Float16 the thresholds are 1 and 4096, so large Float16 numerators take
  the total form, as before.
- The proofs that each exit returns the total form's words are in entry 11
  (product), entry 12 (quotient) and entry 14 (sum).

### D. The symmetric product kernel (`src/arith/kernels.jl`, decision 3)

```julia
# Joldeş, Muller, Popescu (2017), Algorithm 11 in both operand orders, with
# the mean of the two cross sums. Symmetric in x and y and under negation.
@inline function mul_pair_core(x::Tuple{T,T}, y::Tuple{T,T}) where {T<:IEEEFloat}
    xhi, xlo = x
    yhi, ylo = y
    hi, lo = two_prod_(xhi, yhi)
    c1 = fma(xlo, yhi, xhi * ylo)
    c2 = fma(xhi, ylo, xlo * yhi)
    return two_hilo_sum_(hi, ((lo + lo) + (c1 + c2)) * T(0.5))
end
```

Why this form and not Algorithm 10:

- **The contraction rule.** No product in a kernel may have a sum as its
  only use, because a device compiler may fuse the two and change the
  rounding. Algorithm 10 adds two plain cross products. Here each cross
  product is used by an `fma` alone. The halving at the end is used by a sum
  and a difference, and is exact, so fusing it would change nothing.
- **Symmetry.** The two orders enter alike, so `x * y === y * x`. Negating
  an operand negates both cross sums and therefore the result. Taking the
  smaller of the two sums is symmetric in the operands but not under
  negation.
- **The bound.** The mean of the two cross sums lies between them, rounding
  is monotonic and the final sum is exact, so the result lies between the
  two results of Algorithm 11. Its error is at most the larger of theirs,
  and the bound already cited in the source (`5u²`, Muller and Rideau 2022,
  Theorem 2.7) applies unchanged.
- The mean is formed doubled, `2·lo + (c1 + c2)`, and halved last. Doubling
  and halving are exact, so this is `lo` plus the mean, rounded once.

With it:

```julia
# src/arith/operators.jl: delete the method `mul_dbdb_db(x::Double64, y::Double64)`,
# which called `_ordered_mul_words`. The generic method, unchanged, serves
# every word type:
@inline mul_dbdb_db(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} =
    unsafe_double(T, mul_g(x.hi, x.lo, y.hi, y.lo)...)

# src/arith/batchops.jl
@inline _batch_mul(x, y) = unsafe_double(Float64, mul_pair_core(HILO(x), HILO(y))...)
```

`_ordered_mul_words` has no other use and is deleted, and `_panel_product`
in the same file drops its own ordering. Entry 11 gives the measurements of
the ordering's cost; its text about Algorithm 10 describes the prototype.

### E. The guarded pair kernels (`src/arith/totals.jl`)

```julia
@inline function add_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    z = add_pair_core((xh, xl), (yh, yl))
    return _sum_ordinary_bits(z[1]) ? z : _add_rare(z, xh, xl, yh, yl)   # _sum_floor(F) <= |z.hi| < Inf
end

@inline function mul_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    z = mul_pair_core((xh, xl), (yh, yl))
    return _ordinary_bits(z[1]) ? z : _mul_rare(z, xh, xl, yh, yl)
end

@inline function div_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    z = div_pair_core((xh, xl), (yh, yl))
    ok = _ordinary_bits(z[1]) & _midrange_bits(xh)
    (ok && !(_flush_band(xh, yh) && _flushes_subnormals())) && return z
    return _div_rare(z, xh, xl, yh, yl)
end

# Zero, subnormal, very large and non-finite heads: the guarded kernel, out
# of line.
@noinline function _inv_rare(h::F, l::F) where {F<:IEEEFloat}
    z = unsafe_inv_core(h, l)
    return _ordinary_bits(z[1]) ? z : _div_rare(one(F), zero(F), h, l)
end

@inline function inv_g(h::F, l::F) where {F<:IEEEFloat}
    b = _magbits(h)
    lo = reinterpret(Unsigned, ldexp(floatmin(F), 2))         # 4 floatmin
    hi = reinterpret(Unsigned, ldexp(floatmax(F), -3))        # floatmax / 8
    (b - lo) < (hi - lo) || return _inv_rare(h, l)
    return unsafe_inv_core(h, l)
end
```

Notes on the merged forms:

- `div_g` keeps both ends of the numerator range in its test, as one compare.
  A numerator at or above `_big` returns the bare core's result from the
  cold exit where that is safe (component C). Entry 12's "no upper bound"
  was wrong for low words near the subnormal range.
- `inv_g` tests the argument, not the result (entry 27). The out-of-line
  `_inv_rare` matters: with the guarded kernel written inline after the test,
  the compiler merged the two copies of the core and the gain was lost
  (4.8 ns against 3.2 ns for Double64).
- `sqrt_g`, `square_g` and the others are unchanged.

### F. Pair-with-word operators

```julia
# src/eft/errorfree.jl: the branch-free form of the three-term `two_diff`
@inline function two_diff3_(a::T, b::T, c::T) where {T<:FloatWithFMA}
    s, t = two_diff_(-b, c)
    x, u = two_sum_(a, s)
    return two_sum_(x, u + t)
end

# src/arith/kernels.jl: the branch-free form of `dvi_ddfp_dd`
@inline function div_pair_word_core(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    xhi, xlo = x
    hi = xhi / y
    uh, ul = two_prod_(hi, y)
    lo = (((xhi - uh) - ul) + xlo) / y
    return two_hilo_sum_(hi, lo)
end

# src/arith/operators.jl
@inline function add_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = two_sum3_(x.hi, y, x.lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x.hi, x.lo, y, zero(T)))
end
@inline function sub_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = two_sum3_(x.hi, x.lo, -y)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x.hi, x.lo, -y, zero(T)))
end
@inline function add_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = two_sum3_(x, y.hi, y.lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x, zero(T), y.hi, y.lo))
end
@inline function sub_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = two_diff3_(x, y.hi, y.lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x, zero(T), -y.hi, -y.lo))
end
@inline function mul_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = mul_pair_word_core((x.hi, x.lo), y)
    return _pair(T, _ordinary_bits(z[1]) ? z : _mul_rare_word(x.hi, x.lo, y, zero(T)))
end
@inline function dvi_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = div_pair_word_core((x.hi, x.lo), y)
    return _pair(T, (_ordinary_bits(z[1]) & _midrange_bits(x.hi)) ? z : _div_rare_word(x.hi, x.lo, y))
end
```

The pattern is the same in all six: a branch-free core (`two_sum3_` and
`mul_pair_word_core` already exist), one test on the result, and the cold
exit of component C. The operand order of each core is the order the current
checked kernel uses, so ordinary results have the same words. `mul_fpdb_db`
and `dvi_fpdb_db` call `mul_g` and `div_g` and need no change of their own.

### G. Inlined operator methods (`src/arith/operators.jl`)

Add `@inline` to the twelve one-line methods of `+`, `-`, `*` and `/` for
two pairs, a pair and a word, and a word and a pair:

```julia
@inline (Base.:(+))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = add_dbdb_db(x, y)
@inline (Base.:(+))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = add_dbfp_db(x, y)
@inline (Base.:(+))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = add_fpdb_db(x, y)
# and the same for -, * and /
```

Without it the bodies of `*` and `/` are over the compiler's inlining budget
and every call returns its result through memory (entry 11, cause 1).

### H. Exact quotient and remainder (`src/contract/divrem.jl`)

Used by `div`, `fld`, `cld`, `rem`, `mod`, `divrem` and `fldmod` of Double64
and Double32. The exact answer is kept in every case: floating-point tiers
return only results they can prove, and the existing `_quotrem` remains the
last fallback. Entry 1 describes the tiers.

#### H.1 The residual kernel, generic in the word type

The code below is the source. `two_sum_` (the branch-free sum) and `two_prod` are the
package's error-free transforms (`two_prod` must use `fma`); the kernel is
generic in the word type `F` and was tested for `Float64` and `Float32`. Keep
`Float16` on the existing limb path.

```julia
@inline _dr_p(::Type{F}) where {F} = precision(F)
@inline _dr_two(::Type{F}, k) where {F} = ldexp(one(F), k)

# a1 + a2 - q*(bh + bl) as three words whose sum is exact. `ok` is false when
# a fourth word would be needed. Ten error-free transforms, no branches.
@inline function _resid2(a1::F, a2::F, bh::F, bl::F, q::F) where {F}
    p1, e1 = two_prod(q, bh); p2, e2 = two_prod(q, bl)
    d, x1 = two_sum_(a1, -p1)
    m1, n1 = two_sum_(a2, -e1); m2, n2 = two_sum_(m1, -p2)
    c, c1 = two_sum_(n1, n2); c2, c3 = two_sum_(c, -e2)
    g, h = two_sum_(d, m2); h2, w = two_sum_(h, c2); g1, g2 = two_sum_(g, h2)
    return g1, g2, w, (x1 == 0) & (c1 == 0) & (c3 == 0)
end

# The general form: a four-word value minus q*(bh + bl), as four exact words,
# by four distillation passes over the seven terms and one renormalization.
@inline function _resid4(a1::F, a2::F, a3::F, a4::F, bh::F, bl::F, q::F) where {F}
    p1, e1 = two_prod(q, bh); p2, e2 = two_prod(q, bl)
    s, t1 = two_sum_(a1, -p1); s, t2 = two_sum_(s, a2); s, t3 = two_sum_(s, -p2)
    s, t4 = two_sum_(s, -e1); s, t5 = two_sum_(s, a3); s, t6 = two_sum_(s, -e2); s, t7 = two_sum_(s, a4)
    r, u1 = two_sum_(t1, t2); r, u2 = two_sum_(r, t3); r, u3 = two_sum_(r, t4)
    r, u4 = two_sum_(r, t5); r, u5 = two_sum_(r, t6); r, u6 = two_sum_(r, t7)
    w, v1 = two_sum_(u1, u2); w, v2 = two_sum_(w, u3); w, v3 = two_sum_(w, u4)
    w, v4 = two_sum_(w, u5); w, v5 = two_sum_(w, u6)
    z, y1 = two_sum_(v1, v2); z, y2 = two_sum_(z, v3); z, y3 = two_sum_(z, v4); z, y4 = two_sum_(z, v5)
    w, z = two_sum_(w, z); r, w = two_sum_(r, w); s, r = two_sum_(s, r)
    r, w = two_sum_(r, w); w, z = two_sum_(w, z)
    return s, r, w, z, (y1 == 0) & (y2 == 0) & (y3 == 0) & (y4 == 0)
end

# The nearest pair of g1 + g2 + g3 + g4: hi = RN(sum), lo = RN(sum - hi).
# g1, g2, g3 are exact. g4 is exact when `exact4`, and otherwise carries a
# relative error below 2^(13 - p). `ok` is false where either rounding is not
# certain. `t` has the sign of the part of the sum that `lo` dropped.
@inline function _dr_pair(g1::F, g2::F, g3::F, g4::F, exact4::Bool) where {F}
    lo, e = two_sum_(g2, g3)
    t = e + g4
    exact = (e == 0) & (g4 == 0) | exact4 & ((e == 0) | (g4 == 0))
    tb = t * (1 + _dr_two(F, 13 - _dr_p(F)))
    oklo = (g4 == 0) | (lo + tb == lo)
    okhi = (g1 + lo == g1) & ((t == 0) & exact | (g1 + lo * (1 + 2eps(F)) == g1))
    return g1, lo, oklo & okhi, t
end

@inline _dr_below(rh, rl, bh, bl) = (rh < bh) | ((rh == bh) & (rl < bl))
```

Why `_dr_pair` is right. The sum is `g1 + τ` with `τ = g2 + g3 + g4`, and
`lo = RN(g2 + g3)` with exact error `e`, so `τ = lo + e + g4`.

- *Low word.* With `g4 == 0`, `lo` is the correctly rounded `τ` by the
  definition of `two_sum`. Otherwise `lo + tb == lo` shows that a value of
  magnitude at least `|e + g4|` leaves `lo` unchanged, so `RN(τ) = lo`.
- *High word.* `g1 + lo == g1` shows `lo` is inside the rounding interval of
  `g1`. If the dropped part is exactly zero that settles it, ties included,
  because the existing `_nearest_pair` also keeps an even `g1` on a tie. If it is
  not zero, `τ` lies between `lo` and its neighbour away from zero, and the
  second test shows that neighbour is inside the interval too.
- A rejected case costs time only; it goes to the next tier.

The multi-step driver, for magnitudes `a = (ah, al)` and `b = (bh, bl)`:

```julia
# `up`: the caller wants the quotient one above the truncated one whenever the
# remainder is nonzero (RoundUp with equal signs, RoundDown with unequal ones).
# Returns (qh, ql, rh, rl, ok): quotient pair, remainder pair, certificate.
@noinline function _dr_steps(ah::F, al::F, bh::F, bl::F, up::Bool, wantq::Bool) where {F}
    r1, r2, r3, r4 = ah, al, zero(F), zero(F)
    Q1 = zero(F); Q2 = zero(F); Q3 = zero(F); QR = zero(F); n = 0
    bad = (zero(F), zero(F), zero(F), zero(F), false)
    lim = _dr_two(F, _dr_p(F) - 4); shrink = 1 - _dr_two(F, 5 - _dr_p(F))
    qf = r1 / bh
    while qf >= lim                      # each pass removes p - 5 quotient bits
        n += 1
        n > 100 && return bad
        q = floor(qf * shrink)           # an integer that underestimates
        ok = false
        if n == 1
            g1, g2, g3, ok = _resid2(r1, r2, bh, bl, q)
            ok && ((r1, r2, r3, r4) = (g1, g2, g3, zero(F)))
        end
        if !ok
            r1, r2, r3, r4, ok = _resid4(r1, r2, r3, r4, bh, bl, q)
        end
        (ok & (r1 >= 0)) || return bad
        n == 1 ? (Q1 = q) : n == 2 ? (Q2 = q) : n == 3 ? (Q3 = q) : (QR += q)
        qf = r1 / bh
    end
    q = floor(qf) + up
    local rh, rl
    edge = false
    for attempt in 1:2                   # the trial quotient is off by at most one
        g1, g2, g3, g4, ok = _resid4(r1, r2, r3, r4, bh, bl, q)
        rh, rl, ok2, t = _dr_pair(g1, g2, g3, g4, true)
        (ok & ok2) || return bad
        up && ((rh, rl, t) = (zero(F) - rh, -rl, -t))   # a zero stays +0
        if (rh == bh) & (rl == bl) & (t < 0)
            edge = true                  # below b, but rounds to b
            break
        end
        if rh < 0
            q += up ? one(F) : -one(F)
        elseif !_dr_below(rh, rl, bh, bl)
            q += up ? -one(F) : one(F)
        else
            break
        end
        attempt == 2 && return bad
    end
    if edge
        b = DoubleFloat{F}(bh, bl)
        lower = _bounded_remainder(b, b)
        rh, rl = HI(lower), LO(lower)
    end
    wantq || return (zero(F), zero(F), rh, rl, true)
    n == 0 && return (q, zero(F), rh, rl, true)
    s, t = two_sum_(Q1, n >= 2 ? Q2 : q)  # the quotient is the sum of the trial integers
    n == 1 && return (s, t, rh, rl, true)
    t, u = two_sum_(t, n >= 3 ? Q3 : q)
    n >= 4 && (QR += q)
    tail = n == 3 ? q : n >= 4 ? QR : zero(F)
    s, t = two_sum_(s, t); t, u = two_sum_(t, u); s, t = two_sum_(s, t)
    qh, ql, ok3, _ = _dr_pair(s, t, u, tail, n <= 3)
    return (qh, ql, rh, rl, ok3)
end
```

Points an implementer must keep:

- **`two_prod(q, ·)` is exact for every finite input** because `q` is an
  integer: the product is a multiple of the smallest subnormal, so its rounding
  error is representable. No underflow guard is needed on the products.
- **All sums are error-free**, so a certificate is the only thing that can
  fail. The guard `|HI(x)| ≤ floatmax·2^-2p` and a finite `qf` keep every
  intermediate finite: a trial quotient is at most `qf`, its product with the
  divisor is within a rounding of the running remainder, and that never
  exceeds `|x|`. So the sums are `two_sum_`, without the public `two_sum`'s
  test for a non-finite sum (about thirty tests a pass), and the quotient has
  no bound below infinity. With Float32 words `floatmax·2^-2p` is 2^80, and
  the earlier bound `qf < floatmax·2^-2p` sent every larger quotient to the
  limb kernel.
- **Non-final passes underestimate** (`shrink`), so the running remainder stays
  nonnegative and the quotient is a sum of positive integers.
- **The running remainder needs up to four words.** It is a multiple of the last
  bit of `q·b` and spans about `2p + 6` bits; `_resid4` keeps it exact.
- **The `edge` case.** The exact remainder is below `|y|` but its nearest pair
  equals `|y|`. The existing code returns the pair next below `|y|`
  (`_bounded_remainder`); the kernel does the same. `t < 0` proves the exact
  value is below, since `t` is the exact sign of what the pair rounding dropped.
- **Zeros.** The low word of every result gets `+ zero(F)` so a zero low word is
  `+0.0`, as `_nearest_pair` produces. A zero quotient or remainder takes the
  sign the existing code gives it (`copysign` by `quotient_negative` and
  `remainder_negative`).

The entry point for the quotient alone, which `cld`, `fld` and `div` use:

Three tiers, each returning only what it can prove, then the exact residual
(`_div_resid`). The second and third were added on 2026-12-08; entry 1
describes the first and the earlier form of the second.

- **First tier, `_div_exact`, inlined.** One division of the high words
  settles the integer part for a quotient below `_dr_qmax` that is not close
  to an integer.
- **Second tier, in `_div_wide`.** The pair quotient `z`, within
  `2^(8-2p) zh` of the exact quotient, for `qf < 2^(2p-10)`. Its integer part
  is taken without a branch on whether `zh` is an integer: for quotients of
  2^49 to 2^61 it is one about half the time, and that branch was
  mispredicted. The first division is passed in (`qf`), so the pair quotient
  costs one more division, and it is the core's formula written out, with no
  guarded operator in front.
- **Third tier, same function, for `qf >= _dr_qmax`.**
  `delta = (a - z b) / bh` from the residual of the pair quotient, so that
  `Q = zh + zl + delta` within `eps3 = 2^(10-3p) zh`. The identity
  `Q = z + (a - z b) / b` is exact. The residual is a sum of eight terms: the
  five large ones are added without error, and the three small ones, the
  division by `bh` alone and the rounded tail cost less than `2^(6-3p) zh`.
  `zh` is an integer here. With `l1 + l2 = zl + delta` exactly:
  `|l1| < 2^(p-2)` gives the low word `floor(l1)` unless `l1 + l2` is within
  `eps3` of an integer; `|l1| >= 2^(p+2)` gives the low word `l1` unless `l2`,
  widened by `1 + eps3`, could change its rounding (taking the integer part
  and a directed step move the quotient by at most 1); `zh` is the high word
  if the low part, widened the same way, leaves it in place. Between the two
  ranges of `l1` (four binades of the quotient), and wherever a test fails,
  the exact residual decides.

`_div_exact` must stay small and inlined, with exactly one call out of line
behind it. With the second tier inlined, or with a second out-of-line call
site, the first tier took 4.7 ns in place of 1.3. No special-value test is
needed in front. A NaN, a zero `x`, or a zero or infinite `y` makes `qf`
zero, infinite or NaN; each fails every tier and reaches `_quotrem` through
`_quotrem_fast`. The lower bound on `|x|` in the third tier keeps what
underflow, or a device that flushes subnormal numbers, can remove from the
residual far below `eps3`, so the tier needs no `_dr_flush_safe` test.

```julia
@noinline _div_resid(x, y, mode) = first(_quotrem_fast(x, y, mode, true))

@inline function _div_exact(x::T, y::T, mode) where {T<:_DivremPair}
    F = _dr_word(T)
    xh, yh = HI(x), HI(y)
    qf = abs(xh) / abs(yh)
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    q = floor(qf); frac = qf - q; d = qf * _dr_two(F, 3 - _dr_p(F))
    if (qf < _dr_qmax(F)) & (frac > d) & (1 - frac > d)
        q += up
        return _dr_pack(T, qneg ? -q : q, zero(F))
    end
    return _div_wide(x, y, mode, qf)
end

@noinline _div_wide(x::T, y::T, mode, qf) where {T<:_DivremPair} = _div_wide_words(x, y, mode, qf)

# `qf` is the quotient of the high-word magnitudes, from the caller.
@inline function _div_wide_words(x::T, y::T, mode, qf) where {T<:_DivremPair}
    F = _dr_word(T); p = _dr_p(F)
    xh, xl = HILO(x); yh, yl = HILO(y)
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    big = floatmax(F) * _dr_two(F, -2p)
    ah, al = signbit(xh) ? (-xh, -xl) : (xh, xl)
    bh, bl = signbit(yh) ? (-yh, -yl) : (yh, yl)
    ((qf >= 1) & (qf < big) & (ah <= big)) || return _div_resid(x, y, mode)
    p1 = qf * bh; e1 = fma(qf, bh, -p1)                # `div_pair_core`, its first division given
    zh, zl = two_hilo_sum_(qf, fma(-qf, bl, ((ah - p1) - e1) + al) / bh)
    if qf < _dr_two(F, 2p - 10)
        fh = floor(zh); int = fh == zh
        fl = ifelse(int, floor(zl), zero(F))
        frac = ifelse(int, zl - fl, (zh - fh) + zl)
        d = zh * _dr_two(F, 8 - 2p) + ifelse(int, zero(F), _dr_two(F, 2 - p))
        if (frac > d) & (1 - frac > d)
            h, l = two_sum_(fh, fl + up)
            return _dr_pack(T, qneg ? -h : h, (qneg ? -l : l) + zero(F))
        end
    end
    ((qf >= _dr_qmax(F)) & (ah >= floatmin(F) * _dr_two(F, 3p + 8))) || return _div_resid(x, y, mode)
    p1 = zh * bh; e1 = fma(zh, bh, -p1)
    p2 = zh * bl; e2 = fma(zh, bl, -p2)
    p3 = zl * bh; e3 = fma(zl, bh, -p3)
    s, t1 = two_sum_(ah - p1, al); s, t2 = two_sum_(s, -e1); s, t3 = two_sum_(s, -p2); s, t4 = two_sum_(s, -p3)
    dl = (s + ((((t1 + t2) + (t3 + t4)) - (e2 + e3)) - zl * bl)) / bh
    l1, l2 = two_sum_(zl, dl)
    eps3 = zh * _dr_two(F, 10 - 3p)
    c = 1 + 4eps(F)
    m = (abs(l1) + 2 + eps3) * c
    okhi = (zh >= _dr_two(F, p)) & (zh + m == zh) & (zh - m == zh)
    a1 = abs(l1)
    if a1 < _dr_two(F, p - 2)
        fl = floor(l1); frac = (l1 - fl) + l2
        dA = eps3 + _dr_two(F, 2 - p)
        if okhi & (frac > dA) & (1 - frac > dA)
            lo = fl + up
            return _dr_pack(T, qneg ? -zh : zh, (qneg ? -lo : lo) + zero(F))
        end
    elseif a1 >= _dr_two(F, p + 2)
        m2 = (abs(l2) + 1 + eps3) * c
        if okhi & (l1 + m2 == l1) & (l1 - m2 == l1)
            return _dr_pack(T, qneg ? -zh : zh, (qneg ? -l1 : l1) + zero(F))
        end
    end
    return _div_resid(x, y, mode)
end
```

The remainder, with the quotient on request (entry 4 explains the directed
modes and the details). `_quotrem_fast_words` is the inlined part and is the
whole computation for a quotient below `_dr_qmax`. Its residual is shorter
than `_resid2`, which the general route keeps:

- `d = ah - q bh` is one `fma`. For `q = 0` it is `ah`. Otherwise `ah >= bh`,
  the exact value is a multiple of the last place of `bh`, and it is
  representable when its magnitude is below `2^p` of that place. Rounding is
  monotone, so a returned `|d| <= bh` proves it; the test runs on every call.
  With the truncated trial quotient the exact value lies in `(-bh/16, bh)`,
  so the test can fail only for a directed quotient taken one too high.
- `al - q bl` is `t + te - e`: `t, te` from one `two_sum_` with `RN(q bl)`,
  and `e` the error of that product, exact because `q` is an integer.
- The pair is `rh = RN(d + t)`, `rl = RN(g + w)`, with `g` the error of `rh`
  and `w = te - e`. It is accepted when `w` is exact (`we == 0`) and the
  neighbour of `rl` away from zero leaves `rh` in place. A tie, or an inexact
  `w`, goes to the general route.
- The directed quotient one above the truncated one needs `|x| >= |y|`
  (`qf >= 1`): below it `ah` can have bits under the last place of `bh`.
- No overflow guard: `q bh` is within a factor of two of `ah`, and the `fma`
  rounds only the difference.
- The sums are `two_sum_`, the branch-free form. The public `two_sum` tests
  for a non-finite sum, which cost about 2 ns here.

Four exact words in place of seven, and 3 error-free transforms and one
rounding test in place of 10 and `_dr_pair`. The accepted pair is stored with
`_dr_pack` (`unsafe_double`, `unsafe_gpudouble`): the test has proved it
normalized, and the constructor `T(hi, lo)` would normalize it again, a
`two_sum` with its tests on every call. On a device that flushes subnormal numbers the tier holds
under the condition of `_dr_flush_safe`, as the general route does: every
word it forms is a multiple of the last place of an operand's last nonzero
word.

```julia
@inline _dr_qmax(::Type{F}) where {F} = _dr_two(F, _dr_p(F) - 4)

@inline function _quotrem_fast_words(x::T, y::T, mode, wantq::Bool) where {T<:_DivremPair}
    F = _dr_word(T)
    xh, xl = HILO(x); yh, yl = HILO(y)
    ax, ay = abs(xh), abs(yh)
    qf = ax / ay
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    ah, al = xneg ? (-xh, -xl) : (xh, xl)
    bh, bl = yneg ? (-yh, -yl) : (yh, yl)
    if (qf < _dr_qmax(F)) & (ax > 0) & (ay < F(Inf)) & (!up | (qf >= 1))
        q = floor(qf) + up
        d = fma(-q, bh, ah)
        p = q * bl; e = fma(q, bl, -p)
        t, te = two_sum_(al, -p)
        w, we = two_sum_(te, -e)
        rh, g = two_sum_(d, t)
        rl = g + w
        ok = (abs(d) <= bh) & (we == 0) & (rh + rl * (1 + 2eps(F)) == rh)
        rh, rl = up ? (zero(F) - rh, -rl) : (rh, rl)
        if ok & (rh >= 0) & _dr_below(rh, rl, bh, bl)
            return _dr_pack(T, qneg ? -q : q, zero(F)), _dr_pack(T, rneg ? -rh : rh, (rneg ? -rl : rl) + zero(F))
        end
    end
    return _quotrem_general_words(x, y, mode, wantq, qf)
end

# Every finite case: one pass with the general residual for a quotient below
# `_dr_qmax`, the multi-step driver above it, and `_quotrem` where a
# certificate fails or an operand is zero, not finite, or near overflow.
@noinline function _quotrem_general_words(x::T, y::T, mode, wantq::Bool, qf) where {T<:_DivremPair}
    F = _dr_word(T)
    xh, xl = HILO(x); yh, yl = HILO(y)
    ax, ay = abs(xh), abs(yh)           # qf is ax / ay, from the caller
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    ah, al = xneg ? (-xh, -xl) : (xh, xl)
    bh, bl = yneg ? (-yh, -yl) : (yh, yl)
    if (qf < _dr_qmax(F)) & (ax > 0) & (ay < F(Inf))
        q = floor(qf) + up
        g1, g2, g3, ok = _resid2(ah, al, bh, bl, q)
        rh, rl, ok2, _ = _dr_pair(g1, g2, g3, zero(F), true)
        rh, rl = up ? (zero(F) - rh, -rl) : (rh, rl)
        if ok & ok2 & (rh >= 0) & _dr_below(rh, rl, bh, bl)
            return T(qneg ? -q : q, zero(F)), T(rneg ? -rh : rh, (rneg ? -rl : rl) + zero(F))
        end
    end
    big = floatmax(F) * _dr_two(F, -2 * _dr_p(F))
    ((ax <= big) & (ax > 0) & (ay < F(Inf)) & (qf < F(Inf))) || return _quotrem(x, y, mode)
    qh, ql, rh, rl, ok = _dr_steps(ah, al, bh, bl, up, wantq)
    ok || return _quotrem(x, y, mode)
    return T(qneg ? -qh : qh, (qneg ? -ql : ql) + zero(F)), T(rneg ? -rh : rh, (rneg ? -rl : rl) + zero(F))
end
```

```julia
@inline _quotrem_fast(x::DoubleFloat{F}, y::DoubleFloat{F}, mode, wantq::Bool) where {F} =
    _quotrem_fast_words(x, y, mode, wantq)
```

#### H.2 Double32: the exact work in one `Float64`

Most Double32 pairs fit one `Float64` exactly. These methods are more
specific than the generic ones above and fall back to them. `_pair32` is in
component I. Entries 6 and 9 give the reasoning.

The quotient alone. With `a` and `b` the pair values in Float64,
`qh = RN(a / b)`, the residual `a - qh b` is exact in one `fma`, and
`ql = RN(r / b)`, so `Q = qh + ql` within `2^-104 qh`: enough for any
quotient two Float32 pairs can have. The integer `N = floor(Q) + up` is one
Float64 word for `Q < 2^52`, two words above that, or two words known within
`u = 1 + 2^-102 qh` once `|ql| >= 2^54`, where every neighbour of `ql` is an
integer. `h, l` is the nearest Float32 pair of `N`: `l` is certain when the
error of the sum and `u`, doubled, do not move its rounding, and `h` by the
test of `_quotrem_fast_words`. A pair that does not fit a Float64 takes the
generic tiers on its Float32 words (`_div_wide_words`). On a CUDA device the
extension's overlay of `_div_exact` runs the carrier's kernel instead, so no
Float64 reaches the device.

```julia
@inline function _div_exact(x::Double32, y::Double32, mode)
    xh, yh = HI(x), HI(y)
    qf = abs(xh) / abs(yh)
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    q = floor(qf); frac = qf - q; d = qf * Float32(0x1p-21)
    if (qf < Float32(0x1p20)) & (frac > d) & (1 - frac > d)      # first tier, Float32
        q += up
        return unsafe_double(Float32, qneg ? -q : q, 0.0f0)
    end
    return _div_wide(x, y, mode, qf)
end

@noinline function _div_wide(x::Double32, y::Double32, mode, qf)
    xh, xl = Float64(HI(x)), Float64(LO(x)); yh, yl = Float64(HI(y)), Float64(LO(y))
    a, ea = two_sum_(xh, xl); b, eb = two_sum_(yh, yl)             # exact iff ea == eb == 0
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    a = abs(a); b = abs(b)
    qh = a / b
    ((ea == 0) & (eb == 0)) || return _div_wide_words(x, y, mode, qf)
    ((qh >= 1) & (qh < Inf)) || return _div_resid(x, y, mode)
    ql = fma(-qh, b, a) / b
    e3 = qh * 0x1p-102
    fh = floor(qh)
    if fh != qh                                   # Q below 2^52: one word holds the integer
        frac = (qh - fh) + ql; d = e3 + 0x1p-50
        ((frac > d) & (1 - frac > d)) || return _div_resid(x, y, mode)
        return _pair32(qneg ? -(fh + up) : fh + up)
    end
    aql = abs(ql)
    if aql < 0x1p50
        fl = floor(ql); frac = ql - fl; d = e3 + 0x1p-50
        ((frac > d) & (1 - frac > d)) || return _div_resid(x, y, mode)
        nl = fl + up; u = 0.0
    elseif aql >= 0x1p54
        nl = ql; u = 1 + e3
    else
        return _div_resid(x, y, mode)
    end
    h = Float32(qh)
    rs, re = two_sum_(qh - Float64(h), nl)
    l = Float32(rs)
    w = 2 * (abs(re) + u)
    ok = (Float32(rs + w) == l) & (Float32(rs - w) == l) & (h + l * (1 + 2eps(Float32)) == h) & (abs(h) < Inf32)
    ok || return _div_resid(x, y, mode)
    return unsafe_double(Float32, qneg ? -h : h, (qneg ? -l : l) + 0.0f0)
end
```

```julia
@inline function _quotrem_fast(x::Double32, y::Double32, mode, wantq::Bool)
    xh, xl = Float64(HI(x)), Float64(LO(x)); yh, yl = Float64(HI(y)), Float64(LO(y))
    a, ea = two_sum_(xh, xl); b, eb = two_sum_(yh, yl)
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    aa, bb = abs(a), abs(b)
    qf = aa / bb
    if (ea == 0) & (eb == 0) & (qf < 0x1p49) & (aa > 0) & (bb < Inf) & (!up | (qf >= 1))
        q = floor(qf) + up
        r = fma(-q, bb, aa); r = up ? 0.0 - r : r
        if !((r >= 0) & (r < bb))                      # trial quotient off by one
            q += (r < 0) == up ? 1.0 : -1.0
            r = fma(-q, bb, aa); r = up ? 0.0 - r : r
        end
        if (r >= 0) & (r < bb)
            R = _pair32(rneg ? -r : r)
            # r < |y| exactly, so its pair is at most |y|: only equality is out of bounds
            (abs(HI(R)) == abs(HI(y))) && return _pair32(qneg ? -q : q), _bounded_remainder(R, y)
            return _pair32(qneg ? -q : q), R
        end
    end
    return _quotrem_fast_words(x, y, mode, wantq)      # the generic kernel above
end
```

#### H.3 The `Base` methods

```julia
const _FastDivrem = Union{Float32,Float64}

Base.div(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:_FastDivrem} =
    _div_exact(x, y, mode)
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundToZero, false))
Base.mod(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundDown, false))
Base.divrem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    _quotrem_fast(x, y, RoundToZero, true)
Base.divrem(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:_FastDivrem} =
    _quotrem_fast(x, y, mode, true)
Base.fldmod(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    _quotrem_fast(x, y, RoundDown, true)
```

`fld` and `cld` reach `div` with `RoundDown` and `RoundUp`. The existing
methods for `F<:IEEEFloat` stay and serve `Float16`, for which
`_quotrem_fast` is `_quotrem`. The `GPUDouble32` methods run the generic
kernel on Float32 words (see the implementation record).

`rem` with a rounding mode:

```julia
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}, ::RoundingMode{:Down}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundDown, false))
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}, ::RoundingMode{:Up}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundUp, false))

function Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}, ::RoundingMode{:Nearest}) where {F<:IEEEFloat}
    q, r = _quotrem_fast(x, y, RoundToZero, true)
    (isfinite(HI(r)) & isfinite(HI(y)) & !iszero(HI(r))) || return r
    ax, ay = abs(x), abs(y)
    rh, rl = HILO(abs(r))
    bh, bl = HILO(ay)
    th = rh + rh
    isfinite(th) || return _rem_away(x, ax, ay)
    d = HI(unsafe_double(F, th, rl + rl) - ay)             # 2|r| - |y|, approximately
    tol = bh * ldexp(one(F), 8 - 2 * precision(F))
    d < -tol && return r
    d > tol && return _rem_away(x, ax, ay)
    hh, hl = bh * F(0.5), bl * F(0.5)                      # at or next to a tie
    (hh + hh == bh) & (hl + hl == bl) || return _rem_nearest_exact(x, y)
    s = last(_quotrem_fast(ax, unsafe_double(F, hh, hl), RoundToZero, false))
    if iszero(HI(s))
        return _quotient_odd(ax, ay, q) ? _rem_away(x, ax, ay) : r
    end
    return HI(s) < hh * F(0.5) ? _rem_away(x, ax, ay) : r
end

# |x| - (q + 1)|y| as the kernel forms it, with the sign of -x.
@inline function _rem_away(x::DoubleFloat{F}, ax::DoubleFloat{F}, ay::DoubleFloat{F}) where {F<:IEEEFloat}
    z = last(_quotrem_fast(ax, ay, RoundUp, false))
    return signbit(HI(x)) ? -z : z
end
```

The result is the truncating remainder `r` or the remainder for the
quotient one further from zero. Both come from the kernel, each the nearest
pair of its exact value; the second must not be formed from the first,
which has been rounded. Next to a tie, with `h = |y|/2` and
`|x| = k·h + s`: `s` is zero exactly at a tie, next to zero when `|r|` is
above `h`, and next to `h` when it is below. At a tie `_quotient_odd` reads
the parity of the quotient from its high word when it is below `2^p`, and
otherwise from the remainder against `2|y|`. `_rem_nearest_exact` (rational
arithmetic) serves a divisor whose half is not a pair.

This component does not depend on the others except for `_pair32` and the
pair quotient `x / y` inside `_div_wide`, whose results components A to G do
not change. It was verified on its own (entries 1 to 10) and is not part of
the merged run below.

### I. Double32 through `Float64` and Double64 (`src/elementary/double32.jl`)

Three conversions, each for one situation. They are not interchangeable.
`_pair32` is defined in `src/arith/operators.jl`, next to `inv`, which is
called while the package loads.

```julia
# 1. An exactly known Float64 value to its nearest Double32 pair. Exact
#    rounding of both words; used where the value is the mathematical result
#    (quotients and remainders in H, the reciprocal in entry 22).
@inline _pair32(v::Float64) =
    (h = Float32(v); _nearest_pair(Float32, h, Float32(v - Float64(h))))

# 2. A Double32 with a finite nonzero head to the Double64 of the same value.
@inline _double32_widen(x::Double32) =
    unsafe_double(Float64, two_hilo_sum_(Float64(HI(x)), Float64(LO(x)))...)

# 3. A Double64 function result to a Double32, by two conversions. Valid for
#    a finite result that is not a negative zero (decision 1).
@inline function _double32_narrow_plain(y::Double64)
    h, l = HILO(y)
    r = Float32(h)
    a = (h - Float64(r)) + l
    lo = Float32(a)
    s = r + lo
    return unsafe_double(Float32, s, (lo - (s - r)) + 0.0f0)
end
```

The route that uses 2 and 3, and the arguments each function admits to 3:

```julia
@inline _double32_plain_range(f, h) = false           # no method: exact narrowing
@inline _double32_plain_range(::Union{typeof(log10),typeof(log),typeof(log2)}, h) =
    (zero(h) < h) & (h < Inf32)
@inline _double32_plain_range(::typeof(exp), h) = (-150.0f0 <= h) & (h <= 88.5f0)
@inline _double32_plain_range(::typeof(cos), h) = abs(h) <= 4.0f0
@inline _double32_plain_range(::Union{typeof(sin),typeof(tan)}, h) =
    (zero(h) < abs(h)) & (abs(h) <= 4.0f0)
@inline _double32_plain_range(::typeof(asinh), h) = (zero(h) < abs(h)) & (abs(h) < Inf32)

# f evaluated in Double64 for a Double32 argument.
@inline function _double32_widened(f::F, x::Double32) where {F}
    h = HI(x)
    _ordinary_bits(h) || return Double32(f(Double64(x)))      # zero, infinity, NaN: as now
    y = f(_double32_widen(x))
    return _double32_plain_range(f, h) ? _double32_narrow_plain(y) : Double32(y)
end
```

The three places that evaluate a function in Double64 call it:

```julia
# src/elementary/double32.jl
@inline function _double32_fallback(f, x)
    h, l = HILO(x)
    if any(g -> f === g, (expm1, log1p, atan, tan, sinh, tanh)) && (iszero(h) & iszero(l))
        return x
    end
    return _double32_widened(f, x)
end
# in `_double32_exp_fallback`, the last line becomes
    return _double32_widened(exp, x)

# src/elementary/widened.jl (the generic method stays for the other pair types)
@inline (k::_WidenedScalar)(x::Double32) = _double32_widened(k.operation, x)
```

Rules:

- **The admission is on the argument.** Every form that tested the result
  after the kernel lost the gain (entry 23).
- **A range must exclude** every argument whose result can be a negative
  zero, infinite, NaN, or beyond `floatmax(Float32)`. Subnormal results and
  subnormal low words need no exclusion. Each range above was measured
  (entries 23, 25, 26, 28, 31, 33).
- **`+ 0.0f0` in the split is required**; it turns a `-0.0f0` low word into
  the `+0.0f0` the exact narrowing stores.
- **`_double32_widen` is wrong for a negative zero** (the two-sum gives
  `+0.0`), which is why `_ordinary_bits(h)` comes first.
- `_pair32` must not be replaced by the plain split, and
  `Double32(::Float64)` must not be used in its place on a hot path (4 ns;
  entry 6).

### J. Unguarded kernels inside elementary functions

Where the argument range makes every intermediate an ordinary number, the
scalar operators' guards cannot fail, and the bare kernels of
`src/arith/batchops.jl` (`_batch_add`, `_batch_sub`, `_batch_mul`,
`_batch_div`, `_batch_square`, `_batch_sqrt`) return the same words. With
component D, `_batch_mul` is the product kernel itself.

```julia
# src/elementary/trig.jl (the generic method stays for the other word types)
@inline function sincos_circle(x::Double64)
    idx = index_npio32(x)
    rest = x - npio32[idx]
    sin_part = sin_npio32[idx]
    cos_part = cos_npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    s = _batch_add(_batch_mul(sin_part, cos_rest), _batch_mul(cos_part, sin_rest))
    c = _batch_sub(_batch_mul(cos_part, cos_rest), _batch_mul(sin_part, sin_rest))
    return s, c
end

@inline _tan_circular_ratio(x::Double64, s, c) =
    (t = _batch_div(s, c); signbit(x) ? -t : t)

# src/elementary/archyperbolic.jl
@inline function _asinh_radical(x::Double64)
    isnan(x) && return x
    ax = abs(x)
    h = HI(ax)
    if (0x1p-400 <= h) & (h < 0x1p53)
        one64 = Double64(1.0)
        x2 = _batch_square(ax)
        u = _batch_add(ax, _batch_div(x2, _batch_add(one64, _batch_sqrt(_batch_add(one64, x2)))))
        return copysign(log1p(u), x)
    end
    x2 = square(ax)
    u = ax + x2 / (1.0 + sqrt(1.0 + x2))
    return copysign(log1p(u), x)
end
```

The `_batch_*` functions are looked up when these methods are first compiled,
so the include order of the files does not matter. Entries 34 and 36 give the
ranges and the reasoning. The Double32 `tan` and `asinh` reach these through
component I and gain from both (entries 31 and 33).

### K. The far-magnitude exit of `hypot` (`src/arith/totals.jl`, decision 2)

```julia
@inline _hypot_far(::Type{F}) where {F<:IEEEFloat} = ldexp(one(F), cld(3precision(F) + 8, 2) + 1)   # 2^41 for Float32
@inline _hypot_low(::Type{F}) where {F<:IEEEFloat} = ldexp(one(F), 2precision(F) + 4)               # 2^52 for Float32

@inline function _hypot_words(divide::D, multiply::M, add::A, xh::F, xl::F, yh::F, yl::F) where {D,M,A,F<:IEEEFloat}
    (isinf(xh) || isinf(yh)) && return F(Inf), zero(F)
    (isnan(xh) || isnan(yh)) && return F(NaN), zero(F)
    signbit(xh) && ((xh, xl) = (-xh, -xl))
    signbit(yh) && ((yh, yl) = (-yh, -yl))
    if _less_words(xh, xl, yh, yl)
        xh, xl, yh, yl = yh, yl, xh, xl
    end
    iszero(yh) && return xh, iszero(xl) ? zero(F) : xl
    # y far below x and the low word of x not far below its head:
    # the correction x·(y/x)²/2 is under an eighth of a unit of the low word.
    (yh * _hypot_far(F) < xh) & (abs(xl) * _hypot_low(F) >= xh) && return xh, xl
    rh, rl = divide(yh, yl, xh, xl)
    th, tl = multiply(rh, rl, rh, rl)
    sh, sl = sqrt_w(add(one(F), zero(F), th, tl)...)
    return multiply(xh, xl, sh, sl)
end
```

Only the marked line is new. Entry 35 gives the derivation.

## The merged form, verified and timed

The entries verify each fix against the current code one at a time. To check
that the components work together, components A to G, I, J and K were
applied at once to a copy of the package, on top of component D, and compared
with a reference copy that has component D only (the reference for
"unchanged results" once decision 3 is in).

**Results.** 44 operations, 30 of them also with subnormals flushed to zero
(`set_zero_subnormals(true)`): `+`, `-`, `*`, `/` on two pairs; the eight
pair-and-word and word-and-pair forms; `inv`, `sqrt`, `hypot`; and `sin`,
`cos`, `sincos`, `tan`, `asinh` for both types, with `log10`, `log`, `log2`
and `exp` for Double32. Arithmetic ran on 150,196 operand pairs per type:
exponents over the whole range, sums and differences that cancel exactly or
in all but the last place, products and quotients at both ends of the range,
operands of nearby and of very different size, a word equal to plus or minus
the pair's head, and every combination of fourteen special values. The
functions ran on 117,000 to 140,000 arguments each. **Every result had the
same words in both copies: 0 mismatches in all 44 comparisons, and 0 in the
30 flush-mode comparisons.** (The plain narrowing of component I can differ
at a rounding tie; none occurred.)

Two things the merged run changed in the components, both recorded above:
the `_word` forms of the cold exits (component C), and the out-of-line
`_inv_rare` (component E).

**Times** of the merged copy, nanoseconds per call on the benchmark rows.
"Reference" is the copy with component D only, so its product rows already
have the symmetric kernel.

| Operation and inputs | 1.12 | 2.0 now | Reference | Merged |
|----------------------|------|---------|-----------|--------|
| Double64 `+`, 0.5 to 2 / exact cancellation | 2.24 / 2.24 | 2.12 / 7.00 | 2.13 / 7.02 | 2.05 / 2.02 |
| Double64 `-`, 0.5 to 2 / exact cancellation | 2.21 / 2.21 | 2.16 / 7.08 | 2.16 / 7.06 | 2.00 / 2.14 |
| Double64 `*`, 0.5 to 2 / wide / overflow / underflow | 1.61 / 1.60 / 6.54 / 1.60 | 2.34 / 2.31 / 7.76 / 12.01 | 1.15 / 1.15 / 5.46 / 10.0 | 0.85 / 0.86 / 1.47 / 0.99 |
| Double64 `/`, 0.5 to 2 / wide / overflow | 1.97 / 1.97 / 6.26 | 2.60 / 2.60 / 9.82 | 2.69 / 2.70 / 9.81 | 1.61 / 1.61 / 1.54 |
| Double64 `x + 1.5`, `x - 1.5` | 1.92 / 1.92 | 2.34 / 2.34 | 2.34 / 2.35 | 1.78 / 1.78 |
| Double64 `x * 1.5`, `x / 1.5` | 1.51 / 2.06 | 4.42 / 3.15 | 4.42 / 3.17 | 0.70 / 1.54 |
| Double64 `inv`, 0.1 to 2 / wide | 3.56 / 3.56 | 4.24 / 4.26 | 4.25 / 4.25 | 3.16 / 3.14 |
| Double64 `hypot`, 0.5 to 2 / wide | 16.3 / 21.5 | 15.4 / 21.7 | 15.0 / 21.0 | 12.4 / 3.6 |
| Double64 `tan`, 0.6 to 1.5 / -6.2 to 6.2 | 85.1 / 103.0 | 93.3 / 108.7 | 88.9 / 104.5 | 79.2 / 95.8 |
| Double64 `asinh`, -5 to 5 / -64 to 64 | 74.9 / 75.1 | 79.8 / 81.1 | 79.7 / 81.1 | 62.5 / 64.9 |
| Double32 `+`, 0.5 to 2 / exact cancellation | 2.06 / 2.05 | 2.12 / 5.97 | 2.13 / 5.99 | 2.09 / 2.21 |
| Double32 `-`, 0.5 to 2 / exact cancellation | 2.04 / 2.04 | 2.08 / 6.03 | 2.13 / 6.05 | 2.07 / 2.28 |
| Double32 `*`, 0.5 to 2 / wide / overflow / underflow | 1.42 / 1.45 / 3.98 / 17.73 | 1.60 / 1.62 / 4.24 / 30.83 | 1.62 / 1.63 / 4.40 / 31.0 | 0.90 / 0.95 / 1.37 / 18.2 |
| Double32 `/`, 0.5 to 2 / wide / overflow | 1.79 / 1.79 / 2.65 | 2.38 / 2.38 / 5.94 | 2.41 / 2.39 / 5.95 | 1.66 / 1.70 / 1.50 |
| Double32 `x + 1.5`, `x - 1.5` | 1.87 / 1.87 | 2.18 / 2.18 | 2.19 / 2.19 | 1.77 / 1.84 |
| Double32 `x * 1.5`, `x / 1.5` | 1.60 / 2.50 | 1.60 / 3.33 | 1.62 / 3.38 | 1.24 / 1.51 |
| Double32 `inv`, 0.1 to 20 / 1e-20 to 1e-3 / 1e3 to 1e20 | 3.36 / 3.37 / 3.36 | 3.18 / 4.16 / 4.24 | not run | 2.93 / 3.46 / 3.49 |
| Double32 `hypot`, 0.5 to 2 / wide | 14.5 / 34.8 | 6.4 / 38.0 | 6.4 / 34.0 | 6.4 / 10.8 |
| Double32 `log10`, 1e-30 to 0.05 / 50 to 1e30 | 34.9 / 35.0 | 43.5 / 43.7 | 44.2 / 44.7 | 33.4 / 33.6 |
| Double32 `exp`, -87 to -65 / 81 to 88 | 37.9 / 37.9 | 46.1 / 31.0 | 46.0 / 31.3 | 22.2 / 21.9 |
| Double32 `cos`, 1e-6 to 1e-4 | 37.9 | 45.8 | 45.8 | 38.2 |
| Double32 `sin`, 1e-6 to 1e-4 | 37.7 | 44.8 | 44.9 | 36.3 |
| Double32 `log2`, 0.9 to 1.1 / 10 to 1e30 | 30.3 / 32.2 | 34.8 / 31.8 | 34.9 / 31.8 | 25.1 / 22.7 |
| Double32 `log`, 0.9 to 1.1 / 10 to 1e30 | 32.3 / 35.0 | 34.5 / 31.7 | 35.0 / 31.7 | 25.3 / 23.0 |
| Double32 `tan`, 0.6 to 1.5 | 89.5 | 100.5 | 96.2 | 85.2 |
| Double32 `asinh`, -5 to 5 / 1e10 to 1e30 | 83.4 / 58.0 | 91.5 / 60.4 | 91.7 / 60.1 | 67.7 / 44.8 |

Rows inside the `Float64` routes of Double32 (for example `log10` on 0.1 to
20, 8.0 ns) were unchanged, and `sqrt` was unchanged (1.17 and 1.79 ns).

What the merged times show beyond the single entries:

- **Every measured row is within 10% of 1.12.0** except Double32 `-` on exact
  cancellation (12% slower, entry 16). Double32 `+` on exact cancellation is
  8% slower, and the Double32 product that underflows 3% slower (the
  subnormal arithmetic both versions do).
- **The cost accepted in decision 2 does not appear.** With the faster
  quotient and product, Double64 `hypot` on 0.5 to 2 is 12.4 ns with the exit
  in place, against 15.4 ns now.
- **Double32 `tan` and `asinh` gain from two components at once** (I and J),
  which the entries could only estimate: 85.2 and 67.7 ns.
- **Double64 `inv` is 3.16 ns in the operator**, not the 2.72 ns of the
  isolated kernel in entry 27; both are inside the target.

---

## 1. Double64 `cld`

### Cause

`cld(x, y)` is `div(x, y, RoundUp)`, which is `first(_quotrem(x, y, RoundUp))`
in `src/contract/divrem.jl`. Every call forms the exact integer quotient *and*
the exact remainder in integer arithmetic, then throws the remainder away.

1. **The quotient is computed through the remainder.** `_exact_divrem` scales
   all four words to integers and calls `divrem` on them. `cld` needs only the
   integer part of `x / y`, which a single `Float64` division settles for
   nearly every input.
2. **The compact path is a 128-bit software division.** When the four words lie
   within 126 bits of one another, the operands become `UInt128` and
   `divrem(::UInt128, ::UInt128)` runs (two library calls, one for the quotient
   and one for the remainder). With `Base.decompose` on four words and
   `_round_compact` on two results this costs about 50 ns.
3. **The window is narrow.** Benchmark pairs carry 108 bits each, so a quotient
   above about 2^18 already leaves the 126-bit window. `x` in 1e3 to 1e6
   against `y` in 0.5 to 2 mostly misses it.
4. **Outside the window every call allocates.** `_wide_divrem` builds `BigInt`
   operands, divides, and `_divrem_pack` converts back through a `Rational`.
   That is 1.2 to 1.6 μs.

1.12.0 returns `ceil(x / y)` from the rounded pair quotient: fast, and wrong
whenever the rounded quotient lands on the other side of an integer.

### Fix: certify the floating-point quotient, fall back only when uncertain

The exact answer is kept. The integer route stays as the last fallback, and
three floating-point tiers in front of it return only results they can prove.

**Tier 1, one division (quotient below 2^49).** Let `qf = |HI(x)| / |HI(y)|`.
Both pairs are normalized (`|lo| ≤ ulp(hi)/2`), so the true quotient `Q` of the
pair values satisfies `|Q - qf| ≤ 3·2^-53·qf < 2^-51·qf`. If `qf` lies more than
`δ = 2^-50·qf` from the integers on both sides, `trunc(Q) = floor(qf)` is
certain. The remainder is then certainly nonzero, so the directed modes add one
without looking at it: `RoundUp` adds one when the signs agree, `RoundDown`
when they differ.

**Tier 2, one pair division (quotient from 2^49 to 2^96).** Take `z = |x / y|`
from the pair kernel and apply the same test to the fractional part of the pair,
with the margin `2^-98·z`. This needs the pair division's relative error to be
below 2^-98; the kernel's bound must be checked against this before the tier is
enabled (the stress test below found no counterexample).

**Tier 3, exact residual (everything else in range).** Described under
"Shared kernel" below. It forms `x - q·y` exactly with error-free transforms and
corrects `q` by at most one. It handles exact integer ratios and quotients too
close to an integer for tiers 1 and 2, and quotients up to the overflow guard by
repeated reduction.

**Tier 4.** The existing `_quotrem`, unchanged, for non-finite or zero operands,
results near overflow, and any case where a certificate fails.

### Code

Component H: the residual kernel, `_div_exact`, `_div_wide` and `_div_resid`.
`Base.div(x, y, mode)` becomes `_div_exact(x, y, mode)`; `cld` reaches it with
`mode === RoundUp`.

### Verification

- Bit-identical to the current `_quotrem` on all seven benchmark input sets,
  for `div`, `fld`, `cld`, `rem`, `mod` and `divrem(·, ·, RoundUp)`.
- Bit-identical on a 200,000-pair stress set per type (1.8 million comparisons
  each for Double64 and Double32): tight pairs, pairs with a distant low word,
  integer multiples, near-integer multiples at 40 scales, integer-valued
  operands, exponents across ±300 (±30 for Double32), mixed signs.
- Add to the test suite: the stress generator compared against the BigInt path
  (`_wide_divrem` with `_finish_quotrem`), plus zero, infinite, NaN and
  subnormal operands, quotients at 2^49, 2^53, 2^96 and 2^107 ± 1, and exact
  multiples in each directed mode.

### Result for `cld`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 (fast-path domain) | 3.43 | 49.93 | 1.41 | 2.4 |
| same, random signs | 3.43 | 50.81 | 1.46 | 2.3 |
| x 1e3 to 1e6, y 0.5 to 2 | 3.42 | 529.18 | 1.43 | 2.4 |
| x 1e6 to 1e12, y 1e-3 to 1 | 3.45 | 1311.97 | 1.55 | 2.2 |
| x 1e15 to 1e18, y 0.5 to 2 | 5.15 | 1386.48 | 11.07 | 0.47 |
| x 0.5 to 2, y 1e-20 to 1e-10 | 4.57 | 1553.37 | 6.97 | 0.66 |
| wide magnitudes, random signs | 5.25 | 1576.34 | 56.62 | 0.09 |

Quotients below 2^49 are now more than twice as fast as 1.12.0 and exact. The
three rows with larger quotients miss the 10% target after two attempts:

- **2^49 to 2^96 (rows 5 and 6):** tier 2 costs a pair division plus an
  out-of-line call, about 11 ns against 1.12.0's 5 ns. 1.12.0 returns the
  same pair division with no certificate.
- **Above 2^96 (36% of the wide row):** the exact quotient needs every bit down
  to the units place, so the kernel reduces 48 bits per pass. This is 28 times
  faster than the BigInt route but cannot match one rounded division.

---

## 2. Double64 `fld`

### Cause

The same as entry 1. `fld(x, y)` is `div(x, y, RoundDown)`, which runs the full
exact `_quotrem` (128-bit software division inside a 126-bit window, BigInt
outside it) and discards the remainder. 1.12.0 returns `floor(x / y)` of the
rounded pair quotient.

### Fix

No code beyond entry 1: `Base.div(x, y, mode)` becomes `_div_exact(x, y, mode)`
and `fld` reaches it with `mode === RoundDown`. What is specific to `fld`:

- `up = qneg` in this mode. With equal signs the floor is the truncated
  quotient; with unequal signs it is one above in magnitude whenever the
  remainder is nonzero. Tiers 1 and 2 have already shown the quotient is not an
  integer, so they add `up` without forming the remainder.
- An exact negative multiple (`fld(-6, 2)`) fails the tier 1 test because the
  fractional part is zero, and goes to the residual tier. There the ceiling
  trial quotient leaves a remainder equal to the divisor, the correction step
  lowers the quotient by one, and the remainder is exactly zero. A zero
  remainder with any trial quotient is the answer in every mode, so it is
  returned; exact multiples never reach the BigInt route.
- The sign of a zero quotient follows `quotient_negative`, as now.

### Verification

Covered by the entry 1 comparison (`fld` through tiers 1 and 2, and
`first(_quotrem_fast(x, y, RoundDown))` through the residual tier): bit-identical
on the benchmark sets and on the stress set.

### Result for `fld`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 (fast-path domain) | 3.41 | 48.31 | 1.42 | 2.4 |
| same, random signs | 3.42 | 48.11 | 1.67 | 2.0 |
| x 1e3 to 1e6, y 0.5 to 2 | 3.42 | 490.62 | 1.42 | 2.4 |
| x 1e6 to 1e12, y 1e-3 to 1 | 3.44 | 1213.74 | 1.56 | 2.2 |
| x 1e15 to 1e18, y 0.5 to 2 | 5.20 | 1285.90 | 10.99 | 0.47 |
| x 0.5 to 2, y 1e-20 to 1e-10 | 4.20 | 1455.86 | 6.86 | 0.61 |
| wide magnitudes, random signs | 5.25 | 1577.31 | 56.70 | 0.09 |

Target met for quotients below 2^49 (faster than 1.12.0). Not met above, for
the reasons given in entry 1; these rows are 117 to 190 times faster than now.

---

## 3. Double64 `div`

### Cause

The same as entry 1. `div(x, y)` is `div(x, y, RoundToZero)` and runs the full
exact `_quotrem`. 1.12.0 returns `trunc(x / y)` of the rounded pair quotient,
which the exactness study found wrong for 81 of 2000 pairs with `x` near 1e15
to 1e18.

### Fix

`_div_exact` from entry 1 with `mode === RoundToZero`, where `up` is always
false, so every tier returns the truncated quotient directly. Two details:

- `divrem(x, y)` should call `_quotrem_fast(x, y, RoundToZero, true)` (entry 4),
  which returns both results from one residual. Do not build `divrem` from
  `_div_exact` plus a separate remainder.
- `div` is the mode where the quotient above 2^53 is most visible. The quotient
  pair is the exact integer rounded to a pair. Tier 2 returns
  `two_sum(floor(zh), floor(zl))`, exact because the quotient is below 2^96 and
  fits a pair. Above 2^96 the residual tier sums the trial integers and rounds
  once with `_dr_pair`.

### Verification

Covered by entry 1: bit-identical on the benchmark sets and the stress set,
through both `_div_exact` and `first(_quotrem_fast(x, y, RoundToZero))`.

### Result for `div`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 (fast-path domain) | 5.52 | 47.20 | 1.27 | 4.3 |
| same, random signs | 5.85 | 47.82 | 1.33 | 4.4 |
| x 1e3 to 1e6, y 0.5 to 2 | 5.53 | 487.73 | 1.24 | 4.5 |
| x 1e6 to 1e12, y 1e-3 to 1 | 5.55 | 1214.19 | 1.41 | 3.9 |
| x 1e15 to 1e18, y 0.5 to 2 | 6.41 | 1283.43 | 10.94 | 0.59 |
| x 0.5 to 2, y 1e-20 to 1e-10 | 6.25 | 1458.20 | 6.75 | 0.93 |
| wide magnitudes, random signs | 5.90 | 1519.16 | 56.28 | 0.10 |

Target met for quotients below 2^49 and, within 8%, for the 1e-20 to 1e-10
divisor row (half its quotients are below 2^49). Not met for the 1e15 row
(tier 2, 11 ns) or the wide row (repeated reduction above 2^96).

---

## 4. Double64 `mod`

### Cause

`mod(x, y)` is `last(_quotrem(x, y, RoundDown))`: the exact integer division of
entry 1 (128-bit software division inside a 126-bit window, BigInt outside),
followed by two `_divrem_pack` roundings. Unlike the quotient operations it
needs the remainder, so no single-division shortcut exists. 1.12.0 computes
`x - floor(x / y) * y` in pair arithmetic, which loses the remainder entirely
once the quotient passes about 2^53 and is off by up to 1e-26 of `|y|` at
`x` near 1e6.

### Fix: the exact residual, straight-line for one step

`_quotrem_fast` returns both results. Its first block is the whole computation
for a quotient below 2^49: one division, one `_resid2`, one `_dr_pair`, one
range test. Everything else is out of line.

The code is `_quotrem_fast_words` in component H, and `Base.mod` is
`last(_quotrem_fast(x, y, RoundDown, false))`.

How the directed mode is handled without a second subtraction. The existing
code divides magnitudes, then for `RoundDown` with unequal signs replaces the
remainder `r` by `|y| - r`. The kernel instead takes the trial quotient one
higher (`floor(qf) + up`) and forms `a - q·b` once; its negation is `|y| - r`
directly. The acceptance test is the same in both cases, `0 ≤ r < |y|`, applied
to the pair after the sign flip.

Details:

- **Exactness of the certificate.** `a - q·b` is exact in `(g1, g2, g3)`. If the
  rounded pair lies in `[0, |y|)` the trial quotient was the right one, because
  the exact value has the sign of its rounding and rounding is monotonic. The
  one exception, a value below `|y|` that rounds to `|y|`, fails the test and
  is settled in `_dr_steps` (the `edge` case).
- **Small `|x|` against a large `|y|` of opposite sign** (`mod(1e-60, -3.0)`):
  the result is `y + x` rounded to a pair, which needs four words before
  rounding. `_resid2` reports that, and `_dr_steps` handles it with `_resid4`
  and `_dr_pair`. In the wide benchmark row this is a quarter of the inputs.
- **Zero remainder.** `zero(F) - rh` keeps a zero at `+0` before the result sign
  is applied, so `mod(-6, 2)` is `+0.0` and `mod(6, -2)` is `-0.0`, as now.
- **`wantq = false`** lets `_dr_steps` skip the quotient sum. It is a constant
  at each call site and folds away.
- `fldmod(x, y)` should call `_quotrem_fast(x, y, RoundDown, true)`.

### Verification

Bit-identical to `mod` on the benchmark sets, the stress set of entry 1, and
720,000 comparisons on exact multiples with every sign combination (0
mismatches; 576 of those reached the fallback).

### Result for `mod`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 (fast-path domain) | 9.72 | 48.41 | 13.01 | 0.75 |
| same, random signs | 9.70 | 48.95 | 14.21 | 0.68 |
| x 1e3 to 1e6, y 0.5 to 2 | 9.73 | 489.72 | 13.11 | 0.74 |
| x 1e6 to 1e12, y 1e-3 to 1 | 9.82 | 1218.60 | 12.98 | 0.76 |
| x 1e15 to 1e18, y 0.5 to 2 | 12.55 | 1285.22 | 43.09 | 0.29 |
| x 0.5 to 2, y 1e-20 to 1e-10 | 11.56 | 1456.70 | 30.29 | 0.38 |
| wide magnitudes, random signs | 11.85 | 1583.88 | 70.50 | 0.17 |

**Superseded (2026-12-08): the target is met.** With the shorter residual of
component H.1 the four rows below 2^49 take 5.7 to 6.4 ns, against 9.7 to 9.9
for 1.12.0; the implementation record has the figures. The text below is the
state before that change, and its first option (a shorter residual for a
common shape) is what was done, for every divisor.

**Target not met** after two attempts. The fast path is 3.7 times faster than
now and 25 to 30% slower than 1.12.0. The remaining cost is the price of an
exact remainder: 1.12.0 does one pair multiply and one pair subtract (about
25 floating-point operations) and returns a rounded result, while the exact
residual needs every rounding error of that product and difference (10
error-free transforms, about 65 operations). Rows 5 to 7 take two or more
reduction passes. Options if the gap matters:

- A one-word-divisor form (`LO(y) == 0`, the common `mod(x, 1)` and
  `mod(x, 2π-word)` shapes) drops one `two_prod` and three `two_sum`. Not
  measured.
- For rows 5 and 6, a single pass with a two-word trial quotient from the pair
  division (four `two_prod`, ten terms) replaces two passes. Not measured.

---

## 5. Double64 `rem`

### Cause

`rem(x, y)` is `last(_quotrem(x, y, RoundToZero))`, the exact integer division
of entry 1. 1.12.0 computes `x - trunc(x / y) * y` in pair arithmetic (17 ns),
and its result is wrong by up to a full divisor for `x` near 1e15 to 1e18.

### Fix

`_quotrem_fast` (component H) with `mode === RoundToZero`; `rem` and both
`divrem` methods are in the method table there.

`up` is always false here, so the trial quotient is `floor(qf)` and the
remainder takes the sign of `x`. `|x| < |y|` needs no special case: the trial
quotient is zero, both products are zero, and the residual is `x` itself.

Two related defects to fix in the same change:

- `rem(x, y, RoundNearest)` overflows the stack for Double64, in 1.12.0 and in
  2.0. It is defined from the kernel in component H.3. (The first sketch
  here subtracted `|y|` from the kernel's remainder; that remainder is
  already rounded, and the result was off in the low word for 3 to 5% of
  test pairs.)
- `rem(x, y, RoundDown)` and `rem(x, y, RoundUp)` should forward to
  `last(_quotrem_fast(x, y, mode, false))`.

### Verification

Bit-identical to `rem` on the benchmark sets, the stress set, and the
exact-multiple set (entries 1 and 4). `benchmark/studies/divrem_exactness.jl`
checks `rem` and `div` against 600-bit references and must still report zero
errors after the change.

### Result for `rem`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 (fast-path domain) | 17.02 | 47.10 | 12.73 | 1.34 |
| same, random signs | 17.29 | 47.58 | 14.12 | 1.22 |
| x 1e3 to 1e6, y 0.5 to 2 | 17.04 | 490.57 | 12.78 | 1.33 |
| x 1e6 to 1e12, y 1e-3 to 1 | 17.09 | 1213.23 | 12.82 | 1.33 |
| x 1e15 to 1e18, y 0.5 to 2 | 17.68 | 1280.77 | 43.44 | 0.41 |
| x 0.5 to 2, y 1e-20 to 1e-10 | 17.55 | 1466.93 | 30.37 | 0.58 |
| wide magnitudes, random signs | 17.38 | 1515.59 | 62.94 | 0.28 |

Target met, and beaten, for quotients below 2^49. Not met above: each further
48 bits of quotient costs one `_resid4` pass (about 20 ns). In those rows
1.12.0's fast answer has no correct digits, so the comparison is with a result
that is not a remainder.

---

## 6. Double32 `fld`

### Cause

Double32 does not use the `UInt128` or BigInt routes. `_exact_divrem` in
`src/arith/divrem_words.jl` places each pair on the Float32 subnormal lattice as
nine `UInt32` limbs (288 bits) and `_limb_divrem` divides by **binary shift and
subtract: one nine-limb compare, subtract and shift per quotient bit**. A
quotient near 10 already costs 60 ns, one near 2^20 costs 145 ns, and
`_pack_lattice` then rounds two 288-bit results. `fld` discards the remainder.
1.12.0 returns `floor(x / y)` of the rounded pair quotient in 3 ns.

### Fix

The entry 1 kernel is generic in the word type and was verified for `Float32`
as written (thresholds derive from `precision(F)`: tier 1 below 2^20, tier 2
below 2^38). Double32 gets one more tier that Double64 cannot have: **most
Double32 pairs fit one `Float64` exactly**, and there the hardware does the
exact work.

The code is the Double32 methods of `_div_exact` and `_div_wide` in component
H, with `_pair32` from component I.

- Tier 1 is the entry 1 test in `Float32`: the true quotient is within
  `3·2^-24·qf` of `qf`, and the margin is `2^-21·qf`.
- In tier 2 both operands are exact `Float64` values, so the only error is the
  one division: within `2^-53·qf`, against a margin of `2^-51·qf`.
- `_pair32` is the nearest pair of an exactly known `Float64`, which is what
  `_pack_lattice` returns for the same integer. A quotient below 2^49 can need
  more than the 48 bits of a tight pair, so the rounding in `_pair32` matters;
  do not replace it with a plain split.
- `Double32(::Float64)` costs about 4 ns in the current tree and must not be
  used here: with it this path measured 5.3 ns instead of 1.3 ns.

### Verification

Bit-identical to the current limb kernel on the three benchmark sets, the
200,000-pair stress set (1.8 million comparisons, 0 mismatches) and 360,000
exact-multiple comparisons.

### Result for `fld`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 | 2.93 | 62.96 | 1.27 | 2.3 |
| x 1e3 to 1e6, y 0.5 to 2 | 3.24 | 147.62 | 3.20 | 1.01 |
| wide magnitudes, random signs | 3.83 | 145.66 | 17.77 | 0.22 |

Target met in the first two rows. Not met in the wide row (quotients up to
2^100), where a third of the inputs need repeated reduction; it is 8 times
faster than now.

---

## 7. Double32 `cld`

### Cause

The same as entry 6: the nine-limb shift-and-subtract division, one limb pass
per quotient bit, with the remainder computed and discarded.

### Fix

`cld` is `div(x, y, RoundUp)` and uses the Double32 `_div_exact` of component H with
`up = !qneg`. Nothing else is needed. With equal signs and a certified
non-integer quotient the result is `floor(qf) + 1`; an exact multiple fails the
certificate and is resolved by the residual in `_quotrem_fast`, which returns
the quotient unchanged when the remainder is zero.

### Verification

Covered by entry 6 (`cld` through `_div_exact`, and
`first(_quotrem_fast(x, y, RoundUp, true))`): 0 mismatches.

### Result for `cld`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 | 2.93 | 60.85 | 1.26 | 2.3 |
| x 1e3 to 1e6, y 0.5 to 2 | 3.24 | 143.83 | 3.40 | 0.95 |
| wide magnitudes, random signs | 3.70 | 141.20 | 18.06 | 0.20 |

Target met in the first two rows (the second is 5% slower). Not met in the
wide row, as in entry 6.

---

## 8. Double32 `div`

### Cause

The same as entry 6: the nine-limb shift-and-subtract division.

### Fix

`div(x, y)` uses the Double32 `_div_exact` of component H with `mode === RoundToZero`
(`up` false). `divrem(x, y)` must call `_quotrem_fast` (entry 9) once and not
pair `_div_exact` with a separate remainder.

### Verification

Covered by entry 6: 0 mismatches against the limb kernel.

### Result for `div`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 | 3.63 | 59.20 | 1.14 | 3.2 |
| x 1e3 to 1e6, y 0.5 to 2 | 4.32 | 137.72 | 3.18 | 1.36 |
| wide magnitudes, random signs | 4.87 | 140.59 | 17.59 | 0.28 |

Target met in the first two rows. Not met in the wide row, as in entry 6.

---

## 9. Double32 `mod`

### Cause

The same as entry 6: `mod` is `last(_quotrem(x, y, RoundDown))` on the nine-limb
shift-and-subtract division, then two 288-bit roundings.

### Fix: the remainder in one `fma` when the pairs fit a `Float64`

The code is the Double32 method of `_quotrem_fast` in component H. The
generic residual kernel (`_quotrem_fast_words`) serves Double32 pairs that do
not fit a `Float64`, quotients of 2^49 and above, and failed tests.

Why one `fma` is exact:

- `a` and `b` are the exact pair values. With the right `q`, `a - q·b` lies in
  `[0, b)` and is a multiple of the lower of the two operands' last bits. Since
  `a ≥ b` implies the top bit of `a` is not below that of `b`, and `a` has at
  most 53 bits, the difference has at most 53 bits and is representable; `fma`
  returns it exactly.
- With a wrong `q` the exact value is negative or at least `b`. Rounding is
  monotonic, so the computed `r` shows the same, and the second `fma` uses the
  corrected `q`.
- **The `(!up | (qf >= 1))` guard is required.** For `|x| < |y|` with the
  ceiling quotient the result is `|y| - |x|`, and `|x|` may have bits far below
  the last bit of `|y|`; the `fma` would round silently. Those inputs go to the
  generic method.
- `_bounded_remainder` is kept because a remainder that is exact in `Float64`
  can still round up to `|y|` as a Double32 pair.
- `0.0 - r` keeps a zero remainder at `+0` before the result sign is applied.

### Verification

Bit-identical to the limb kernel on the benchmark sets, the stress set (1.8
million comparisons) and the exact-multiple set, for `rem`, `mod`,
`divrem(·, ·, RoundUp)` and all three quotient modes: 0 mismatches.

### Result for `mod`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 | 8.26 | 63.73 | 9.39 | 0.88 |
| x 1e3 to 1e6, y 0.5 to 2 | 8.75 | 147.05 | 9.68 | 0.90 |
| wide magnitudes, random signs | 9.91 | 146.27 | 39.68 | 0.25 |

**Target missed by 2 points in the first row and met in the second**, after two
attempts; 7 and 15 times faster than now. Not met in the wide row. Untested
options:

- `_bounded_remainder` is an out-of-line call on every result. Test
  `abs(z) < abs(y)` inline and call it only on failure.
- For the wide row: when both pairs fit a `Float64`, `rem(a, b)` on `Float64` is
  exact for every quotient size. Use it for `rem` and `mod` in place of the
  repeated reduction when `qf ≥ 2^49`.

---

## 10. Double32 `rem`

### Cause

The same as entry 6: the nine-limb shift-and-subtract division.

### Fix

The Double32 method of `_quotrem_fast` (component H) with
`mode === RoundToZero`; the `Base` methods are in the method table there.

`up` is false, so the `(qf >= 1)` guard never applies and every pair that fits
a `Float64` with a quotient below 2^49 takes the single-`fma` path, including
`|x| < |y|` (trial quotient zero, remainder `x`). The `GPUDouble32` methods at
the end of `src/contract/divrem.jl` do not take this tier, which needs
`Float64`: they run the generic kernel on their Float32 words, and on a CUDA
device Double32 does the same through an overlay (see the implementation
record).

### Verification

Covered by entry 9: 0 mismatches.

### Result for `rem`

| Inputs | 1.12 | 2.0 now | Prototype | 1.12 ÷ prototype |
|--------|------|---------|-----------|------------------|
| x 0.5 to 20, y 0.5 to 2 | 9.97 | 60.05 | 9.10 | 1.10 |
| x 1e3 to 1e6, y 0.5 to 2 | 10.41 | 137.93 | 9.31 | 1.12 |
| wide magnitudes, random signs | 11.29 | 139.66 | 22.24 | 0.51 |

Target met in the first two rows. Not met in the wide row; the `Float64` `rem`
option of entry 9 is the next thing to try there.

---

## 11. Double64 `*`

Report rows: product underflows 0.13, operands 0.5 to 2 at 0.69, wide
magnitudes 0.70, product overflows 0.84.

### Causes

1. **The operator is not inlined into its caller.** `Base.:*` for two pairs is a
   one-line method without `@inline`. For Double64 its body, after
   `_ordered_mul_words` and `mul_g` are inlined into it, is over the compiler's
   inlining budget, so every product is a function call with the result
   returned through memory. Calling the same kernel through an `@inline`
   wrapper measured 1.69 ns against 2.48 ns for the operator.
2. **Operand ordering.** `_ordered_mul_words` puts the operands in a canonical
   order (two `abs`, a compare, an equality branch, an `isfinite`, four selects)
   so that Algorithm 11, which treats `x` and `y` differently, gives
   `x * y === y * x`. 1.12.0 used Algorithm 10, which is symmetric and needs no
   ordering.
3. **A zero result takes the out-of-line total form.** `mul_g` returns the bare
   core only for a finite nonzero high word. A product that underflows to zero
   calls `_mul_slow`, which runs `mul_w` with its scaling and selections: 12 ns.
4. **A certain overflow takes it too**, after the bare core has already run:
   7.8 ns.

### Fix A (bit-identical to 2.0): inline the operator, settle zero and certain overflow in the cold branch

Two components: G (`@inline` on `Base.:*`), and the cold exit `_mul_rare` of
component C, which `mul_g` calls where it called `_mul_slow`:

```julia
return _ordinary(z[1]) ? z : _mul_rare(z, xh, xl, yh, yl)
```

Why the two exits return what `mul_w` returns:

- *Zero.* With a zero core result the high words did not overflow, so `mul_w`
  does not scale, its core is the same core, and it returns
  `(ifelse(iszero(rh), h0, rh), rl)`, which is `(xh * yh, z[2])`. The high word
  must be `xh * yh` and not `z[1]`: the core's final sum can turn `-0.0` into
  `+0.0`.
- *Certain overflow.* `0.5·xh` is exact here (a subnormal `xh` cannot overflow a
  product), so `|t| ≥ 2^emax·(1 + 8ε)` means the product of the high words is at
  least `2^(emax+1)·(1 + 7ε)`. The low words change the pair product by a factor
  within `1 ± 2ε`, so it exceeds the largest pair and `mul_w` returns the signed
  infinity with a zero low word. Products closer to the threshold still go to
  `_mul_slow`.

### Fix B (adopted; changes low-order bits): a symmetric core, no ordering

**Superseded in the implementation.** This section describes Algorithm 10,
which was measured as a prototype and then found to break the contraction
rule. Component D is the kernel in the source: the symmetric form of
Algorithm 11. The cause of the slowdown, the exits and the guard are as
described here; the times of the implemented kernel are in "Implementation
record" (1.04 / 1.04 / 1.67 / 1.24 ns for the four rows).

The kernel is component D.

Every operation in it is commutative in the operands, so `x * y === y * x`
holds without `_ordered_mul_words`, which is then deleted from the scalar
operator and from `_batch_mul`. This is the kernel 1.12.0 used. The method is
generic and replaces the kernel for every word type, so Double32 products
become commutative as well (entry 19).

With the ordering gone, the guard is the largest remaining cost, and the
integer test of entry 12 now pays for Double64 too (it did not while the
ordering dominated). The adopted `mul_g` is the one in component E:
`_ordinary_bits` in front of `_mul_rare`. Component D lists the two other
source changes (the Double64 method of `mul_dbdb_db` and `_batch_mul`).

What goes with the change:

- Results differ from 2.0 in the last bits. The measured maximum relative error
  was 3.48 u² over 100,000 Double64 products against 3.78 u² for the current
  kernel; a second sample gave 3.38 u² (55,601 Double64 products) and 3.56 u²
  (42,792 Double32 products). **Confirm the published bound for Algorithm 10
  before writing it into the source comment** (5u² in Muller and Rideau, 2022,
  as I recall it; the present comment cites their Theorem 2.7 for Algorithm
  11) and update `docs/reports/arithmetic.md`.
- Any test that pins product bits must be regenerated, and so must pinned
  results of anything that multiplies pairs (see "Decisions taken").
- Commutativity measured: 0 mismatches of 400,100 pairs for the symmetric core
  in both word types, 82,455 for unordered Algorithm 11 (which is why the
  ordering exists).
- Negating an operand negates the result, as now, except in the sign of a zero
  word when the product underflows: `(-x) * y` and `-(x * y)` differed in that
  way on 4 to 5% of a sample weighted toward underflow, and on 8 to 9% with
  the current kernel. No nonzero word differed.

### Verification

Fix A is bit-identical to the current operator on 400,100 pairs: random
exponents over the whole range, products within two binades of overflow and
within 30 of underflow, and all combinations of ±0, ±Inf, NaN, `floatmax`,
`floatmin` and the least subnormal.

The adopted form (Fix A's exits on the symmetric kernel, integer guard) was
compared on the same 400,100 pairs with the total form `mul_w` built on the
symmetric kernel, in both word types: 0 mismatches. So `_mul_rare` is correct
on the new kernel without change.

### Result

| Inputs | 1.12 | 2.0 now | Fix A | A + B, floating-point guard | A + B, integer guard (adopted) | 1.12 ÷ adopted |
|--------|------|---------|-------|------|------|------|
| 0.5 to 2 | 1.61 | 2.34 | 1.54 | 1.10 | 0.81 | 1.99 |
| wide magnitudes, random signs | 1.60 | 2.31 | 1.61 | 1.13 | 0.78 | 2.05 |
| product overflows | 6.54 | 7.76 | 2.50 | 1.63 | 1.40 | 4.7 |
| product underflows | 1.60 | 12.01 | 2.03 | 1.26 | 0.94 | 1.70 |

Target met on every row with the adopted form; each is faster than 1.12.0.
With every component applied the rows measured 0.85, 0.86, 1.47 and 0.99 ns.
(Fix A alone, with unchanged results, met it on the fast path and on overflow
and stayed 21% slower on underflow to zero, because the ordering runs before
the zero exit.)

---

## 12. Double32 `/`

Report rows: numerator below the scaling threshold 0.14, numerator above it
0.31, quotient overflows 0.45, ordinary operands 0.75.

### Causes

`div_g` in `src/arith/totals.jl`:

```julia
F === Float32 && _needs_flush_division(xh, yh) && return _div_slow(xh, xl, yh, yl)
z = div_pair_core((xh, xl), (yh, yl))
return _ordinary(z[1]) & (abs(xh) >= _small(F)) & (abs(xh) < _big(F)) ? z : _div_slow(xh, xl, yh, yl)
```

1. **The flush-mode probe makes a subnormal number on purpose** (27.6 ns row).
   For `|xh| < 2^-78` and `|yh| < 2^76`, `_needs_flush_division` builds a value
   near `floatmin` from the numerator's bits and halves it, to see whether the
   processor flushes subnormal results. With gradual underflow, the normal
   case, that product is subnormal and the processor takes a microcode assist
   of about 25 ns, on every such division.
2. **The upper numerator bound is far too low** (5.7 ns row). Every numerator at
   or above `_big(F) = floatmax/8` goes to `_div_slow`. The bound is shared with
   multiplication, but the division core cannot overflow there: its only
   product is `q·yh`, which is the numerator to within one rounding.
3. **An infinite quotient runs the total form** (5.9 ns row), although the word
   quotient `xh / yh` already is the answer.
4. **Ordinary operands** (2.38 against 1.79 ns): three range tests and a call
   that is not inlined (entry 11, cause 1, is smaller here).

### Fix

Four components, with nothing outside them:

- B: `_flushes_subnormals` reads the control register, and `_flush_band`
  names the operands that need it;
- A: `_ordinary_bits` and `_midrange_bits` replace the floating-point range
  tests; both ends of the numerator range stay in the test, as one compare
  (the "no upper bound" form first proposed here was wrong; see the
  implementation record);
- C: `_div_rare` returns an infinite or NaN word quotient directly;
- E and G: `div_g` in its new form, and `@inline` on `Base.:/`.

Why each change returns the same words:

- **Control register.** On x86 the probe product is zero exactly when FTZ or
  DAZ is set, which is what the register says. Reading it costs a store and a
  load, and only happens inside the band `|xh| < 2^-78`. The test moved after
  the core, so ordinary operands never evaluate it; inside the band in flush
  mode the core's result is discarded and `_div_slow` runs, as now.
- **Integer range tests.** Component A states why `_ordinary_bits` selects
  what `_ordinary` selects. The numerator test differs from `abs(xh) >= _small(F)`
  only for a NaN numerator, where the quotient is NaN and fails the first test.
  This was the largest gain on ordinary operands: 2.19 to 1.66 ns for Double32
  and 2.09 to 1.58 ns for Double64.
- **No upper bound (wrong as stated; see "Implementation record", item 2).**
  The claim below fails when a low word is near the subnormal range. The
  source keeps the bare core's result for a large numerator only under the
  two conditions of component C. For `|xh| ≥ floatmax/8`, `div_w` scales both operands by
  1/4, which is exact and leaves the core's arithmetic unchanged, so the bare
  core returns the same words whenever nothing in it overflows. If `q·yh` does
  overflow (only possible within one unit of `floatmax`), the residual becomes
  NaN, the result is not ordinary, and the total form runs.
- **Infinite or NaN word quotient.** `div_w` returns `(h0, 0)` whenever its
  core's high word is not finite, and scaling cannot make an infinite `xh / yh`
  finite because numerator and divisor are scaled alike. So `(xh / yh, 0)` is
  the result. This covers overflow, division by zero and NaN operands. A zero
  quotient still goes to `_div_slow`.

### Verification

Bit-identical to the current operator on 600,100 pairs, with gradual underflow
and again after `set_zero_subnormals(true)`: random exponents over the whole
range, numerators within four binades of `floatmax` (including `floatmax` and
its predecessor), numerators within 80 binades of the bottom, and all
combinations of ±0, ±Inf, NaN, `floatmax`, `floatmin` and the least subnormal.
0 mismatches in both modes. Add the same comparison (operator against `div_w`)
to the tests, in both modes.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.5 to 2 | 1.79 | 2.38 | 1.66 | 1.08 |
| wide magnitudes, random signs | 1.79 | 2.38 | 1.66 | 1.08 |
| numerator below the scaling threshold | 3.81 | 27.64 | 3.70 | 1.03 |
| quotient overflows | 2.65 | 5.94 | 1.50 | 1.77 |
| numerator above the scaling threshold | 1.79 | 5.71 | 1.66 | 1.08 |

Target met on every row; each is now faster than 1.12.0. With every component
applied the first, second and fourth rows measured 1.66, 1.70 and 1.50 ns.
(The first two attempts, with floating-point compares in the guard, left ordinary operands at
2.19 ns; the integer tests came from entry 20 and were applied here as a
third step.)

---

## 13. Double64 `/`

Report rows: numerator above the scaling threshold 0.27, quotient overflows
0.64, numerator below the threshold 0.65, ordinary operands 0.76.

### Causes

The `div_g` guard of entry 12, without the flush probe (it is `Float32` only):

1. **The operator is not inlined** (ordinary operands, 2.60 against 1.97 ns).
   As in entry 11, `Base.:/` has no `@inline` and its body is over the inlining
   budget: inlined, the same kernel measured 2.19 ns.
2. **Numerators at or above `floatmax/8`** all take `_div_slow` (7.3 ns).
3. **An infinite quotient** runs the bare core and then the total form (9.8 ns).
4. **Numerators below `_small = floatmin·2^55`** run the bare core first, whose
   error terms are subnormal there and cost microcode assists, and then
   `_div_slow`, which divides again (14.7 ns). 1.12.0 has no lift and returns a
   quotient with a degraded low word in 9.5 ns.

### Fix

The components of entry 12: `div_g` (E), `_div_rare` (C), the integer tests
(A) and `@inline` on `Base.:/` (G). Nothing is specific to `Float64`
(`_flush_band` is false, so the register is never read).

With the integer range tests the single-test layout is the fastest
on every row, so no alternative layout is needed. (Testing the numerator before
the core was tried with floating-point compares: it helped small numerators and
slowed ordinary operands, 2.09 to 2.24 ns.)

### Verification

Covered by entry 12: bit-identical to the current operator on 600,100 pairs, in
both underflow modes.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.5 to 2 | 1.97 | 2.60 | 1.58 | 1.25 |
| wide magnitudes, random signs | 1.97 | 2.60 | 1.58 | 1.25 |
| numerator below the scaling threshold | 9.49 | 14.69 | 7.25 | 1.31 |
| quotient overflows | 6.26 | 9.82 | 1.54 | 4.1 |
| numerator above the scaling threshold | 1.97 | 7.27 | 1.58 | 1.25 |

Target met on every row; each is now faster than 1.12.0. With every component
applied the first, second and fourth rows measured 1.61, 1.61 and 1.54 ns.

---

## 14. Double64 `-`

Report row: exact cancellation (`x - x`) 0.31. Every other row is level with
1.12.0.

### Cause

`x - y` is `add_g(x.hi, x.lo, -y.hi, -y.lo)`. `add_g` returns the bare core
only when its high word is "ordinary", meaning finite **and nonzero**:

```julia
z = add_pair_core((xh, xl), (yh, yl))
return _ordinary(z[1]) ? z : _add_slow(xh, xl, yh, yl)
```

A difference of exactly zero is not ordinary, so it calls `_add_slow`, which
runs `add_w` out of line: a second core on rescaled operands, four multiplies
by the scale and five selections, all to choose the sign of the zero. That is
7.1 ns against 2.2 ns. Exact cancellation is not rare in practice (`x - x`,
residuals of exactly representable data, loop counters reaching zero).

### Fix: settle a zero result, and a certain overflow, in the cold branch

`add_g` (component E) calls the cold exit `_add_rare` (component C) where it
called `_add_slow`:

```julia
return _ordinary(z[1]) ? z : _add_rare(z, xh, xl, yh, yl)
```

The threshold `_certain_overflow(F)` is the one the product exit uses.

Why the words are the same as `add_w`'s:

- *Zero.* A zero result means the high words did not overflow, so `add_w` does
  not scale and returns `(ifelse(iszero(rh), h0, rh), rl)` with `h0 = xh + yh`.
  Its core (`add_core`, ordered) and `add_g`'s (`add_pair_core`) agree bit for
  bit when nothing overflows, as the comment in `add_g` already states, so
  `rl` is `z[2]`. The high word must be `h0`, which carries the sign rule for a
  zero sum (`+0`, or `-0` when both operands are `-0`), not `z[1]`.
- *Certain overflow.* Halving is exact for operands this large. `|t|` at least
  `2^emax·(1 + 8ε)` puts the sum of the high words at least `2^(emax+1)·(1 + 7ε)`;
  the low words move the sum by less than `2ε` of that, so the pair overflows
  and `add_w` returns the signed infinity with a zero low word. Sums nearer the
  threshold go to `_add_slow`.
- The overflow exit is required, not an extra: with the zero exit alone, the
  overflow row of Double64 `+` rose from 7.1 to 10.8 ns in the prototype
  (the cold branch grew and the slow call lost its register arguments). With
  both exits it is 2.5 ns.

The hot path is unchanged: both exits are behind the existing test.

### Verification

Bit-identical to the current `+` and `-` on 400,288 pairs: 120,061 with a zero
result (exact cancellation of tight pairs, of pairs whose low words differ in
the last place, and of unnormalized pairs whose words cancel across), sums at
the top two binades, and all combinations of ±0, ±Inf, NaN, ±`floatmax`,
`floatmin`, ±least subnormal, ±1, with both signs of a zero low word.

### Result for `-`

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.5 to 2 | 2.21 | 2.16 | 1.97 | 1.12 |
| exact cancellation, y = x | 2.21 | 7.08 | 2.18 | 1.01 |
| difference overflows | 7.82 | 7.28 | 2.5 (measured on `+`) | 3.1 |

Target met. With every component applied the first two rows measured 2.00 and
2.14 ns.

---

## 15. Double64 `+`

Report row: exact cancellation (`x + (-x)`) 0.32.

### Cause

The same as entry 14: a sum of exactly zero fails `_ordinary` in `add_g` and
runs the total form `add_w` out of line.

### Fix

`add_g` with `_add_rare`, as in entry 14 (components E and C). `+` calls
`add_g(x.hi, x.lo, y.hi, y.lo)` directly, so nothing else changes.

The word forms (`x + 1.5`, `1.5 + x`) have their own guards in `add_dbfp_db`
and `add_fpdb_db`, with the same `_ordinary(z[1]) ? z : _add_slow(...)` shape.
Component F gives them the cold exit too, through `_add_rare_word`, so
`x + (-HI(x))` with a zero low word does not take the slow call either.
`_add_rare_word` recomputes with the two-pair core because the zero exit
needs that core's low word (component C).

### Verification

Covered by entry 14: 0 mismatches of 400,288 for `+`.

### Result for `+`

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.5 to 2 | 2.24 | 2.12 | 2.08 | 1.08 |
| exact cancellation, y = -x | 2.24 | 7.00 | 2.10 | 1.07 |
| sum overflows | 7.83 | 7.05 | 2.50 | 3.1 |

Target met. With every component applied the rows measured 2.05, 2.02 and
2.02 ns.

---

## 16. Double32 `-`

Report row: exact cancellation 0.34.

### Cause

The same as entry 14. `add_g` is generic in the word type, and a zero
difference takes `_add_slow` (6.0 ns against 2.0 ns).

### Fix

`add_g` with `_add_rare` (components E and C), unchanged: they are written
for any `F<:IEEEFloat`. For `Float32` the certain-overflow threshold is
`2^127·(1 + 8ε)`.

### Verification

The entry 14 comparison was run for Double32 as well: 0 mismatches of 400,288
pairs for `-`.

### Result for `-`

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.5 to 2 | 2.04 | 2.08 | 2.10 | 0.97 |
| exact cancellation, y = x | 2.04 | 6.03 | 2.26 | 0.90 |
| difference overflows | 6.70 | 5.98 | 2.4 (measured on `+`) | 2.8 |

Target met on the fast path; exact cancellation lands at the edge of it (10 to
11% slower than 1.12.0, from 196% slower). With every component applied the
first two rows measured 2.07 and 2.28 ns.

---

## 17. Double64 `* word`

Report row: `x * 1.5` at 0.34 (1.51 ns in 1.12.0, 4.42 ns in 2.0).

### Cause

`mul_dbfp_db` checks its result twice, with two different mechanisms:

```julia
z = mul_ddfp_dd((x.hi, x.lo), y)          # checked transforms inside
return _pair(T, _ordinary(z[1]) ? z : _mul_slow(x.hi, x.lo, y, zero(T)))
```

`mul_ddfp_dd` is built from the *checked* transforms `two_prod` and
`two_hilo_sum`. Each tests `isfinite` and on failure calls the `@noinline`
`zero_error_result`. So the kernel carries two branches and two call sites, and
the operator then adds the `_ordinary` branch and a third call site. The
compiler keeps all three live, and the loop cannot keep its values in
registers across them. The pair-times-pair operator does not have this
problem because `mul_g` uses the branch-free `mul_pair_core`.

The checks inside the kernel are also redundant: any non-finite intermediate
leaves a non-finite or NaN high word, which `_ordinary` rejects.

### Fix: use the branch-free core that already exists

`mul_dbfp_db` in component F. The first step is the core:

```julia
z = mul_pair_word_core((x.hi, x.lo), y)
return _pair(T, _ordinary(z[1]) ? z : _mul_slow(x.hi, x.lo, y, zero(T)))
```

`mul_pair_word_core` (`src/arith/kernels.jl`) is the same schedule as
`mul_ddfp_dd` with `two_prod_` and `two_hilo_sum_`: one product, two `fma`,
three additions, no branch. Where every intermediate is finite the two give
the same words; where one is not, both produce a high word that is infinite or
NaN and the operator takes the total form either way.

Component F adds two things to that step, both measured in the merged form:
the test is `_ordinary_bits`, and the cold branch is `_mul_rare_word`, so a
zero or certainly infinite product does not run the total form.
`_mul_rare_word` must recompute with the two-pair core: given the word core's
result, the zero exit returned a zero low word of the wrong sign on 3% of a
test set (component C).

### Verification

Bit-identical to the current operator on 400,110 (pair, word) inputs: random
exponents over the whole range for both, products within three binades of
overflow and 70 of underflow, the word set to ±HI(x), and all combinations of
±0, ±Inf, NaN, ±`floatmax`, `floatmin`, the least subnormal, 1, 2 and 0.5.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| Double64 `x * 1.5` | 1.51 | 4.42 | 1.03 | 1.47 |

Target met. (Double32 `x * 1.5` was level with 1.12.0 at 1.60 ns and becomes
1.29 ns with the same change.) The "Fix" column is the first step alone. With
the integer test and every other component applied, Double64 measured 0.70 ns
and Double32 1.24 ns.

---

## 18. Double32 `+`

Report row: exact cancellation (`x + (-x)`) 0.34.

### Cause

The same as entry 14: a sum of exactly zero fails `_ordinary` in `add_g` and
runs `add_w` out of line (6.0 ns against 2.05 ns).

### Fix

`add_g` with `_add_rare` (components E and C), which are generic in the word
type.

### Verification

The entry 14 comparison for Double32: 0 mismatches of 400,288 pairs for `+`.

### Result for `+`

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.5 to 2 | 2.06 | 2.12 | 2.05 | 1.00 |
| exact cancellation, y = -x | 2.05 | 5.97 | 2.19 | 0.94 |
| sum overflows | 6.69 | 5.71 | 2.42 | 2.8 |

Target met.

---

## 19. Double32 `*`

Report rows: product underflows 0.58, operands 0.5 to 2 at 0.89, wide
magnitudes 0.89, product overflows 0.94.

### Causes

1. **The operator is not inlined** (entry 11, cause 1): 1.62 ns through
   `Base.:*`, 1.28 ns for the same kernel through an `@inline` wrapper.
2. **A zero product takes `_mul_slow`** (entry 11, cause 3). For Double32 the
   underflow row is dominated by something else, subnormal `Float32`
   intermediates in the core itself (17.7 ns in 1.12.0 too), and the total
   form on top adds 13 ns.
3. **The guard's floating-point compares.** `_ordinary(z[1])` is two compares
   on `abs(z[1])` feeding one branch. On the short `Float32` kernel that is a
   visible share of the time.

### Fix

Entry 11's Fix A (components G and C), with the guard on integer bits:
`mul_g` of component E. `_ordinary_bits` selects exactly the inputs
`_ordinary` does (component A). The method is generic: with the symmetric
kernel the integer test pays for Double64 as well (entry 11).

Double32 does not order its operands in 2.0 as it stands, so `x * y` and
`y * x` can differ in the last bits: 83,006 of 400,100 test pairs did. With
entry 11's Fix B adopted for every word type, the symmetric kernel replaces
Algorithm 11 here too. Double32 products then commute (0 mismatches of
400,100), their last bits change relative to 2.0, and the time is the same
to within 0.05 ns (last column of the table).

### Verification

Bit-identical to the current operator on 400,100 pairs (the entry 11 set, in
`Float32`): 0 mismatches.

### Result

| Inputs | 1.12 | 2.0 now | Fix, current kernel | Fix, symmetric kernel (adopted) | 1.12 ÷ adopted |
|--------|------|---------|-----|-----|------------|
| 0.5 to 2 | 1.42 | 1.60 | 0.85 | 0.90 | 1.58 |
| wide magnitudes, random signs | 1.45 | 1.62 | 0.90 | 0.93 | 1.56 |
| product overflows | 3.98 | 4.24 | 1.32 | 1.36 | 2.9 |
| product underflows | 17.73 | 30.83 | 18.10 | 18.14 | 0.98 |

Target met on every row with either kernel. With every component applied the
rows measured 0.90, 0.95, 1.37 and 18.2 ns. On the symmetric kernel the fix
was compared with the total form built on that kernel: 0 mismatches of
400,100.

---

## 20. Double64 `/ word`

Report row: `x / 1.5` at 0.65 (2.06 ns in 1.12.0, 3.15 ns in 2.0).

### Causes

`dvi_dbfp_db`:

```julia
z = dvi_ddfp_dd((x.hi, x.lo), y)
return _pair(T, _ordinary(z[1]) & _midrange(x.hi) ? z : _div_slow(x.hi, x.lo, y, zero(T)))
```

1. **Checks inside the kernel and again outside it**, as in entry 17.
   `dvi_ddfp_dd` branches on `isfinite(hi)` and uses the checked `two_prod` and
   `two_hilo_sum`; the operator then tests `_ordinary` and `_midrange`.
2. **Four floating-point compares feed the branch** (`|z| > 0`, `|z| < Inf`,
   `|xh| ≥ _small`, `|xh| < _big`).
3. **The upper bound `|xh| < _big`** sends every numerator above `floatmax/8` to
   the total form, a second core and a rescaling, where the first core's
   result is nearly always the answer (entry 12, cause 2).

### Fix

Component F: the branch-free core `div_pair_word_core`, and `dvi_dbfp_db`
with one test on integer bits (component A) covering both ends of the
numerator range:

```julia
z = div_pair_word_core((x.hi, x.lo), y)
return _pair(T, (_ordinary_bits(z[1]) & _midrange_bits(x.hi)) ? z : _div_rare_word(x.hi, x.lo, y))
```

- The arithmetic is `dvi_ddfp_dd`'s, operation for operation, so an ordinary
  result has the same words.
- The upper bound is not dropped outright (see "Implementation record",
  item 2): a numerator at or above `floatmax/8` goes to `_div_rare_word`,
  which returns the two-pair core's result where the total form's scaling
  is exact.
- The cold branch is `_div_rare_word` (component C), which returns an
  infinite or NaN word quotient directly and calls `_div_slow` for the rest.
- A `Float32` flush-mode band is not tested on the hot path here today, and
  this fix does not add one. `_div_rare` and `_div_slow` apply their own test
  once they are reached.

### Verification

Bit-identical to the current operator on 400,110 (pair, word) inputs including
numerators at `floatmax` and its predecessor, numerators within 70 binades of
the bottom, and the special-value combinations of entry 17: 0 mismatches.

### Result

| Variant | Double64 `x / 1.5` |
|---------|--------------------|
| 1.12 | 2.06 |
| 2.0 now | 3.15 |
| branch-free core, floating-point guard, both bounds | 2.56 |
| branch-free core, integer guard, both bounds (the fix, as implemented) | 1.72 |
| rejected: floating-point guard, no upper bound | 1.98 |
| rejected: integer guard, no upper bound | 1.53 |

Target met: 1.20 times faster than 1.12.0 (2.06 ÷ 1.72; 1.12 measured again
with the implemented tree at 2.07). The two rejected rows are prototypes
that return the wrong words for a numerator at or above `floatmax/8` with a
low word near the subnormal range; they are kept to show what the upper
bound costs, 0.19 ns.

---

## 21. Double32 `/ word`

Report row: `x / 1.5f0` at 0.75 (2.50 ns in 1.12.0, 3.33 ns in 2.0).

### Cause

The same as entry 20: a checked kernel inside a second guard, four
floating-point compares feeding the branch, and an upper bound on the
numerator tested by a compare of its own.

### Fix

`div_pair_word_core` and `dvi_dbfp_db` of component F, as in entry 20; both
are generic in the word type.

### Verification

The entry 20 comparison in `Float32`: 0 mismatches of 400,110.

### Result

| Variant | Double32 `x / 1.5f0` |
|---------|----------------------|
| 1.12 | 2.50 |
| 2.0 now | 3.33 |
| branch-free core, integer guard, both bounds (the fix, as implemented) | 2.01 |
| rejected: floating-point guard, no upper bound | 2.00 |
| rejected: integer guard, no upper bound | 1.48 |

Target met: 1.24 times faster than 1.12.0 (2.50 ÷ 2.01; 1.12 measured again
with the implemented tree at 2.53 to 2.56). The rejected rows are the
prototypes of entry 20, wrong for the same numerators.

---

## 22. Double32 `inv`

Report rows: arguments 1e3 to 1e20 at 0.79, 1e-20 to 1e-3 at 0.81. Arguments
0.1 to 20 are faster than 1.12.0.

### Causes

```julia
@inline function Base.inv(x::Double32)
    a = _bounded_float64(x)
    return a === nothing ? inv_db_db(x) : Double32(inv(a))
end
```

1. **Outside the window `0.0625 ≤ |hi| ≤ 32` the window test is paid and then
   the pair kernel runs anyway.** `_bounded_float64` does two range compares, a
   normal-or-zero test on the low word, and an exactness test before it
   returns `nothing`.
2. **The pair kernel's guard** is `_ordinary(z[1])`, two floating-point
   compares feeding the branch, in front of an out-of-line `_div_slow`. The
   kernel itself is the one 1.12.0 runs, operation for operation.
3. Inside the window, `Double32(::Float64)` is the general constructor (about
   4 ns where it is not folded); the split it needs here is two conversions.

### Fix

```julia
# src/arith/operators.jl
@inline function Base.inv(x::Double32)
    a = _bounded_float64(x)
    return a === nothing ? inv_db_db(x) : _pair32(inv(a))
end
```

with `_pair32` from component I, and `inv_g` from component E for the
arguments outside the window. Both select and return exactly what the current
code does. (This entry was measured with `inv_g` testing its result on
integer bits; component E's `inv_g` tests the argument, which entry 27 found
faster still.)

**Taken on 2026-12-08 (decision 4), with bounds of 2^-70 and 2^70**; see the
implementation record. As written when it was an option: widen the `Float64`
window to every pair that fits a `Float64` (`s = h + l` with `s - h == l`,
`|hi|` between 2^-100 and 2^100). It measured 2.5 ns on all three rows, and
its results are the correctly rounded reciprocal, which differs from the pair
kernel's result in the last bits for 24% of arguments outside the present
window. It is more accurate, but not bit-identical to 2.0.

### Verification

Bit-identical to the current `inv` on 600,016 arguments: exponents over the
whole range, the top five binades, 60 binades around the bottom (subnormal
heads included), zero low words, low words 60 binades below the head, and ±0,
±Inf, NaN, ±`floatmax`, `floatmin`, ±least subnormal. 0 mismatches.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| 0.1 to 20 | 3.36 | 3.18 | 2.89 | 1.16 |
| 1e-20 to 1e-3 | 3.37 | 4.16 | 3.56 | 0.95 |
| 1e3 to 1e20 | 3.36 | 4.24 | 3.62 | 0.93 |

Target met (within 7% outside the window, faster inside it). With component
E's `inv_g` and every other component applied the rows measured 2.93, 3.46
and 3.49 ns (within 3 to 4% outside the window).

---

## 23. Double32 `log10`

Entries 25, 26, 28, 30, 31, 33 and 37 share this cause and refer back here.

### Cause

Inside `0.1 ≤ x ≤ 20` the Double32 logarithm runs in `Float64` and is four
times faster than 1.12.0. Outside it, the widened route evaluates

```julia
Double32(log10(Double64(x)))
```

There are two places in the source where this composition is written, and
the fix applies to both:

- `_WidenedScalar` in `src/elementary/widened.jl`, used by `log10`, `sin`,
  `cos`, `asinh` and the other functions with no Double32 method of their own;
- `_double32_fallback` in `src/elementary/double32.jl`, used by `log`, `log2`,
  `tan` and the rest of `_DOUBLE32_WIDENED`, and the last line of
  `_double32_exp_fallback`.

1.12.0 ran its own Float32-pair kernel there (34.9 ns). The Double64 kernel is
faster than that on its own (26.6 ns), so the loss is in the two conversions,
and it is larger than their stand-alone cost (widening 1.4 to 2.2 ns,
narrowing 2.9 to 3.5 ns). Measured on `1e-30 to 0.05`, with the kernel held
fixed and only the conversions changed:

| Widening | Narrowing | ns |
|----------|-----------|----|
| `Double64(x)` (now) | `Double32(y)` (now) | 43.5 in the package, 51 to 55 written out in a script |
| one `two_hilo_sum_` | `Double32(y)` (now) | 40.2 |
| `Double64(x)` (now) | two conversions, no test | 33.1 |
| one `two_hilo_sum_` | two conversions, no test | 29.6 |

Two things follow.

1. **The widening constructor** (`_normalize_widened_words`) wraps the
   two-sum in three selects for zero and non-finite words. On this path the
   words are finite and the pair is canonical, so a bare `two_hilo_sum_` gives
   the same words. That alone is worth about 3 ns.
2. **The narrowing** is exact: it tests the dropped bits of the high word for
   a Float32 midpoint, tests that the remainder rounds to the same Float32 on
   its own (`_rounds_alone`), tests for subnormal and overflowing results, and
   branches to the general method when any test fails. Those tests sit after
   the last operation of a kernel whose serial latency (72 ns) is far above its
   loop time (27 ns), so consecutive calls overlap heavily, and the loop time
   reacts to anything added at the end of the chain much more than the
   operation count suggests. Serial latency barely moves between versions
   (Double32 `log10`: 67.2 ns in 1.12.0, 75.7 ns now), so this is lost overlap
   in a loop of independent calls and not extra work per call. Hardware
   counters were not available on the test machine, so the mechanism inside the
   processor was not isolated further.

### Fix

**Step 1, bit-identical.** Widen with the bare two-sum when the head is
finite and nonzero:

`_double32_widen` of component I.

For a finite nonzero head this returns the words `Double64(x)` returns: 0
mismatches of 2,000,000 pairs with heads from 2^-149 to `floatmax` and low
words that were zero, full length, short, or a single bit. It is wrong for a
negative zero, where the two-sum gives `+0.0` and the constructor keeps
`-0.0`, and it is not meant for infinities or NaN. One integer test,
`_ordinary_bits(h)` (component A), sends all of those to the current code.
This step alone measured 40.2 ns: 8% better than now, 15% short of 1.12.0.

**Step 2, adopted; changes results only at rounding ties.** Narrow with two
conversions where the argument guarantees a finite result that is not a
negative zero:

`_double32_narrow_plain` of component I, admitted by a range method on the
argument's high word. For the three logarithms the range is every positive
finite argument, `(0 < h) & (h < Inf32)`: each gives a finite logarithm, and
a zero result (at one) is `+0`.

Both steps together are `_double32_widened` of component I, called at the two
places named above and in `_double32_exp_fallback`. The admission must be on
the **argument**. Every form that tests the
result after the kernel lost the gain (see below).

The final `+ 0.0f0` is required. Without it a remainder that rounds to zero
from below leaves `-0.0f0` in the low word where `Double32(::Double64)`
stores `+0.0f0`; that was the only difference found in the first measurement
(every one of 22 differing results of `exp` and of several hundred thousand
of `sin` and `cos` for tiny arguments). The addition did not change the time.

**Where the plain split differs from `Double32(::Double64)`,** measured on
Float64 pairs built for each case (2,000,000 pairs a case):

| Case | Differs |
|------|---------|
| high word a `Float32`, or a `Float32` midpoint, any low word | never |
| subnormal high word | never |
| subnormal or zero low word (measured on function results: `exp` below -70, `sin` and `cos` of tiny arguments) | never |
| remainder after the high word exactly a `Float32` midpoint in `Float64`, low word below it | half the pairs: the last bit of the low word |
| value at or above the overflow threshold of `Float32`, or infinite | always (the plain split returns NaN) |
| negative zero | always (the plain split returns +0) |

So subnormal words need no exclusion. The range method has to exclude only
arguments whose result can overflow, be infinite or NaN, or be a negative
zero. The midpoint case is the adopted change: the low word's last bit goes
to the other neighbour, and the error of the pair rises from at most half a
unit of that bit to at most half a unit plus 2^-29 of it. It needs the
remainder `(h - Float32(h)) + l` to round, in `Float64`, exactly onto a
`Float32` midpoint, which a result with a full-length low word does about
once in 2^29 calls. It did not occur in any function result measured (more
than 23 million over the eight functions). It is common only for a Double64
value whose low word is many binades shorter than full length: 1% of pairs
built that way differed.

Ranges for the other functions are in their entries (25 to 37); every range
there was measured, not only derived.

### What was tried and did not work

All five are bit-identical to the current narrowing and all were slower than
it (47 to 60 ns against 43.5), so they should not be repeated:

- the current fast test with a concrete return type instead of `Union{Nothing,…}`;
- passing the two words to an out-of-line general method;
- all range tests on integer bit patterns (as in component A);
- a branch-free repair of the midpoint case by nudging the high word;
- a branch-free round-to-odd narrowing (which also differed on 994 of
  3,000,000 pairs at the subnormal and overflow edges).

A plain split followed by one range test on the result and an out-of-line
fallback was also bit-identical (0 mismatches of 2,000,014) and measured
57 ns.

### Verification

Step 1: same words as the current `log10` on the 2048 benchmark arguments of
the two outer domains (0 mismatches).

Step 2, for `log10`, `log` and `log2` each: same words as the exact narrowing
on 3,000,000 arguments with heads from the least subnormal (2^-149) to
`floatmax`, and on 1,000,000 arguments whose heads are within 64 units in the
last place of one. The low words were of four kinds: zero, full length, 30 to
90 binades short, and a single bit. 0 mismatches. The Float64 route was
bypassed for this measurement, so it covers every argument and not only those
that reach the fallback. At exactly one all three return `(0.0f0, 0.0f0)`,
as now.

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| 0.1 to 20 | 35.2 | 8.2 | 8.2 | 8.2 | 4.3 |
| 1e-30 to 0.05 | 34.9 | 43.5 | 40.2 | 33.4 | 0.87 / 1.04 |
| 50 to 1e30 | 35.0 | 43.7 | 40.4 | 33.2 | 0.87 / 1.05 |

The "Steps 1 and 2" column here and in entries 25 to 37 is `_double32_widened`
of component I, with its two tests in place and compared word for word with
the current function on the benchmark arguments (0 mismatches in every row).
It was timed in a script, where the `Float64` route's admission test does not
run in front of it; in the package that test comes first, as it does now. The
split alone, without the two tests, measured 29.5 ns.

Target missed with the bit-identical step alone (two attempts and five further
variants); met with step 2, which is adopted. The fast path inside `0.1 to 20`
is untouched. In the package with every component applied the two outer rows
measured 33.4 and 33.6 ns.

---

## 24. Double64 `+ word`, `- word`

### Cause

```julia
@inline function add_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = add_ddfp_dd((x.hi, x.lo), y)                 # two_sum(hi, y, lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_slow(x.hi, x.lo, y, zero(T)))
end
```

`add_ddfp_dd` and `sub_ddfp_dd` call the checked three-term `two_sum`. Each of
its three inner transforms (`two_sum`, `two_sum`, `two_hilo_sum`) tests its
own result for a non-finite value and branches to `zero_error_result`. The
operator then tests the result again with `_ordinary`. That is four tests and
three cold blocks around nine additions; 1.12.0 has none of them.

The inner tests are redundant here: when any intermediate is not finite the
high word of the result is not finite either, `_ordinary` fails, and
`_add_slow` computes the result from the operands.

### Fix

Use the branch-free three-term sum, which already exists in
`src/eft/errorfree.jl`, and keep the one test on the result:

```julia
z = two_sum3_(x.hi, y, x.lo)                  # add_dbfp_db
z = two_sum3_(x.hi, x.lo, -y)                 # sub_dbfp_db
z = two_sum3_(x, y.hi, y.lo)                  # add_fpdb_db
z = two_diff3_(x, y.hi, y.lo)                 # sub_fpdb_db
```

The four operators in full are in component F. The operand order of each
call is the order the current kernels use, so the ordinary results are the
same words. The word-first difference needs `two_diff3_`, the branch-free
form of the three-term `two_diff`, which component F adds; negating the pair
and adding does not give the current words in every case. The cold branch is
`_add_rare_word` (entry 15), and the four `Base.:+` and `Base.:-` word
methods get `@inline` (component G).

`_ordinary_bits` in place of `_ordinary` made no measurable difference here,
so `_ordinary` stays.

### Verification

Same words as the current operators on 400,110 pair and word operands: all
exponents, exact cancellation, results that are zero, subnormal, and
overflowing, and ±0, ±Inf, NaN in either operand. 0 mismatches.

### Result

| Operation | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|-----------|------|---------|-----|------------|
| `Double64 + 1.5` | 1.92 | 2.34 | 1.77 | 1.08 |
| `Double64 - 1.5` | 1.92 | 2.34 | 1.77 | 1.08 |

Target met. With every component applied both measured 1.78 ns.

---

## 25. Double32 `exp`

### Cause

The cause is that of entry 23. Inside `-64 ≤ x ≤ 80` the exponential runs in
`Float64` (5.1 ns against 37.9 in 1.12.0). Below -64 and above 80,
`_double32_exp_fallback` evaluates `Double32(exp(Double64(x)))`; only for
`x ≤ -87` does it use the clamped Float32 kernel. The Double64 kernel costs
16 ns, and the widening and exact narrowing around it bring the call to 46 ns.

### Fix

**Step 1, bit-identical.** Widen with `_double32_widen` (component I) in the
last line of `_double32_exp_fallback`.

**Step 2, adopted; changes results only at rounding ties.** Use
`_double32_narrow_plain` (component I) wherever the result cannot overflow.
The range is `(-150 <= h) & (h <= 88.5)`.

The exponential is positive, so a result that underflows is `+0` and needs no
exclusion; subnormal results and subnormal low words narrow correctly
(entry 23). The upper limit stays below `log(floatmax(Float32)) = 88.7228`,
past which the plain split returns NaN where the exact narrowing returns
`Inf` or `floatmax`: 197,932 of 200,000 arguments in `88.72 to 89` differed.
From 88.5 upward, and below -150, the exact narrowing stays.

In `_double32_exp_fallback` the final `Double32(exp(Double64(x)))` becomes
`_double32_widened(exp, x)` (component I); nothing else changes. The clamped kernel taken for `h ≤ -87`
when its test admits the argument is unchanged.

(The first measurement of this step showed 22 differing results of 1024 in
`-87 to -65`. All 22 were a `-0.0f0` low word, which the `+ 0.0f0` in
`_double32_narrow_plain` removes; none was a rounding difference.)

### Verification

Step 1: same words as the current `exp` on 3072 arguments in `-87 to -65`,
`-70 to -64.5` and `81 to 88` (0 mismatches).

Step 2: same words as the exact narrowing of the same Double64 result on
1,000,000 arguments in `-104 to -64`, 1,000,000 in `80 to 88.72` and 300,000
in `-150 to -104`, with the four kinds of low word of entry 23. 0 mismatches.
On the 1024 benchmark arguments of `-87 to -65`: 0 mismatches.

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| -60 to 80 | 37.9 | 5.1 | 5.1 | 5.1 | 7.5 |
| -87 to -65 | 37.9 | 46.1 | 41.4 | 21.7 | 0.92 / 1.75 |
| -70 to -64.5 | 37.9 | 34.5 | 28.4 | 21.3 | 1.33 / 1.78 |
| 81 to 88 | 37.9 | 31.0 | 25.7 | 21.3 | 1.47 / 1.78 |

Target met with the bit-identical step (within 9% in the worst domain); with
step 2 every row is 1.75 times as fast as 1.12.0 or better. In the package
with every component applied `-87 to -65` and `81 to 88` measured 22.2 and
21.9 ns.

---

## 26. Double32 `cos`

### Cause

The cause is that of entry 23. For `1e-6 ≤ |x| ≤ 1e-4` the cosine is within
2^-27 of one, the pair's low word carries the whole of `1 - cos(x)`, and a
`Float64` cannot hold it to the pair's precision, so the `Float64` route does
not admit these arguments and the fallback `Double32(cos(Double64(x)))` runs.
The Double64 cosine costs 34 ns here; the conversions bring the call to 46 ns.
(For `|x| ≥ 10` both versions spend about 455 ns in the wide argument
reduction, and the conversions are below 2% of that.)

### Fix

**Step 1, bit-identical.** `_double32_widen` in the widened route (component
I; the cosine goes through `_WidenedScalar`). For the cosine it is
worth 1 ns.

**Step 2, adopted; changes results only at rounding ties.** The range is
`abs(h) <= 4`. It includes zero and needs no band around the root. Measured:

- **Near the root.** The only root within the range is π/2. A pair close to
  it has a low word that fits a `Float64` with its head, so it takes the
  `Float64` route and never reaches the fallback. The pairs near π/2 that do
  reach it have low words too short for that route, and they stay a `Float32`
  rounding error away from the root: over 327,075 such arguments with heads
  within 64 units in the last place of `Float32(π/2)`, the smallest result
  was 2^-24.5 and the smallest low word 2^-57.3. 0 mismatches.
- **Tiny arguments.** For `|x| < 2^-62` the low word `-x²/2` of the result is
  subnormal, and for `|x| < 2^-75` it is zero and the result is `(1, 0)`.
  Both narrow correctly: 0 mismatches of 2,839,160 fallback arguments with
  heads from 2^-149 to 4.
- **Zero.** `cos(±0)` gives `(1.0f0, 0.0f0)`, as now.
- Beyond the range, 200,000 arguments with heads from 4 to 2^20 also gave 0
  mismatches. The range is kept at 4 because the wide argument reduction
  dominates there and nothing is gained.

### Verification

Step 1 returned the same words as the current `cos` on the 1024 benchmark
arguments in `1e-6 to 1e-4`. Step 2 returned the same words as the exact
narrowing on every argument of the measurements above (3,166,235 in the
range), with the four kinds of low word of entry 23.

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| -4 to 4 | 70.1 | 7.6 | 7.6 | 7.6 | 9.2 |
| 1e-6 to 1e-4 | 37.9 | 45.8 | 44.9 | 38.8 | 0.84 / 0.98 |
| 10 to 30 | 452.9 | 458.4 | not measured | not measured | 0.99 |
| 50 to 1000 | 459.0 | 463.9 | not measured | not measured | 0.99 |

Target missed with the bit-identical step (two attempts, and the five further
variants of entry 23); met with step 2, which is adopted. In the package with
every component applied the second row measured 38.2 ns.

---

## 27. Double64 `inv`

### Cause

The kernel (`unsafe_inv_core`) is the one 1.12.0 runs, operation for
operation. The 0.7 ns are the guard:

```julia
@inline function inv_g(h::F, l::F) where {F<:IEEEFloat}
    z = unsafe_inv_core(h, l)
    return _ordinary(z[1]) ? z : _div_slow(one(F), zero(F), h, l)
end
```

`_ordinary(z[1])` is two floating-point compares on the **result**. The branch
therefore waits for the whole kernel (a division, a fused multiply-add and a
three-term sum), and the compares and the out-of-line call sit in the loop
body. 1.12.0 tests the argument for NaN and infinity before the kernel and
nothing after it.

### Fix

Test the **argument** on its integer bits, and run the bare kernel where the
reciprocal is certain to be ordinary:

```julia
b = _magbits(h)
(b - lo) < (hi - lo) || return _inv_rare(h, l)      # lo, hi: bits of 4·floatmin, floatmax/8
return unsafe_inv_core(h, l)
```

`inv_g` and `_inv_rare` in full are in component E. `_inv_rare` is the
guarded kernel (`_ordinary_bits` on the result, then `_div_rare`), and it is
out of line on purpose: written inline after the test, as this entry first
had it, the compiler merged the two copies of the core in the operator and
the time rose to 4.8 ns.

One unsigned compare decides. For `4·floatmin ≤ |h| < floatmax/8` the
reciprocal's high word lies strictly between `8/floatmax` and `1/(4·floatmin)`,
which is finite, nonzero and normal, so `_ordinary` would have passed and the
result is the same pair. Zero, subnormal, very large, infinite and NaN heads
fail the compare (the magnitude bits of infinity and NaN are above `hi`, and
those of zero and subnormals wrap below `lo`) and take the current path.

The same change serves Double32 outside its `Float64` window (entry 22).

If the argument test is not wanted, replacing `_ordinary` by `_ordinary_bits`
alone measured 3.10 ns, which also meets the target.

### Verification

Same words as the current `inv` on 600,016 arguments: exponents over the whole
range, the top five binades, 60 binades around the bottom (subnormal heads
included), zero low words, low words 60 binades below the head, and ±0, ±Inf,
NaN, ±`floatmax`, `floatmin`, ±least subnormal, `4·floatmin`, `floatmax/8`.
0 mismatches for either form.

### Result

| Inputs | 1.12 | 2.0 now | Integer guard | Argument test | 1.12 ÷ fix |
|--------|------|---------|---------------|---------------|------------|
| 0.1 to 2 | 3.56 | 4.24 | 3.10 | 2.72 | 1.31 |
| 1e-200 to 1e200 | 3.56 | 4.26 | 3.10 | 2.72 | 1.31 |

Target met. The two columns are the kernel measured alone. In the operator
with every component applied, the argument test with `_inv_rare` measured
3.16 and 3.14 ns, 1.13 times as fast as 1.12.0.

---

## 28. Double32 `sin`

### Cause

The cause is that of entry 23. For `1e-6 ≤ |x| ≤ 1e-4` the `Float64` route
does not admit the argument and `Double32(sin(Double64(x)))` runs. The
Double64 sine costs 32 ns here; the conversions bring the call to 45 ns
against 37.7 ns for the Float32-pair kernel of 1.12.0. For `|x| ≥ 10` both
versions spend about 455 ns in the wide argument reduction.

### Fix

**Step 1, bit-identical.** `_double32_widen` in the widened route (component
I; the sine goes through `_WidenedScalar`).

**Step 2, adopted; changes results only at rounding ties.** The range is
`(0 < abs(h)) & (abs(h) <= 4)`. It excludes only zero. Measured:

- **Zero must be excluded.** `sin(-0.0)` is `-0.0`, and the plain split
  returns `+0.0` for a negative zero (entry 23). No other argument in the
  range has a zero result. `_double32_widened` already sends a zero argument
  to the current code before this test; the range states the condition so
  that it does not depend on that.
- **Near the root.** As for the cosine (entry 26), a pair close to π takes
  the `Float64` route. Over 327,009 fallback arguments with heads within 64
  units in the last place of `Float32(π)`, the smallest result was 2^-23.5
  and the smallest low word 2^-56.3. 0 mismatches.
- **Tiny arguments.** The result is close to `x`. Its low word can be
  subnormal for `|x|` below about 2^-41 and is zero for subnormal arguments.
  Both narrow correctly: 0 mismatches of 2,839,748 fallback arguments with
  heads from 2^-149 to 4.
- Beyond the range, 200,000 arguments with heads from 4 to 2^20 also gave 0
  mismatches; the range is kept at 4 for the reason given in entry 26.

A further option for a later decision: for `|x| < 2^-26` the sine of a
Double32 is `x - x³/6` to well beyond the pair's precision, and three pair
operations would replace the Double64 kernel altogether. It was not
prototyped.

### Verification

Step 1 returned the same words as the current `sin` on the 1024 benchmark
arguments in `1e-6 to 1e-4`. Step 2 returned the same words as the exact
narrowing on every argument of the measurements above (3,166,757 in the
range), with the four kinds of low word of entry 23.

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| -4 to 4 | 70.0 | 7.6 | 7.6 | 7.6 | 9.2 |
| 1e-6 to 1e-4 | 37.7 | 44.8 | 43.1 | 36.9 | 0.87 / 1.02 |
| 10 to 30 | 453.1 | 458.5 | not measured | not measured | 0.99 |
| 50 to 1000 | 458.0 | 463.3 | not measured | not measured | 0.99 |

Target missed with the bit-identical step (as in entry 23); met with step 2,
which is adopted. In the package with every component applied the second row
measured 36.3 ns.

---

## 29. Double32 `+ word`, `- word`

### Cause

The cause is that of entry 24: `add_dbfp_db` and `sub_dbfp_db` are generic in
the word type, and the checked three-term `two_sum` puts three non-finite
tests and their cold blocks inside the kernel, with a fourth test on the
result.

### Fix

The fix of entry 24 is generic and covers Double32 with no further change:
the four word sums and differences of component F, one `_ordinary` test,
`_add_rare_word` for the rest, and `@inline` on the operator methods.

### Verification

Same words as the current operators on 400,110 Double32 and Float32 operands,
drawn as in entry 24. 0 mismatches.

### Result

| Operation | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|-----------|------|---------|-----|------------|
| `Double32 + 1.5f0` | 1.87 | 2.18 | 1.76 | 1.06 |
| `Double32 - 1.5f0` | 1.87 | 2.18 | 1.78 | 1.05 |

Target met. With every component applied they measured 1.77 and 1.84 ns.

---

## 30. Double32 `log2`

### Cause

The cause is that of entry 23. The `Float64` route admits
`0.125 ≤ x ≤ 0.875` and `1.125 ≤ x ≤ 8`. Between them, near one, the
logarithm is small and its low word finer than a `Float64` holds, so
`Double32(log2(Double64(x)))` runs: 17.8 ns of kernel and 17 ns of
conversions and lost overlap.

### Fix

**Step 1, bit-identical.** `_double32_widen` in `_double32_fallback`
(component I). For `log2` this step reaches the target on its own.

**Step 2, adopted; changes results only at rounding ties.** The range method
of component I covers `log10`, `log` and `log2` together: every positive finite
argument. The band next to one is included. There the logarithm is small and
its low word smaller still, and at exactly one the result is `+0`; none of
that needs the exact narrowing (entry 23), and the measurement next to one
found no difference.

### Verification

Step 1: same words as the current `log2` on 2048 arguments in `0.9 to 1.1`
and `10 to 1e30` (0 mismatches). Step 2: the measurement of entry 23
(3,000,000 arguments over the whole range and 1,000,000 next to one, 0
mismatches).

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| 0.15 to 0.85 | 32.1 | 6.7 | 6.7 | 6.7 | 4.8 |
| 0.9 to 1.1 | 30.3 | 34.8 | 31.7 | 24.9 | 0.96 / 1.22 |
| 1.2 to 8 | 32.2 | 6.4 | 6.4 | 6.4 | 5.0 |
| 10 to 1e30 | 32.2 | 31.8 | 28.5 | 23.0 | 1.13 / 1.40 |

Target met with the bit-identical step; step 2 is adopted on top of it. In
the package with every component applied the second and fourth rows measured
25.1 and 22.7 ns.

---

## 31. Double32 `tan`

### Cause

Two causes add up for `0.6 ≤ |x| ≤ 1.5`, which lies outside the `Float64`
route (`|x| ≤ 0.5`):

1. The fallback is `Double32(tan(Double64(x)))`, with the conversion cost of
   entry 23.
2. The Double64 tangent on this domain is itself 10% slower than in 1.12.0
   (entry 34): the sine and cosine reconstruction calls guarded operators.

The domain also includes the band next to π/2 where `|cos x| < 0.1`. There
both versions evaluate the tangent in extended precision at about 500 ns a
call; 34 of the 1024 benchmark arguments fall in it and contribute 16 ns to
the mean in either version.

### Fix

1. Component J (unguarded kernels inside `sincos_circle`, entry 34), which is
   bit-identical and removes 9 ns from the Double64 tangent.
2. **Step 1 of entry 23**, bit-identical: `_double32_widen` in
   `_double32_fallback`, through `_double32_widened` (component I).
3. **Step 2 of entry 23**, adopted; it changes results only at rounding ties.
   The range is `(0 < abs(h)) & (abs(h) <= 4)`.

Zero is excluded for its sign (the fallback already returns a zero argument
unchanged before it reaches this test). Within the range the tangent of a
Float32 pair is finite and nonzero: the pairs nearest the pole at π/2 give a
large finite value and those nearest the root at π a small nonzero one, and
both narrowed correctly in the measurement below.

### Verification

Step 1 returned the same words as the current `tan` on the 1024 benchmark
arguments in `0.6 to 1.5`. Step 2 returned the same words as the exact
narrowing on 1,000,000 arguments with heads from 2^-149 to 0.5, 1,000,000 in
`0.5 to 1.5`, 300,000 in `1.5 to 4`, and 200,000 each with heads within 64
units in the last place of `Float32(π/2)` and of `Float32(π)`, with the four
kinds of low word of entry 23 and the `Float64` route bypassed. 0 mismatches.
Entry 34 gives the verification of the kernel change.

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | With component J as well |
|--------|------|---------|--------|---------------|------------------------|
| -0.5 to 0.5 | 63.9 | 6.6 | 6.6 | 6.6 | 6.3 |
| 0.6 to 1.5 | 89.5 | 100.5 | 100.5 | 97.0 | 85.2 |

The last column is the package with every component applied. Target met:
within 8.4% with steps 1 and 2 alone, and 5% faster than 1.12.0 with
component J as well.

---

## 32. Double32 `sqrt`

### Cause

```julia
@inline function sqrt_w(h::F, l::F) where {F<:IEEEFloat}
    (_small(F) <= h) & (h < F(Inf)) && return _sqrt_normalized((h, l), sqrt)
    ...
end
```

The kernel is the one 1.12.0 uses (`s = sqrt(h)`, `d = (fma(-s, s, h) + l) / 2s`)
with two additions:

1. **Normalization.** 1.12.0 returns `(s, d)` as computed. 2.0 passes it
   through `two_hilo_sum_`, three more additions at the end of the chain. The
   normalization is required: without it the result differs from the canonical
   pair on 9% of the arguments in `0.1 to 2` and 11% in `1e-30 to 1e30`
   (the correction `d` can exceed half a unit in the last place of `s`).
2. **The range test** in front of the kernel, two compares and a branch.

Measured separately on the benchmark arguments: kernel as in 1.12.0 1.08 ns;
with normalization 1.11 to 1.13 ns; with normalization and the range test
(the current code) 1.17 to 1.19 ns.

### Fix

No change is recommended. Three replacements for the range test were measured
and each was slower than the current one:

| Form | 0.1 to 2 | 1e-30 to 1e30 |
|------|----------|----------------|
| current (`(_small(F) <= h) & (h < Inf)`) | 1.17 | 1.19 |
| one unsigned compare on the bits of `h` | 1.32 | 1.33 |
| kernel first, then the same test | 1.34 | 1.37 |
| one floating-point compare (`(h - _small(F)) < Inf`) | 1.32 | 1.34 |

All three return the same words as the current code. The integer test that
helped division (entry 12) hurts here because it moves `h` to the integer
unit and back in front of a kernel that is only five operations long.

The floor for a result that is canonical and defined on every input is the
normalized kernel at 1.11 to 1.13 ns. The current code is within 0.06 ns of
that floor, and that remainder is the test that keeps negative, zero,
subnormal and infinite arguments correct.

### Result

| Inputs | 1.12 | 2.0 now | Best found | 1.12 ÷ now |
|--------|------|---------|------------|------------|
| 0.1 to 2 | 1.06 | 1.18 | 1.18 (current code) | 0.90 |
| 1e-30 to 1e30 | 1.08 | 1.20 | 1.20 (current code) | 0.90 |

Target missed by one to two percent after three attempts. The remaining
difference buys the canonical result, which the 2.0 accuracy rules require,
and total behaviour on special arguments.

---

## 33. Double32 `asinh`

### Cause

Double32 `asinh` has no `Float64` route. Every call is the widened route of
`src/elementary/widened.jl`, `Double32(asinh(Double64(x)))`, so two causes
add up:

1. The conversion cost of entry 23.
2. For `|x| < 2^54` the Double64 kernel is `_asinh_radical`, which is 7%
   slower than in 1.12.0 because its six pair operations are calls to guarded
   operators on one long dependency chain (entry 36).

1.12.0 ran the same radical formula directly on Float32 pairs.

### Fix

1. Component J (unguarded kernels in `_asinh_radical`, entry 36),
   bit-identical. It removed 22 ns from the Double64 function and 11.5 ns
   from the composition `Double32(asinh(Double64(x)))` when the two were
   measured in a script.
2. **Step 1 of entry 23**, bit-identical: `_double32_widen` in the widened
   route (component I; `asinh` goes through `_WidenedScalar`).
3. **Step 2 of entry 23**, adopted; it changes results only at rounding ties.
   The range is `(0 < abs(h)) & (abs(h) < Inf32)`.

Zero is excluded because `asinh(-0.0)` is `-0.0` and the plain split returns
`+0.0` for it (measured). Every other finite argument has a finite nonzero
result, at most 89.5 in magnitude.

### Verification

Step 1 returned the same words as the current `asinh` on 2048 benchmark
arguments in `-5 to 5` and `1e10 to 1e30`. Step 2 returned the same words as
the exact narrowing on 3,000,000 arguments of both signs with heads from
2^-149 to `floatmax`, with the four kinds of low word of entry 23. 0
mismatches. The composition with the kernel of entry 36 also returned the
same words on the benchmark arguments.

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| -5 to 5 | 83.4 | 91.5 | 88.6 | 83.1 | 0.94 / 1.00 |
| 1e10 to 1e30 | 58.0 | 60.4 | 58.2 | 48.7 | 1.00 / 1.19 |

Target met with the bit-identical step; step 2 is adopted on top of it. With
component J as well, in the package with every component applied, the rows
measured 67.7 and 44.8 ns: 1.23 and 1.29 times as fast as 1.12.0.

---

## 34. Double64 `tan`

### Cause

For `0.5 < |x| < 6.28125` the tangent is `s / c` from `sincos_kernel`, the
method 1.12.0 uses. The time divides as follows on `0.6 to 1.5`:

| Part | 1.12 | 2.0 now |
|------|------|---------|
| `sincos` and the quotient, arguments away from the pole | 69.5 | 77.4 |
| extended-precision tangent where `abs(cos x) < 0.1`, averaged over all arguments | about 16 | about 16 |
| whole call | 85.0 | 93.3 |

1. **The extended-precision band is the same in both versions.** 34 of the
   1024 arguments in `0.6 to 1.5` (71 in `-6.2 to 6.2`) have `|cos x| < 0.1`
   and cost about 500 ns each. Removing the admission test from a prototype
   brought the call to 76.9 ns, which confirms that this band accounts for the
   whole difference between the kernel time and the call time.
2. **The 8 ns are in `sincos_circle`.** Its reconstruction

   ```julia
   s = sin_part * cos_rest + cos_part * sin_rest
   c = cos_part * cos_rest - sin_part * sin_rest
   ```

   is four products, a sum and a difference through the scalar operators.
   Each operator tests its result and carries an out-of-line total form, and
   none of the tests can fail here: the table entries and the Taylor values
   are finite and at most one in magnitude.

Calling the division kernel directly, moving the rarely used routes out of
line, and taking the kernel call out of line each measured within 2 ns of the
current code, so the guards outside `sincos_circle` are not the cost.

### Fix

Use the unguarded kernels that `src/arith/batchops.jl` already defines for
this purpose. `_batch_mul` is the product the scalar `*` computes without its
guard, which is what makes the result identical. On 2.0 as it stands that
includes the operand ordering (`_ordered_mul_words`); calling `mul_pair_core`
directly without it changed 4.6% of results. With the symmetric kernel of
entry 11 adopted there is no ordering, `_batch_mul` is the bare kernel, and
the scalar `*` is the same kernel behind its guard, so the substitution
below holds unchanged. The times and the verification below were taken on
the current kernel; the product inside `sincos_circle` becomes a little
cheaper still on the symmetric one.

The two methods, `sincos_circle(x::Double64)` and
`_tan_circular_ratio(x::Double64, s, c)`, are in component J: the four
products, the sum and the difference become `_batch_mul`, `_batch_add` and
`_batch_sub`, and the quotient `_batch_div`. The quotient is safe unguarded
because the route admits it only for `|c| ≥ 0.1` and `|s|` above the root
limit.

`sin_circle` and `cos_circle` have the same shape and can take the same
change; they were not on the list and were not measured.

### Verification

Same words as the current code for both elements of `sincos_kernel` and for
`tan` on 398,905 arguments: uniform over `±6.28`, clustered within 2^-60 to 1
of every multiple of π/32 (the table points, the roots and the poles), small
arguments down to 2^-30, and heads with zero low words. 0 mismatches.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| -0.5 to 0.5 | 59.3 | 32.8 | 32.8 | 1.81 |
| 0.6 to 1.5 | 85.1 | 93.3 | 84.8 | 1.00 |
| -6.2 to 6.2 | 103.0 | 108.7 | 101.5 | 1.01 |
| 10 to 100 | 512.7 | 525.3 | not changed | 0.98 |

Target met. `sincos` itself improves from 75 to 68 ns on the same arguments.
With every component applied (the symmetric product kernel included) the
second and third rows measured 79.2 and 95.8 ns.

---

## 35. Double32 `hypot`

### Cause

Outside the `Float64` window (`0.0625 ≤ |hi| ≤ 32`, where the call is 6.4 ns
against 14.5 in 1.12.0) the pair kernel runs:

```julia
rh, rl = divide(yh, yl, xh, xl)              # r = smaller / larger
th, tl = multiply(rh, rl, rh, rl)            # r^2
sh, sl = sqrt_w(add(one(F), zero(F), th, tl)...)
return multiply(xh, xl, sh, sl)
```

Timed step by step on the benchmark's wide arguments (`1e-15` to `1e15`,
log-uniform):

| Step | ns |
|------|----|
| `smaller / larger` | 2.4 |
| `r * r` | 17.2 |
| `1 + t` | 2.2 |
| `sqrt` | 3.6 |
| `larger * s` | 3.6 |

**The square of the ratio is the cost, and the cause is subnormal
arithmetic.** When the two magnitudes are far apart, `r²` is tiny: of the
1024 squares, 50 are zero, 78 have a subnormal high word and 101 a subnormal
low word, and more have subnormal intermediate terms inside the product. Each
operation that produces or consumes a subnormal takes a microcode assist of
roughly 150 cycles. The subnormal low word then travels through `1 + t`, the
square root and the last product, which is why those steps are also slow.
1.12.0 has the same problem (34.8 ns); 2.0 adds the window test (2 ns) and
the guarded forms on top.

None of that arithmetic affects the result. When `y` is far enough below `x`,
`x · sqrt(1 + (y/x)²)` returns both words of `x` unchanged.

### Fix

Return `x` before the division when `y` is too small to reach the low word:

```julia
(yh * _hypot_far(F) < xh) & (abs(xl) * _hypot_low(F) >= xh) && return xh, xl
```

placed in `_hypot_words` after the zero test, with `_hypot_far(F)` =
`2^(cld(3p + 8, 2) + 1)` and `_hypot_low(F)` = `2^(2p + 4)` for precision
`p` (2^41 and 2^52 for Float32). Component K has the function in full.

Why the two conditions give the current result. With `y/x < 2^-k`
(`k = 40` for Float32) the kernel computes `1 + t = (1, t)`, its square root
`(1, t/2)`, and the product `(xh, xl + xh·t/2)` with `xh·t/2 < 2^-(2k+1)·xh`.
With `|xl| ≥ 2^-m·xh` (`m = 2p + 4`) the unit in the last place of `xl` is at
least `2^-(m+p-1)·xh`, and `2k + 1 ≥ m + p + 2` makes the correction less
than an eighth of that unit, so the low word rounds back to `xl`. A low word
that is zero or shorter than that fails the second condition and takes the
full kernel, as now. The comparisons are written as products so that an
overflow gives `Inf`, which decides each test the right way.

**Scope: every word type (decided).** The exit is in `_hypot_words`, with no test on the word type. For Float32 pairs the gain is
large and nothing is lost, because the `0.5 to 2` domain goes through the
`Float64` window first. For Float64 pairs the exit takes the wide domain from
21.9 to 8.2 ns and adds a compare to every call, so `0.5 to 2` goes from 15.3
to 17.5 ns. That cost on arguments of similar size is accepted for the gain
on arguments of different size. Measured alone, it leaves Double64 `hypot` on
`0.5 to 2` at 1.12.0's 16.3 ns plus 7%, inside the target. With the other
components applied the cost does not appear at all: the quotient and the
products inside the kernel are faster, and that row measured 12.4 ns.

The derivation above does not depend on which product kernel is in use: with
the second factor `(1, t/2)` both Algorithm 11 and the symmetric kernel of
entry 11 form `xl + xh·t/2` and round it back to `xl`.

### Verification

Same words as the current pair kernel on 2,000,000 Float32 pairs and
2,000,000 Float64 pairs, each in both argument orders: exponents over the
whole range including subnormal heads and the top three binades; ratios of
magnitude spread over three precisions, clustered within eight binades of the
shortcut's threshold, and across the whole exponent range; low words that are
zero, full length, a single bit, and up to 80 binades short; random signs.
0 mismatches.

The same 4,000,000 pairs were run again with the symmetric product kernel of
entry 11 in place, comparing the kernel with and without the exit: 0
mismatches.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| Double32, 0.5 to 2 | 14.5 | 6.4 | 6.5 | 2.2 |
| Double32, wide, log-uniform | 34.8 | 38.0 | 12.9 | 2.7 |
| Double64, 0.5 to 2 | 16.3 | 15.4 | 17.5 | 0.93 |
| Double64, wide, log-uniform | 21.5 | 21.7 | 8.2 | 2.6 |

On the symmetric product kernel the four rows measured 6.5, 12.4, 17.5 and
6.8 ns. With every component applied they measured 6.4, 10.8, 12.4 and
3.6 ns.

Target met. The shortcut takes 342 of the 1024 wide pairs; on the benchmark
arguments these include every pair whose squared ratio is zero or subnormal.

---

## 36. Double64 `asinh`

### Cause

```julia
@inline function _asinh_radical(x)
    isnan(x) && return x
    ax = abs(x)
    x2 = square(ax)
    u = ax + x2 / (1.0 + sqrt(1.0 + x2))
    return copysign(log1p(u), x)
end
```

This is the formula 1.12.0 uses. Measured in pieces on `-5 to 5`: computing
`u` alone 22.7 ns, `log1p(u)` alone 23.3 ns, the whole call 80 ns. The whole
is far more than the sum because the call is one dependency chain from the
argument to the result: square, sum, square root, sum, quotient, sum, then
the logarithm. Consecutive calls can overlap only as far as that chain
allows, so every operation added to it costs more than its stand-alone time.

2.0 lengthens the chain at each of the six pair operations: every operator
tests its result with two compares and carries an out-of-line total form,
and the two `1.0 + pair` sums go through the checked three-term `two_sum` of
entry 24. None of the tests can fail for a mid-range argument.

### Fix

Run the unguarded kernels of `src/arith/batchops.jl` where the argument makes
every intermediate ordinary, and keep the current body elsewhere:

```julia
if (0x1p-400 <= h) & (h < 0x1p53)                 # h = HI(abs(x))
    one64 = Double64(1.0)
    x2 = _batch_square(ax)
    u = _batch_add(ax, _batch_div(x2, _batch_add(one64, _batch_sqrt(_batch_add(one64, x2)))))
    return copysign(log1p(u), x)
end
```

The method in full is in component J.

For `2^-400 ≤ |x| < 2^53` the square lies in `[2^-800, 2^106)`, `1 + x²` and
its square root are at least one and finite, the denominator is at least two,
and the quotient is at least `2^-801`. Every intermediate is finite, nonzero
and far from the subnormal range, which is the condition under which each
guarded operator returns its kernel's result. `1.0 + pair` is written as a
pair sum with a zero low word; the verification below covers that these two
forms agree here. Keep the generic method for the other word types.

`acosh`, `atanh` and the reciprocal forms in the same file have the same
shape and would take the same change; they were not on the list and were not
measured.

### Verification

Same words as the current `asinh` on 400,011 arguments: exponents from -8 to
8, exponents over the whole range from the least subnormal to the top binade,
six binades either side of each threshold (`2^-400` and `2^53`), heads with
zero low words, both signs, and ±0, ±Inf, NaN, both threshold values and
their predecessors, `floatmax`, and the least subnormal. 0 mismatches.

### Result

| Inputs | 1.12 | 2.0 now | Fix | 1.12 ÷ fix |
|--------|------|---------|-----|------------|
| -5 to 5 | 74.9 | 79.8 | 58.0 | 1.29 |
| -64 to 64 | 75.1 | 81.1 | 58.5 | 1.28 |
| 1e17 to 1e300 | 38.8 | 34.6 | not changed | 1.12 |

Target met. In the package with every component applied the first two rows
measured 62.5 and 64.9 ns (1.20 and 1.16 times as fast as 1.12.0); the "Fix"
column was measured in a script.

---

## 37. Double32 `log`

### Cause

The cause is that of entry 23, on the same band as entry 30. The `Float64`
route admits `0.125 ≤ x ≤ 0.875` and `1.125 ≤ x ≤ 8` (6.4 ns against 35 in
1.12.0). For `0.875 < x < 1.125` the logarithm is small, its low word is
finer than a `Float64` holds, and `Double32(log(Double64(x)))` runs: 18 ns of
kernel and 16 ns of conversions and lost overlap.

### Fix

**Step 1, bit-identical.** `_double32_widen` in `_double32_fallback`
(component I). For `log` this step reaches the target on its own.

**Step 2, adopted; changes results only at rounding ties.** The range method
of component I covers `log10`, `log` and `log2` together: every positive
finite argument, the band next to one included.

### Verification

Step 1: same words as the current `log` on 2048 arguments in `0.9 to 1.1` and
`10 to 1e30` (0 mismatches). Step 2: the measurement of entry 23 (3,000,000
arguments over the whole range and 1,000,000 next to one, 0 mismatches).

### Result

| Inputs | 1.12 | 2.0 now | Step 1 | Steps 1 and 2 | 1.12 ÷ fix |
|--------|------|---------|--------|---------------|------------|
| 0.15 to 0.85 | 34.9 | 6.5 | 6.5 | 6.5 | 5.4 |
| 0.9 to 1.1 | 32.3 | 34.5 | 31.4 | 24.8 | 1.03 / 1.30 |
| 1.2 to 8 | 35.0 | 6.4 | 6.4 | 6.4 | 5.5 |
| 10 to 1e30 | 35.0 | 31.7 | 28.2 | 23.3 | 1.24 / 1.50 |

Target met with the bit-identical step; step 2 is adopted on top of it. In
the package with every component applied the second and fourth rows measured
25.3 and 23.0 ns.

---

## Summary of outcomes

| Outcome | Entries |
|---------|---------|
| Target met, results unchanged | 12 to 15, 17, 18, 20 to 22, 24, 25, 27, 29, 30, 33 to 37 |
| Target met with the symmetric product kernel (decision 3: last bits of products change) | 11, 19 (19 meets it on either kernel) |
| Target met with the plain narrowing (decision 1: last bit of the low word at rare ties) | 23, 26, 28, 31 |
| Target met on the fast path, at the edge elsewhere | 16 (exact cancellation) |
| Target met on the common rows, missed for large quotients | 1, 2, 3, 5, 6, 7, 8, 10 |
| Target missed narrowly | 9 (2 points, first row), 32 (1 to 2 points, no change recommended) |
| Target missed | 4 (fast path 3.7 times faster than now, still slower than 1.12.0) |

The plain narrowing is also adopted for entries 25, 30, 33 and 37, which met
the target without it and are faster with it.

The individual entries are the authority where this table and an entry
differ; the table is a reading aid.

The shared pieces are written once, in "Shared components" near the top, with
the order in which to implement them; the measured `_double32_plain_range`
methods are in component I. "The merged form, verified and timed" gives the
result of applying them together.
