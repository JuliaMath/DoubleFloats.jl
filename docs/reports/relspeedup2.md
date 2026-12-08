# Relative speedup of the CPU math functions and arithmetic, 2.0 over 1.12.0

Speedup is the 1.12.0 time divided by the 2.0 time. Above 1 means the 2.0 source is faster. All timings are from Julia 1.12.7 only. The report has three parts: the elementary and root functions, the four arithmetic operations (`+ - * /`), and the integer-valued division family (`div rem fld cld mod`).

This is the report as regenerated on 2026-12-08 after the changes of [docs/newfixes.md](../newfixes.md), from the seventh benchmark run made on the changed tree. The first two runs found rows that had lost time, described under "Rows that had lost time" below; the third was the first without any; the fourth and fifth followed the shorter exact remainder and the new quotient tiers described under "Integer-valued division"; the sixth followed the wider Float64 route of the Double32 reciprocal; the seventh followed the branch-free sums of the remainder kernel and the lifting of its bound on the quotient, made for `GPUDouble32` on a device (docs/benchtable.md) and shared by the host. The first run (commit `fdb00d94`) is the "before" in every table: "2.0 before" is the 2.0 time of that run, on the same harness, inputs, machine and core.

## Setup

- A: registered DoubleFloats 1.12.0. B: this working tree (branch `upstream`, version 2.0.0-DEV, with uncommitted changes in `src/`: the changes of `docs/newfixes.md`, the flush-mode exit of the sum, the `GPUDouble32` quotient and remainder, the two product kernels described below, the shorter exact remainder, the second and third quotient tiers, and the wider Float64 route of the Double32 reciprocal).
- Julia 1.12.7 for the driver and for every worker process. Julia reports the CPU as `alderlake`. The run was pinned to one core with `taskset -c 2`.
- Harness: [benchmark/studies/relspeedup.jl](../../benchmark/studies/relspeedup.jl), unchanged since the first run. Run it as `taskset -c 2 julia +1.12 benchmark/studies/relspeedup.jl 1.12.0 path:. 3`. The exactness check in [benchmark/studies/divrem_exactness.jl](../../benchmark/studies/divrem_exactness.jl) was run again against both versions.
- Each entry fills a 1024-element destination with `f(x)` or `f(x, y)` from stored inputs that are identical in both versions. The time is the minimum of 300 samples of 4 passes, then the minimum over 3 alternating rounds, in nanoseconds per call.
- Inputs are normalized pairs: a head drawn from the domain, plus a low word of up to a quarter ulp of the head. Domains marked log-uniform draw magnitudes log-uniformly. Operations with a word operand use the constant 1.5.
- 237 entries: 131 for Double64 and 106 for Double32. Raw data is in [relspeedup2.tsv](relspeedup2.tsv).
- Reproducibility: the 1.12.0 times of this run and of the first run differ by 0.1% at the median and by under 1.6% for 95% of the entries; the largest difference is 7%, in a `cld` entry; the 1.12.0 times of the `div`, `fld` and `cld` entries for large quotients move between runs. The complete table of this run, with each row's time relative to the first run, is in [docs/btable.md](../btable.md).

## Fast-path domains

The "Fast path" column says where the domain lies relative to the input-dependent fast paths in the 2.0 source. The labels are those of the first run, so that rows can be compared; where the fixes changed what a label means, the text below says so.

- `in`: inside a 2.0 route or kernel specific to that input range. `out`: outside it, so 2.0 takes its general or total route for that input. `mixed`: only some inputs of the domain take the fast route. `any`: the function has no input-dependent fast path for that type, or both versions share the algorithm.
- Double64 math ranges (from `src/elementary/`): `exp` −670 to 709.78; `log`, `log2` 2^−500 to 2^500; `log1p` |x| ≤ 0.125; `expm1` |x| ≤ 1; `sin`, `cos` Taylor kernel |x| ≤ π/32 and circle reduction below 6.28125, with a Float128 or MPFR route beyond; `tan` |x| ≤ 0.5 and the circle route below 6.28125; `atan` |x| ≤ 1.1e−16 and |x| ≤ 1; `sinh`, `cosh`, `tanh` central |x| ≤ 1 and the exponential routes beyond.
- Double32 math ranges (from `_double32_range` and `_machine_range`): `exp` −64 to 80; `exp2` −96 to 112; `log`, `log2` 0.125 to 0.875 and 1.125 to 8; `log10` 0.0625 to 32; `log1p` 2^−40 to 0.0625; `expm1`, `tan` 2^−40 to 0.5; `atan`, `sinh`, `cosh`, `tanh` 2^−40 to 1; `sin`, `cos` 2^−10 to 4; `inv` 0.0625 to 32 at the first run, and 2^−70 to 2^70 now, so the two `inv` rows labelled `out` take the Float64 route as well. Double32 `asin`, `acos`, `asinh`, `acosh` and `atanh` go through Double64 in both versions, and Double32 `exp10` has no route, so these are `any`. Outside these ranges Double32 computes in Double64 and narrows the result; the fixes replaced that narrowing with a plain one where the result's magnitude allows it.
- Arithmetic (`src/arith/totals.jl`, `operators.jl`): `+ - * /` run a bare kernel and leave it, through an out-of-line call, unless the result is finite and nonzero. Division also leaves when the numerator is below `_small` (about 1.3e−292 for Double64, 7.9e−31 for Double32) or at or above `_big` (floatmax/8). Entries named for overflow, underflow, exact cancellation or a numerator beyond those thresholds are `out`. Since the fixes, the out-of-line call settles a zero result, a certain overflow and a large numerator in a few operations and runs the total form only for what remains, of which the benchmark has two rows: Double64 `/` with a numerator below the threshold and Double32 `*` with an underflowing product.
- `div`, `rem`, `fld`, `cld`, `mod` (`src/contract/divrem.jl`): the quotient and remainder are exact in 2.0. In the first run every call ran integer division: in 128 bits where all four words of both Double64 operands lie within 126 bits of one another (`in`), in `BigInt` elsewhere (`out`), and in fixed limbs for Double32 (`any`). Since the fixes a floating-point kernel returns the same results, and the integer division remains for operands the kernel declines. For the quotient alone there are three tiers, each returning only what it can prove: one division of the high words, for a quotient below 2^49 (Double64) that is not close to an integer; the pair quotient, up to 2^96; and the pair quotient corrected once from its exact residual, for any larger quotient. Double32 does the same work in Float64 when both pairs fit one. For the remainder, a quotient below 2^49 takes one pass: the residual `x - q y` as four exact words, one of them from a single fused operation; a larger quotient takes several passes of a longer residual. The labels `in`, `out` and `mixed` therefore no longer mark a difference in route for these rows; the cost now follows the size of the quotient.

## Summary

### Elementary and root functions

| Type | Fast path | Entries | Geometric mean | Smallest | Largest | Entries below 0.95× | Geometric mean before |
|:--|:--:|--:|--:|--:|--:|--:|--:|
| Double64 | in | 42 | 1.73× | 1.00× | 47.44× | 0 | 1.66× |
| Double64 | out | 11 | 1.16× | 0.97× | 1.81× | 0 | 1.15× |
| Double64 | any | 20 | 2.07× | 1.00× | 8.26× | 0 | 1.78× |
| Double32 | in | 18 | 7.73× | 1.16× | 20.31× | 0 | 7.50× |
| Double32 | out | 26 | 1.20× | 0.99× | 1.74× | 0 | 0.99× |
| Double32 | any | 24 | 1.74× | 0.91× | 7.74× | 2 | 1.57× |

- **No Double64 entry is below 0.97×**, and the only entries below 0.95× in either type are the two Double32 `sqrt` rows (0.91×, 1.16 to 1.20 ns against 1.06 to 1.08 ns), which the fixes did not change. The first run had 20 entries below 0.95×. **No entry of the report, in any part, takes more than 2% longer than in the first run**; the largest increase is 1.2%, which is within the noise of the timer. (The fifth run had shown Double64 `cbrt` 2.4% slower and `asinh`, Double64 `hypot` and Double32 `* word` slower than in the third; none of their code had changed, and in this run they are back at their earlier times.)
- **Rows the fixes moved, Double32 outside the fast-path ranges** (geometric mean 0.99× before, 1.20× now): `exp` below −64 and above 80 (0.82× to 1.72×, 1.22× to 1.75×), `log` and `log2` near 1 and above 8 (0.87 to 1.10× before, 1.17 to 1.47× now), `log10` outside 0.0625 to 32 (0.80× to 1.06×), `sin` and `cos` below 2^−10 (0.83 to 0.84× to 0.99 to 1.04×), `inv` outside 0.0625 to 32 (0.79 to 0.81× to 1.17×: 0.97 to 0.99× after the first fixes, then the Float64 route was widened to 2^−70 to 2^70, which also brings the worst error there from 1.4 to 0.7 of a last place and changes the last bits of about half the results in the added range), `tan` 0.6 to 1.5 (0.89× to 1.06×).
- **Rows the fixes moved, through the arithmetic inside them:** `hypot` with far-apart magnitudes (Double64 0.99× to 5.68×, Double32 0.92× to 3.04×), `asinh` (Double64 0.93 to 0.94× to 1.28 to 1.29×, Double32 0.91× to 1.32×), Double64 `tan` on the circle route (0.91 and 0.95× to 1.05 and 1.07×), Double64 `inv` (0.83 to 0.84× to 1.14×), and Double64 `acosh` below 64, `atanh` below 0.5, `tanh` above 1, `sinpi` and `cospi` (11 to 13% less time than before).
- **Rows that had lost time, and the remedies.** The first run on the changed tree showed 25 rows taking 4 to 9% more time than before the fixes (0.7 to 2.7 ns per call): 22 Double64 rows in `exp`, `exp2`, `expm1`, `log`, `log2`, `log10`, `log1p`, `sinh`, `cosh`, `tanh`, `atan` and `tan`, and Double32 `exp10` and `exp2`. The cause was the product kernel. The fixes had made `mul_pair_core` symmetric in its operands, for the operator `*`; that form has one product, one fused operation, two sums and a halving more than the one-order form, and two more operations in the chain from the operands to the low word. The elementary kernels call `mul_pair_core` inside chains of products and never needed the symmetry. Putting the one-order kernel back under them, alone, returned every one of the 25 rows to its earlier time (`exp` 16.75 to 16.02 ns, `log10` 28.7 to 26.6 ns, `atan` 54.2 to 51.4 ns). The source now has both: `mul_pair_core`, the one-order form (Joldeş, Muller and Popescu, Algorithm 11) as before the fixes, for the elementary kernels, and `mul_pair_sym_core` for `*`, its guarded and total forms, and the batch kernels that must return the operator's words (`_batch_mul`, `_panel_product`, the batch `hypot` and the two batch powers). A second run then left one row 2.6% slower than before the fixes, Double32 `log2` on 1.2 to 8 (6.43 to 6.60 ns), while `log2` on 0.15 to 0.85 had gained 0.3 ns: the same code on both, moved by the larger route for arguments outside the range, which the fixes had inlined beside it. That route is now out of line for `log` and `log2` (6.45 ns). It costs those two functions about 1 ns outside the range (23.8 to 26.1 ns, against 31.7 to 34.8 ns before the fixes).
- **Largest gains over 1.12.0, Double64:** `atan` below 1.1e−16 (47×), `log1p` for tiny arguments (12×), `cbrt` (7 to 8×), `hypot` with far-apart magnitudes (5.7×), `sinpi`/`cospi` (4.9 to 5.5×), `sinh` at |x| ≤ 1 (3.9×) and `expm1` for |x| ≤ 0.3 (3.4×).
- **Largest gains over 1.12.0, Double32:** `atan` (19 to 20×), `expm1` (16×), `sinh` and `cosh` at |x| ≤ 1 (14 to 16×), `tanh` (13×), `tan` (10×), `sin` and `cos` (9.6×), `exp` (8.0×) and `cbrt` (7.7×).
- **Unchanged from 1.12.0:** `asin`, `acos`, `atan(y, x)` and Double64 `sqrt`. `asin` and `acos` are the slowest functions in both versions.

### Arithmetic

| Type | Fast path | Entries | Geometric mean | Smallest | Largest | Entries below 0.95× | Geometric mean before |
|:--|:--:|--:|--:|--:|--:|--:|--:|
| Double64 | in | 14 | 1.27× | 1.09× | 2.23× | 0 | 0.81× |
| Double64 | out | 9 | 1.71× | 0.69× | 3.89× | 1 | 0.49× |
| Double32 | in | 14 | 1.12× | 1.03× | 1.46× | 0 | 0.90× |
| Double32 | out | 9 | 1.39× | 0.87× | 2.75× | 2 | 0.49× |

- **Where the kernel runs, every entry is now faster than 1.12.0:** `+` and `-` 1.07 to 1.16×, Double64 `*` 1.54 to 1.55× (0.69 to 0.70× before), Double32 `*` 1.17 to 1.20× (0.89×), `/` 1.26× for Double64 and 1.06× for Double32 (0.75 to 0.76×), `+ word` and `- word` 1.03 to 1.09× (0.82 to 0.86×), `/ word` 1.21 to 1.25× (0.65 to 0.75×), `* word` 2.24× for Double64 and 1.43× for Double32 (0.34× and 1.00×).
- **Exact cancellation** (`x - x`, `x + (-x)`) runs at 1.03 to 1.14× (0.31 to 0.34× before): the zero result still leaves the kernel, and the exit now returns it directly.
- **Overflow:** sums, differences, products and quotients that overflow run at 1.3 to 3.9× (0.45 to 1.17× before). A Double64 product that underflows runs at 1.29× (0.13× before).
- **Three entries remain below 0.95×:** Double64 `/` with a numerator below the scaling threshold, 0.68× (13.9 ns against 9.5 ns; 0.65× before), which runs the total form with its rescaling; Double32 `/` with a numerator above the threshold, 0.87× (2.05 ns against 1.79 ns; 0.31× before), which leaves the kernel and returns from the exit; and Double32 `*` with an underflowing product, 0.94× (18.9 ns against 17.7 ns; 0.58× before), where both versions spend their time on subnormal results.

### Integer-valued division: div, rem, fld, cld, mod

| Type | Fast path | Entries | Geometric mean | Smallest | Largest | Entries below 0.95× | Geometric mean before |
|:--|:--:|--:|--:|--:|--:|--:|--:|
| Double64 | in | 10 | 2.65× | 1.52× | 5.02× | 0 | 0.13× |
| Double64 | out | 20 | 0.88× | 0.16× | 4.11× | 10 | 0.005× |
| Double64 | mixed | 5 | 2.65× | 1.71× | 4.31× | 0 | 0.013× |
| Double32 | any | 15 | 1.30× | 0.38× | 3.30× | 2 | 0.050× |

- **Quotients below 2^49 are faster than 1.12.0 in every function, and exact.** Double64, x in 0.5 to 20 and y in 0.5 to 2: `div` 1.27 ns (4.3×), `fld` and `cld` 1.42 ns (2.4×), `rem` 5.45 ns (3.1×), `mod` 5.71 ns (1.7×). Double32: `div` 1.10 ns (3.3×), `fld` and `cld` 1.22 to 1.25 ns (2.3 to 2.4×), `rem` 6.33 ns (1.6×), `mod` 6.71 ns (1.2×). The first run took 47 to 51 ns for Double64 and 59 to 64 ns for Double32. Double64 keeps these times up to x of 1e12 against y down to 1e−3 (`div` 1.38 ns, `rem` 5.72 ns, `mod` 6.09 ns), where the first run took 490 to 1310 ns.
- **`mod` and `rem` were the last rows of this range below 1.12.0, and no longer are.** After the first fixes `mod` stood at 0.56 to 0.59× for Double64 and 0.86 to 0.88× for Double32 (16.5 to 17.4 ns and 9.6 to 10.0 ns), and `rem` at 1.01 to 1.07×: both paid for a residual of seven exact words. The residual is now four exact words (the high part `xh - q yh` is one fused operation, exact whenever its result is no larger than `yh`, which is tested on every call), the acceptance test is one rounding check, and the proved pair is stored without being normalized a second time. Double64 `mod` is at 1.52 to 1.71× and `rem` at 2.98 to 3.13×; Double32 `mod` at 1.24 to 1.26× and `rem` at 1.58 to 1.60×.
- **The quotient alone is now within 0.76 to 1.44× of 1.12.0 for large quotients, where it was at 0.075 to 0.89×.** Double64 with x in 1e15 to 1e18 (quotients of 2^49 to 2^61): `div` 5.88 ns (1.09×), `fld` 5.95 ns (0.87×), `cld` 6.13 ns (0.86×), against 10.5 to 10.6 ns before; the second tier no longer branches on whether the quotient's high word is an integer, which it is for about half of these inputs. x in 0.5 to 2 against y in 1e−20 to 1e−10: 4.23 to 4.27 ns (0.99 to 1.44×), against 6.6 to 6.9 ns. Wide magnitudes with random signs, where a third of the quotients are above 2^96: 6.35 to 6.42 ns (0.76 to 0.95×), against 69 ns before and 1520 to 1580 ns in the first run; those quotients took several passes of the remainder kernel and now take the pair quotient and one correction. Double32, wide magnitudes: 3.23 to 3.38 ns (1.04 to 1.43×), against 20 ns, and 3.91 to 4.05 ns before the seventh run (pairs that do not fit one Float64 and have a quotient above 2^80 took the limb kernel until its bound on the quotient was lifted); for x in 1e3 to 1e6, `fld` and `cld` 3.05 to 3.10 ns (1.05 to 1.06×, 0.88 to 0.91× before) and `div` 2.94 ns (1.46×). In the rows for large quotients the 1.12.0 time itself moved by up to 17% between runs (Double64 `cld`, wide: 5.17, 4.38 and 5.08 ns in three runs), so those ratios are less certain than the others.
- **What remains below 1.12.0 is the remainder for quotients of 2^49 and above, where 1.12.0 is wrong.** Double64 with x in 1e15 to 1e18: `rem` and `mod` 47.0 to 47.3 ns (0.27 to 0.38×); in this domain the 1.12.0 quotient is wrong for 81 of 2000 pairs and its remainder by up to a whole divisor (next table). x in 0.5 to 2 against y in 1e−20 to 1e−10: 29.1 ns (0.39 to 0.60×). Wide magnitudes: 61 to 71 ns (0.17 to 0.29×). Double32, wide magnitudes: 16.6 to 25.8 ns (0.38 to 0.67×). The seventh run took 6 to 25% off these rows: the sums of the multi-pass kernel no longer test for an overflow that its guards exclude. The exact remainder for such a quotient still takes two or more passes.

#### What the exactness buys

`benchmark/studies/divrem_exactness.jl` compares `rem` and `div` with a 600-bit reference on 2000 random pairs per row. The largest remainder error is given relative to |y|. A 2.0 error near 5e−33 (Double64) or 1.6e−15 (Double32) is the rounding of the exact remainder to a pair. Run again on this tree, it returns the figures of the first run.

| Type | x range | y range | 1.12.0 largest `rem` error | 2.0 largest `rem` error | 1.12.0 `div` wrong | 2.0 `div` wrong |
|:--|:--|:--|--:|--:|--:|--:|
| Double64 | 0.5 to 20 | 0.5 to 2 | 3.4e−31 | 5.5e−33 | 0 | 0 |
| Double64 | 1e3 to 1e6 | 0.5 to 2 | 1.3e−26 | 5.9e−33 | 0 | 0 |
| Double64 | 1e15 to 1e18 | 0.5 to 2 | 1.0 | 5.5e−33 | 81 | 0 |
| Double32 | 0.5 to 20 | 0.5 to 2 | 5.9e−14 | 1.6e−15 | 0 | 0 |
| Double32 | 1e3 to 1e6 | 0.5 to 2 | 5.4e−9 | 1.6e−15 | 0 | 0 |

At x near 1e15 to 1e18 the 1.12.0 remainder is wrong by up to a whole divisor, and its integer quotient is wrong for 81 of 2000 pairs.

## Entries below 0.95×

Math functions:

- Double32 `sqrt`, 1e-30 to 1e30: 0.91× (1.12.0 1.08 ns, 2.0 1.20 ns; before the fixes 0.91×)
- Double32 `sqrt`, 0.1 to 2: 0.91× (1.12.0 1.06 ns, 2.0 1.16 ns; before the fixes 0.90×)

Arithmetic:

- Double64 `/`, numerator below the scaling threshold: 0.69× (1.12.0 9.52 ns, 2.0 13.86 ns; before the fixes 0.65×)
- Double32 `/`, numerator above the scaling threshold: 0.87× (1.12.0 1.79 ns, 2.0 2.06 ns; before the fixes 0.31×)
- Double32 `*`, product underflows: 0.94× (1.12.0 17.73 ns, 2.0 18.81 ns; before the fixes 0.58×)

Integer-valued division:

- Double64 `mod`, wide magnitudes, random signs: 0.16× (1.12.0 11.68 ns, 2.0 70.8 ns; before the fixes 0.007×)
- Double64 `mod`, x 1e15 to 1e18, y 0.5 to 2: 0.27× (1.12.0 12.53 ns, 2.0 47.3 ns; before the fixes 0.010×)
- Double64 `rem`, wide magnitudes, random signs: 0.29× (1.12.0 17.34 ns, 2.0 60.5 ns; before the fixes 0.011×)
- Double64 `rem`, x 1e15 to 1e18, y 0.5 to 2: 0.38× (1.12.0 17.67 ns, 2.0 47.0 ns; before the fixes 0.014×)
- Double32 `mod`, wide magnitudes, random signs: 0.38× (1.12.0 9.94 ns, 2.0 25.8 ns; before the fixes 0.068×)
- Double64 `mod`, x 0.5 to 2, y 1e-20 to 1e-10: 0.39× (1.12.0 11.39 ns, 2.0 29.1 ns; before the fixes 0.008×)
- Double64 `rem`, x 0.5 to 2, y 1e-20 to 1e-10: 0.60× (1.12.0 17.43 ns, 2.0 29.1 ns; before the fixes 0.012×)
- Double32 `rem`, wide magnitudes, random signs: 0.67× (1.12.0 11.06 ns, 2.0 16.56 ns; before the fixes 0.081×)
- Double64 `cld`, wide magnitudes, random signs: 0.76× (1.12.0 4.88 ns, 2.0 6.42 ns; before the fixes 0.003×)
- Double64 `fld`, wide magnitudes, random signs: 0.79× (1.12.0 5.06 ns, 2.0 6.42 ns; before the fixes 0.003×)
- Double64 `cld`, x 1e15 to 1e18, y 0.5 to 2: 0.86× (1.12.0 5.25 ns, 2.0 6.13 ns; before the fixes 0.004×)
- Double64 `fld`, x 1e15 to 1e18, y 0.5 to 2: 0.87× (1.12.0 5.17 ns, 2.0 5.95 ns; before the fixes 0.004×)

## Math functions: Double64

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 before (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|--:|
| `acos` | -0.5 to 0.5 | in | 486.9 | 487.6 | 487.9 | 1.00× |
| `acos` | 0.9 to 1 | in | 879.3 | 827.7 | 829.8 | 1.06× |
| `acosh` | 1.0001 to 1.5 | in | 65.0 | 51.5 | 45.0 | 1.44× |
| `acosh` | 1.5 to 64 | in | 65.0 | 51.6 | 44.8 | 1.45× |
| `acosh` | 1e17 to 1e300 | in | 39.0 | 30.3 | 29.0 | 1.34× |
| `asin` | -0.5 to 0.5 | in | 466.7 | 467.0 | 467.0 | 1.00× |
| `asin` | 0.9 to 1 | in | 847.7 | 823.0 | 823.1 | 1.03× |
| `asinh` | -5 to 5 | in | 74.9 | 79.8 | 59.1 | 1.27× |
| `asinh` | -64 to 64 | in | 75.1 | 81.1 | 61.0 | 1.23× |
| `asinh` | 1e17 to 1e300 | in | 38.8 | 34.6 | 33.6 | 1.15× |
| `atan` | -1 to 1 | in | 145.6 | 51.4 | 51.4 | 2.83× |
| `atan` | 1 to 1e6 | in | 114.4 | 64.8 | 64.3 | 1.78× |
| `atan` | 1e-300 to 1e-17 | in | 192.8 | 4.06 | 4.06 | 47.44× |
| `atan(y, x)` | -5 to 5 | any | 414.7 | 413.7 | 413.7 | 1.00× |
| `atan(y, x)` | 0.5 to 2 | any | 401.9 | 401.6 | 402.3 | 1.00× |
| `atanh` | -0.5 to 0.5 | in | 55.0 | 45.3 | 39.9 | 1.38× |
| `atanh` | 0.5 to 0.99 | in | 83.9 | 59.8 | 56.5 | 1.48× |
| `atanh` | 0.999999 to 1 | in | 83.9 | 59.8 | 56.6 | 1.48× |
| `cbrt` | 0.1 to 20 | any | 117.3 | 16.62 | 16.60 | 7.07× |
| `cbrt` | 1e-200 to 1e200 | any | 137.1 | 16.62 | 16.60 | 8.26× |
| `cos` | -0.09 to 0.09 | in | 34.3 | 33.8 | 33.8 | 1.01× |
| `cos` | -6.2 to 6.2 | in | 65.4 | 63.8 | 59.6 | 1.10× |
| `cos` | 10 to 100 | out | 459.9 | 471.4 | 472.5 | 0.97× |
| `cosh` | -1 to 1 | in | 54.6 | 24.0 | 24.0 | 2.28× |
| `cosh` | -5 to 5 | in | 54.6 | 31.3 | 30.2 | 1.81× |
| `cosh` | 40 to 700 | in | 33.3 | 17.75 | 17.91 | 1.86× |
| `cosh` | 709 to 710 | out | 551.7 | 551.8 | 552.3 | 1.00× |
| `cospi` | -1 to 1 | any | 388.9 | 90.0 | 78.4 | 4.96× |
| `cospi` | 10 to 60 | any | 472.8 | 99.0 | 85.9 | 5.50× |
| `exp` | -5 to 5 | in | 31.6 | 15.95 | 15.95 | 1.98× |
| `exp` | -600 to 600 | in | 31.6 | 15.95 | 15.95 | 1.98× |
| `exp` | -740 to -680 | out | 81.9 | 53.1 | 53.2 | 1.54× |
| `exp10` | -3 to 3 | any | 31.7 | 27.1 | 27.1 | 1.17× |
| `exp10` | -300 to 300 | any | 32.4 | 27.9 | 27.8 | 1.17× |
| `exp2` | -5 to 5 | any | 28.9 | 15.79 | 15.78 | 1.83× |
| `exp2` | -900 to 900 | any | 28.9 | 15.80 | 15.81 | 1.83× |
| `expm1` | -0.3 to 0.3 | in | 98.6 | 29.4 | 29.4 | 3.36× |
| `expm1` | -1 to 1 | in | 70.1 | 33.7 | 33.8 | 2.08× |
| `expm1` | 1.5 to 20 | out | 38.4 | 22.0 | 21.2 | 1.81× |
| `hypot` | 0.5 to 2 | any | 16.37 | 15.36 | 13.66 | 1.20× |
| `hypot` | wide, log-uniform | any | 21.6 | 21.7 | 3.80 | 5.68× |
| `inv` | 0.1 to 2 | any | 3.55 | 4.24 | 3.12 | 1.14× |
| `inv` | 1e-200 to 1e200 | any | 3.55 | 4.26 | 3.12 | 1.14× |
| `log` | 0.1 to 20 | in | 28.4 | 17.98 | 17.90 | 1.59× |
| `log` | 1e-100 to 1e100 | in | 29.0 | 18.02 | 18.00 | 1.61× |
| `log` | 1e-300 to 1e-160 | out | 31.2 | 29.0 | 29.0 | 1.08× |
| `log` | 1e160 to 1e300 | out | 28.2 | 26.5 | 26.5 | 1.06× |
| `log10` | 0.1 to 20 | any | 28.4 | 26.6 | 26.6 | 1.07× |
| `log10` | 1e-100 to 1e100 | any | 29.1 | 26.7 | 26.9 | 1.08× |
| `log1p` | -0.1 to 0.1 | in | 27.1 | 21.7 | 21.7 | 1.25× |
| `log1p` | 0.2 to 20 | out | 35.0 | 22.8 | 22.2 | 1.58× |
| `log1p` | 1e-300 to 1e-5 | in | 56.3 | 4.74 | 4.78 | 11.77× |
| `log2` | 0.1 to 20 | in | 26.7 | 17.88 | 17.89 | 1.49× |
| `log2` | 1e-100 to 1e100 | in | 27.2 | 17.79 | 17.84 | 1.52× |
| `log2` | 1e-300 to 1e-160 | out | 29.4 | 27.6 | 27.6 | 1.07× |
| `sin` | -0.09 to 0.09 | in | 32.7 | 31.9 | 31.9 | 1.02× |
| `sin` | -6.2 to 6.2 | in | 65.4 | 63.3 | 59.0 | 1.11× |
| `sin` | 10 to 100 | out | 459.7 | 471.4 | 472.1 | 0.97× |
| `sinh` | -1 to 1 | in | 97.3 | 25.0 | 25.0 | 3.89× |
| `sinh` | -5 to 5 | in | 64.0 | 35.3 | 33.6 | 1.90× |
| `sinh` | 40 to 700 | in | 33.6 | 21.5 | 21.7 | 1.54× |
| `sinh` | 709 to 710 | out | 551.9 | 552.3 | 553.4 | 1.00× |
| `sinpi` | -1 to 1 | any | 387.8 | 89.1 | 78.0 | 4.97× |
| `sinpi` | 10 to 60 | any | 474.6 | 98.5 | 85.7 | 5.54× |
| `sqrt` | 0.1 to 2 | any | 1.76 | 1.76 | 1.76 | 1.00× |
| `sqrt` | 1e-200 to 1e200 | any | 1.76 | 1.76 | 1.76 | 1.00× |
| `tan` | -0.5 to 0.5 | in | 59.2 | 32.8 | 32.8 | 1.81× |
| `tan` | -6.2 to 6.2 | in | 103.2 | 108.7 | 96.4 | 1.07× |
| `tan` | 0.6 to 1.5 | in | 85.1 | 93.3 | 80.2 | 1.06× |
| `tan` | 10 to 100 | out | 513.4 | 525.3 | 524.8 | 0.98× |
| `tanh` | -1 to 1 | in | 75.8 | 32.6 | 32.6 | 2.33× |
| `tanh` | 1 to 3 | in | 60.0 | 45.5 | 40.5 | 1.48× |
| `tanh` | 3 to 20 | in | 60.0 | 46.2 | 40.2 | 1.49× |

## Math functions: Double32

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 before (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|--:|
| `acos` | -0.5 to 0.5 | any | 483.5 | 484.5 | 484.8 | 1.00× |
| `acos` | 0.9 to 1 | any | 877.2 | 825.8 | 825.9 | 1.06× |
| `acosh` | 1.0001 to 1.5 | any | 70.2 | 68.3 | 60.6 | 1.16× |
| `acosh` | 1.5 to 64 | any | 70.2 | 68.2 | 60.5 | 1.16× |
| `asin` | -0.5 to 0.5 | any | 463.9 | 464.7 | 464.8 | 1.00× |
| `asin` | 0.9 to 1 | any | 840.7 | 821.2 | 820.0 | 1.03× |
| `asinh` | -5 to 5 | any | 83.5 | 91.5 | 64.3 | 1.30× |
| `asinh` | 1e10 to 1e30 | any | 58.0 | 60.4 | 43.3 | 1.34× |
| `atan` | -1 to 1 | in | 146.6 | 7.36 | 7.22 | 20.31× |
| `atan` | 1.5 to 10 | out | 132.9 | 82.5 | 79.0 | 1.68× |
| `atan` | 1e-6 to 1e-3 | in | 123.0 | 6.46 | 6.32 | 19.47× |
| `atan(y, x)` | -5 to 5 | any | 407.8 | 406.4 | 408.3 | 1.00× |
| `atan(y, x)` | 0.5 to 2 | any | 396.1 | 395.5 | 396.5 | 1.00× |
| `atanh` | -0.5 to 0.5 | any | 61.9 | 63.6 | 58.5 | 1.06× |
| `atanh` | 0.5 to 0.99 | any | 88.2 | 76.5 | 70.6 | 1.25× |
| `cbrt` | 0.1 to 20 | any | 121.9 | 15.76 | 15.76 | 7.74× |
| `cbrt` | 1e-30 to 1e30 | any | 121.9 | 15.77 | 15.77 | 7.73× |
| `cos` | -4 to 4 | in | 70.0 | 7.62 | 7.30 | 9.58× |
| `cos` | 10 to 30 | out | 454.0 | 458.4 | 458.0 | 0.99× |
| `cos` | 1e-6 to 1e-4 | out | 37.9 | 45.8 | 38.2 | 0.99× |
| `cos` | 50 to 1000 | out | 459.4 | 463.9 | 463.6 | 0.99× |
| `cosh` | -1 to 1 | in | 61.5 | 4.33 | 4.25 | 14.46× |
| `cosh` | 1.5 to 10 | out | 58.7 | 55.5 | 48.5 | 1.21× |
| `cosh` | 20 to 80 | out | 46.1 | 38.9 | 35.1 | 1.31× |
| `cospi` | -1 to 1 | any | 386.2 | 97.4 | 92.0 | 4.20× |
| `cospi` | 10 to 60 | any | 471.0 | 105.5 | 100.2 | 4.70× |
| `exp` | -60 to 80 | in | 37.9 | 5.07 | 4.77 | 7.95× |
| `exp` | -87 to -65 | out | 37.8 | 46.1 | 22.1 | 1.71× |
| `exp` | 81 to 88 | out | 37.9 | 31.0 | 21.7 | 1.74× |
| `exp10` | -3 to 3 | any | 19.57 | 16.35 | 16.36 | 1.20× |
| `exp10` | -30 to 30 | any | 19.70 | 16.43 | 16.43 | 1.20× |
| `exp2` | -90 to 110 | in | 16.96 | 4.51 | 4.51 | 3.76× |
| `exp2` | 113 to 127 | out | 16.97 | 14.81 | 14.82 | 1.15× |
| `expm1` | -0.5 to 0.5 | in | 109.4 | 6.72 | 6.59 | 16.59× |
| `expm1` | 1 to 20 | out | 45.2 | 39.0 | 32.4 | 1.39× |
| `hypot` | 0.5 to 2 | any | 14.51 | 6.35 | 6.43 | 2.26× |
| `hypot` | wide, log-uniform | any | 34.8 | 38.0 | 11.36 | 3.06× |
| `inv` | 0.1 to 20 | in | 3.36 | 3.18 | 2.90 | 1.16× |
| `inv` | 1e-20 to 1e-3 | out | 3.37 | 4.16 | 2.90 | 1.16× |
| `inv` | 1e3 to 1e20 | out | 3.37 | 4.24 | 2.92 | 1.16× |
| `log` | 0.15 to 0.85 | in | 34.9 | 6.49 | 6.28 | 5.55× |
| `log` | 0.9 to 1.1 | out | 32.1 | 34.5 | 26.0 | 1.23× |
| `log` | 1.2 to 8 | in | 35.1 | 6.35 | 6.34 | 5.54× |
| `log` | 10 to 1e30 | out | 35.1 | 31.7 | 23.9 | 1.47× |
| `log10` | 0.1 to 20 | in | 35.2 | 8.16 | 7.98 | 4.41× |
| `log10` | 1e-30 to 0.05 | out | 34.9 | 43.5 | 32.9 | 1.06× |
| `log10` | 50 to 1e30 | out | 35.0 | 43.7 | 33.0 | 1.06× |
| `log1p` | -0.06 to 0.06 | in | 27.9 | 6.72 | 6.55 | 4.27× |
| `log1p` | 0.1 to 20 | out | 41.4 | 42.1 | 34.2 | 1.21× |
| `log2` | 0.15 to 0.85 | in | 32.1 | 6.65 | 6.43 | 5.00× |
| `log2` | 0.9 to 1.1 | out | 30.3 | 34.8 | 26.0 | 1.17× |
| `log2` | 1.2 to 8 | in | 32.2 | 6.43 | 6.46 | 4.99× |
| `log2` | 10 to 1e30 | out | 32.2 | 31.8 | 23.7 | 1.36× |
| `sin` | -4 to 4 | in | 69.7 | 7.62 | 7.31 | 9.53× |
| `sin` | 10 to 30 | out | 453.3 | 458.5 | 458.7 | 0.99× |
| `sin` | 1e-6 to 1e-4 | out | 37.7 | 44.8 | 36.5 | 1.03× |
| `sin` | 50 to 1000 | out | 457.9 | 463.3 | 463.2 | 0.99× |
| `sinh` | -1 to 1 | in | 103.4 | 6.76 | 6.54 | 15.82× |
| `sinh` | 1.5 to 10 | out | 59.0 | 60.7 | 53.5 | 1.10× |
| `sinh` | 20 to 80 | out | 46.2 | 45.5 | 40.7 | 1.14× |
| `sinpi` | -1 to 1 | any | 384.4 | 97.6 | 92.6 | 4.15× |
| `sinpi` | 10 to 60 | any | 470.7 | 106.3 | 100.8 | 4.67× |
| `sqrt` | 0.1 to 2 | any | 1.06 | 1.18 | 1.16 | 0.91× |
| `sqrt` | 1e-30 to 1e30 | any | 1.08 | 1.20 | 1.20 | 0.91× |
| `tan` | -0.5 to 0.5 | in | 64.0 | 6.58 | 6.30 | 10.16× |
| `tan` | 0.6 to 1.5 | out | 90.2 | 100.5 | 85.1 | 1.06× |
| `tanh` | -1 to 1 | in | 84.4 | 6.31 | 6.11 | 13.81× |
| `tanh` | 1.5 to 10 | out | 68.9 | 57.5 | 49.3 | 1.40× |

## Arithmetic: Double64

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 before (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|--:|
| `*` | 0.5 to 2 | in | 1.60 | 2.34 | 1.04 | 1.54× |
| `*` | product overflows | out | 6.52 | 7.76 | 1.68 | 3.89× |
| `*` | product underflows | out | 1.59 | 12.01 | 1.24 | 1.29× |
| `*` | wide magnitudes, random signs | in | 1.60 | 2.31 | 1.04 | 1.54× |
| `* word` | Double * 1.5 | in | 1.51 | 4.42 | 0.68 | 2.23× |
| `+` | 0.5 to 2 | in | 2.25 | 2.12 | 1.95 | 1.15× |
| `+` | exact cancellation, y = -x | out | 2.24 | 7.00 | 1.97 | 1.14× |
| `+` | near cancellation, y = -x(1 - δ) | in | 2.24 | 2.13 | 1.94 | 1.15× |
| `+` | sum overflows | out | 7.84 | 7.05 | 2.47 | 3.18× |
| `+` | wide magnitudes, random signs | in | 2.24 | 2.12 | 1.94 | 1.15× |
| `+ word` | Double + 1.5 | in | 1.92 | 2.34 | 1.76 | 1.09× |
| `-` | 0.5 to 2 | in | 2.21 | 2.16 | 1.95 | 1.13× |
| `-` | difference overflows | out | 7.84 | 7.28 | 2.62 | 3.00× |
| `-` | exact cancellation, y = x | out | 2.20 | 7.08 | 1.94 | 1.14× |
| `-` | near cancellation, y = x(1 - δ) | in | 2.20 | 2.16 | 1.96 | 1.13× |
| `-` | wide magnitudes, random signs | in | 2.22 | 2.16 | 1.95 | 1.14× |
| `- word` | Double - 1.5 | in | 1.93 | 2.34 | 1.77 | 1.09× |
| `/` | 0.5 to 2 | in | 1.97 | 2.60 | 1.56 | 1.26× |
| `/` | numerator above the scaling threshold | out | 1.96 | 7.27 | 1.93 | 1.02× |
| `/` | numerator below the scaling threshold | out | 9.52 | 14.69 | 13.86 | 0.69× |
| `/` | quotient overflows | out | 6.41 | 9.82 | 2.15 | 2.98× |
| `/` | wide magnitudes, random signs | in | 1.97 | 2.60 | 1.56 | 1.26× |
| `/ word` | Double / 1.5 | in | 2.06 | 3.15 | 1.72 | 1.20× |

## Arithmetic: Double32

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 before (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|--:|
| `*` | 0.5 to 2 | in | 1.42 | 1.60 | 1.19 | 1.19× |
| `*` | product overflows | out | 3.79 | 4.24 | 1.66 | 2.29× |
| `*` | product underflows | out | 17.73 | 30.8 | 18.81 | 0.94× |
| `*` | wide magnitudes, random signs | in | 1.45 | 1.62 | 1.23 | 1.18× |
| `* word` | Double * 1.5 | in | 1.61 | 1.60 | 1.11 | 1.46× |
| `+` | 0.5 to 2 | in | 2.05 | 2.12 | 1.87 | 1.10× |
| `+` | exact cancellation, y = -x | out | 2.05 | 5.96 | 1.99 | 1.03× |
| `+` | near cancellation, y = -x(1 - δ) | in | 2.05 | 2.09 | 1.88 | 1.09× |
| `+` | sum overflows | out | 6.61 | 5.71 | 2.40 | 2.75× |
| `+` | wide magnitudes, random signs | in | 2.05 | 2.09 | 1.87 | 1.10× |
| `+ word` | Double + 1.5 | in | 1.87 | 2.18 | 1.77 | 1.06× |
| `-` | 0.5 to 2 | in | 2.04 | 2.08 | 1.91 | 1.07× |
| `-` | difference overflows | out | 6.69 | 5.97 | 2.49 | 2.69× |
| `-` | exact cancellation, y = x | out | 2.04 | 6.03 | 1.98 | 1.03× |
| `-` | near cancellation, y = x(1 - δ) | in | 2.04 | 2.08 | 1.90 | 1.07× |
| `-` | wide magnitudes, random signs | in | 2.04 | 2.08 | 1.90 | 1.07× |
| `- word` | Double - 1.5 | in | 1.87 | 2.18 | 1.82 | 1.03× |
| `/` | 0.5 to 2 | in | 1.80 | 2.38 | 1.69 | 1.06× |
| `/` | numerator above the scaling threshold | out | 1.79 | 5.71 | 2.06 | 0.87× |
| `/` | numerator below the scaling threshold | out | 3.83 | 27.6 | 3.70 | 1.04× |
| `/` | quotient overflows | out | 2.52 | 5.94 | 2.02 | 1.25× |
| `/` | wide magnitudes, random signs | in | 1.80 | 2.38 | 1.70 | 1.06× |
| `/ word` | Double / 1.5 | in | 2.51 | 3.33 | 2.01 | 1.24× |

## div, rem, fld, cld, mod: Double64

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 before (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|--:|
| `cld` | wide magnitudes, random signs | out | 4.88 | 1576.3 | 6.42 | 0.76× |
| `cld` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 4.34 | 1553.4 | 4.26 | 1.02× |
| `cld` | x 0.5 to 20, y 0.5 to 2 | in | 3.42 | 49.9 | 1.42 | 2.40× |
| `cld` | x 0.5 to 20, y 0.5 to 2, random signs | in | 3.41 | 50.8 | 1.46 | 2.34× |
| `cld` | x 1e15 to 1e18, y 0.5 to 2 | out | 5.25 | 1386.5 | 6.13 | 0.86× |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 3.42 | 529.2 | 1.45 | 2.36× |
| `cld` | x 1e6 to 1e12, y 1e-3 to 1 | out | 3.45 | 1312.0 | 1.51 | 2.28× |
| `div` | wide magnitudes, random signs | out | 6.04 | 1519.2 | 6.35 | 0.95× |
| `div` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 6.17 | 1458.2 | 4.27 | 1.44× |
| `div` | x 0.5 to 20, y 0.5 to 2 | in | 5.52 | 47.2 | 1.28 | 4.32× |
| `div` | x 0.5 to 20, y 0.5 to 2, random signs | in | 6.63 | 47.8 | 1.32 | 5.02× |
| `div` | x 1e15 to 1e18, y 0.5 to 2 | out | 6.42 | 1283.4 | 5.88 | 1.09× |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 5.51 | 487.7 | 1.28 | 4.31× |
| `div` | x 1e6 to 1e12, y 1e-3 to 1 | out | 5.55 | 1214.2 | 1.35 | 4.11× |
| `fld` | wide magnitudes, random signs | out | 5.06 | 1577.3 | 6.42 | 0.79× |
| `fld` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 4.19 | 1455.9 | 4.23 | 0.99× |
| `fld` | x 0.5 to 20, y 0.5 to 2 | in | 3.42 | 48.3 | 1.43 | 2.39× |
| `fld` | x 0.5 to 20, y 0.5 to 2, random signs | in | 3.42 | 48.1 | 1.48 | 2.31× |
| `fld` | x 1e15 to 1e18, y 0.5 to 2 | out | 5.17 | 1285.9 | 5.95 | 0.87× |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 3.42 | 490.6 | 1.43 | 2.39× |
| `fld` | x 1e6 to 1e12, y 1e-3 to 1 | out | 3.45 | 1213.7 | 1.52 | 2.27× |
| `mod` | wide magnitudes, random signs | out | 11.68 | 1583.9 | 70.8 | 0.16× |
| `mod` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 11.39 | 1456.7 | 29.1 | 0.39× |
| `mod` | x 0.5 to 20, y 0.5 to 2 | in | 9.69 | 48.4 | 5.73 | 1.69× |
| `mod` | x 0.5 to 20, y 0.5 to 2, random signs | in | 9.72 | 48.9 | 6.40 | 1.52× |
| `mod` | x 1e15 to 1e18, y 0.5 to 2 | out | 12.53 | 1285.2 | 47.3 | 0.27× |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 9.77 | 489.7 | 5.72 | 1.71× |
| `mod` | x 1e6 to 1e12, y 1e-3 to 1 | out | 9.84 | 1218.6 | 6.06 | 1.62× |
| `rem` | wide magnitudes, random signs | out | 17.34 | 1515.6 | 60.5 | 0.29× |
| `rem` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 17.43 | 1466.9 | 29.1 | 0.60× |
| `rem` | x 0.5 to 20, y 0.5 to 2 | in | 17.03 | 47.1 | 5.45 | 3.12× |
| `rem` | x 0.5 to 20, y 0.5 to 2, random signs | in | 17.24 | 47.6 | 5.55 | 3.11× |
| `rem` | x 1e15 to 1e18, y 0.5 to 2 | out | 17.67 | 1280.8 | 47.0 | 0.38× |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 17.05 | 490.6 | 5.44 | 3.13× |
| `rem` | x 1e6 to 1e12, y 1e-3 to 1 | out | 17.06 | 1213.2 | 5.72 | 2.98× |

## div, rem, fld, cld, mod: Double32

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 before (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|--:|
| `cld` | wide magnitudes, random signs | any | 3.59 | 141.2 | 3.35 | 1.07× |
| `cld` | x 0.5 to 20, y 0.5 to 2 | any | 2.93 | 60.8 | 1.25 | 2.34× |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | any | 3.24 | 143.8 | 3.10 | 1.05× |
| `div` | wide magnitudes, random signs | any | 4.62 | 140.6 | 3.23 | 1.43× |
| `div` | x 0.5 to 20, y 0.5 to 2 | any | 3.65 | 59.2 | 1.10 | 3.30× |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | any | 4.31 | 137.7 | 2.94 | 1.46× |
| `fld` | wide magnitudes, random signs | any | 3.50 | 145.7 | 3.38 | 1.04× |
| `fld` | x 0.5 to 20, y 0.5 to 2 | any | 2.93 | 63.0 | 1.22 | 2.41× |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | any | 3.23 | 147.6 | 3.05 | 1.06× |
| `mod` | wide magnitudes, random signs | any | 9.94 | 146.3 | 25.8 | 0.38× |
| `mod` | x 0.5 to 20, y 0.5 to 2 | any | 8.28 | 63.7 | 6.70 | 1.24× |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | any | 8.75 | 147.1 | 6.95 | 1.26× |
| `rem` | wide magnitudes, random signs | any | 11.06 | 139.7 | 16.56 | 0.67× |
| `rem` | x 0.5 to 20, y 0.5 to 2 | any | 9.97 | 60.0 | 6.29 | 1.58× |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | any | 10.42 | 137.9 | 6.52 | 1.60× |

## Caveats

- One machine, one pinned core, three rounds. Differences below about 5% are within run-to-run noise, except between the two runs' 2.0 columns for the same row, where the 1.12.0 column shows how far the two runs agree.
- The inputs are normalized pairs with a low word of up to a quarter ulp of the head. Pairs with large or tiny low words, subnormal heads, or heads at range boundaries take slow paths in some functions and are not timed here.
- Domain boundaries come from the 2.0 source at the first run. For `div`, `rem`, `fld`, `cld` and `mod` the labels no longer mark a route (see "Fast-path domains").
- Only scalar calls are timed. The 2.0 batch functions (`simdmap!`) do not exist in 1.12.0, and `GPUDouble32` is not in this benchmark.
- The speed comparison for `div`, `rem`, `fld`, `cld` and `mod` is between an exact method and an approximate one, so a slowdown there is the price of the exact result and is not a regression of the same algorithm. The exactness table covers `rem` and `div` only, not `fld`, `cld` or `mod`.
- Double64 `tan` -6.2 to 6.2 is labelled `in`, but some inputs there have |cos| below 0.1 and take the general route.
- The out-of-line route of Double32 `log` and `log2` was chosen on this machine; where the compiler places code can differ on another.
