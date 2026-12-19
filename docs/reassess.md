# DoubleFloats 2.0.0 reassessment

Date: 2026-12-09. Commit reviewed: `df57d144` (`main`, 2.0.0 released).
Julia 1.12.7, x86-64, BenchmarkTools minimum times.

This document records where advantage remains in performance, clarity,
coherence, conciseness, and idiomatic Julia, restricted to changes that
cost no speed and no appreciable accuracy. Nothing in the repository was
changed; every item is a proposal.

The items this review left for a decision were ruled on by the
maintainer on 2026-12-09. The rulings are stated where each item
appears, marked **Decided**, and collected in "Decisions" near the end.
The implementation plan is `docs/reassessed.md`.

## Method and scope

- Every file under `src/` and `ext/` (13,750 lines) was read, and the
  manual, the top-level documents, and the working documents were read or
  surveyed.
- The earlier analyses (`docs/archive/regainspeed.md`, `docs/newfixes.md`,
  `docs/archive/fixes2.md`, `docs/archive/newreview.md`, `LowLevelChanges.md`) were read
  first. Nothing here repeats an item they closed or measured and rejected.
- Each performance item was timed before and after with a prototype
  defined outside the repository. Each prototype was compared with the
  current result, bit for bit where the claim is "identical", or against
  512-bit `BigFloat` where the result changes.
- Error unit: `|computed - exact| / (|exact| * eps(T))`, with `eps` of
  `2^-104` for `Double64` and `2^-46` for `Double32`.
- The review was split into five parts (core and arithmetic; host
  elementary functions; device and batch; contract, text, and matrices;
  documentation). Reproducers for the defects in section 1 were re-run
  independently. Timings in sections 2 and 3 are from one run each, except
  where a line says "re-run".
- Not done: no GPU run, no run on Julia 1.10, 1.11, or 1.13, no full test
  suite against any prototype except the dead-code removal in 4.1. Every
  adopted item needs the golden corpus and the full suite.

## Summary

The scalar arithmetic core is finished. `+ - * /` on `Double64` and
`Double32` take 1.9 to 2.6 ns, the guarded and total forms are coherent,
and the comments record the measurements behind each unusual choice. The
exp and log kernels, the `Double64` `atan`, comparison, ordering,
rounding, `div`/`rem`, `fma`, text round trip, and the dense `A*B` kernel
were examined and left alone (section 9).

What remains falls in six groups:

1. **Defects found in passing** (section 1): 14, most in argument
   reduction, complex special values, and non-canonical infinities and
   NaNs. Fixing them costs nothing measurable.
2. **Speed with identical results** (section 2): 21 items, three of
   which carry a stated caveat (2.14, 2.20, 2.21). 2.20 was since
   declined, and 2.21 is held pending measurement, leaving 19 to adopt. The largest are
   `A'*B` (15x), `hash` of a `Double64` with a nonzero low word (12x),
   complex `sin`/`cos`/`exp`/`cis` (1.6 to 1.9x), `rand` (3.7x), and
   device `^` (5.7x).
3. **Speed with a small, bounded accuracy change** (section 3): the
   `Double32` exact-`Float64` route for 25 more functions (3 to 5x, error
   up by about 0.01 unit), and three groups of `Float128` round trips,
   which stay unless a native form reaches 0.5 unit (decided).
4. **Dead code** (section 4): about 600 lines, 243 of them already
   removed in a scratch copy that passes `Pkg.test()`.
5. **Duplication, idiom, and API coherence** (sections 5 to 7).
6. **Documentation** (section 8): four factual errors, three stale
   metadata items, and about 18,000 lines of working documents that the
   public `guarantee` API still cites.

## 1. Defects found in passing

Each has a reproducer that was re-run on the reviewed commit. None is a
speed or accuracy trade: the current result is wrong or inconsistent.

| # | Where | Reproducer | Now | Expected |
|---|---|---|---|---|
| 1.1 | `src/elementary/reduce.jl:30-31, 52-53, 74-75` | `DoubleFloats.mod1pi(Double64(-10.0))` | `-6.858` | a value in `[0, pi)` |
| 1.2 | `reduce.jl:110-117` | `rem2pi(Double64(1e22), RoundNearest)` | `336934.79` | `-1.0202` |
| 1.3 | `reduce.jl:21` | `mod2pi(Double64(-735.1324696959245))` | relative error `1.8e-28` (about 3,700 units) | below 1 unit, as for positive arguments |
| 1.4 | `src/elementary/trig.jl:403-407` | `cot(Double64(-1e-33))`, `cot(Double64(1e-33))` | `-1.0e33`, `Inf` | `-1.0e33`, `1.0e33` |
| 1.5 | `trig.jl:481`, `trigpi.jl:60` | `typeof(cis(Double64(NaN)))` | `Double64`; `cis` infers as `Union{Complex{Double64}, Double64}` | `Complex{Double64}` |
| 1.6 | `src/elementary/agm.jl:18` | `typeof(agm(Double32(1), Double32(2)))` | `Double64` | `Double32` |
| 1.7 | `src/elementary/complex.jl` (every `isinf` branch) | `exp(ComplexDF64(1, Inf))`; `log(ComplexDF64(1, Inf))` | `Inf + 0im`; `1 + 0im` | `NaN + NaN*im`; `Inf + 1.5708im` |
| 1.8 | `complex.jl:80` | `log(ComplexDF64(1e200, 1e200))` | `Inf + 0.785im` | `460.86 + 0.785im` |
| 1.9 | `complex.jl:13` | `sqrt(ComplexDF64(-4.0, -0.0))` | `0 + 2im` | `0 - 2im` (Base and `ComplexDF32` agree) |
| 1.10 | `complex.jl:77, 406-407, 445, …` | `imag(log(ComplexDF64(-Inf, 0))) == Double64(pi)` | `false` (one word of pi) | `true` |
| 1.11 | `src/elementary/explog.jl:732-737` | `HILO(Double64(1)^Double64(Inf))`; `Double64(-1)^Double64(Inf)` | `(NaN, NaN)`; `DomainError` | `1.0` in both (Base and `GPUDouble32`) |
| 1.12 | `src/contract/quadmath.jl:14-28` | `HILO(Double64(Float128(Inf)))`; `HILO(Double32(Float128(1e300)))` | `(Inf, NaN)`; `(Inf32, -Inf32)` | low word zero |
| 1.13 | `src/linalg/matmul.jl:90-149` | 32x32 matrix of ones with one `Inf`, times a matrix of ones: entry `[1,1]` | `NaN` (`Inf` at 8x8) | `Inf` |
| 1.14 | `src/linalg/matrixfunction.jl:15-53` | `Double64[0 1; 0 0]^2.0`; `2.0^A` | `SingularException`; `MethodError` on `exp!` | zeros; `exp(log(2)*A)` |

Notes on these:

- **1.4, decided:** match Base. The pole band of `cot` is removed. It
  also returns `Inf` for `cot(Double64(pi))`, where the exact value at
  that pair is `3.339e32`. `cot(x)` becomes `inv(tan(x))`, with an
  infinity only at `±0`. The band dates from 2019 (`157719d1`), has no
  recorded reason, and no test asserts it.
- **1.1 to 1.4 share a cause.** The three shorter reductions test the
  sign of the argument where `mod2pi` tests the sign of the reduced value,
  and the negative branch subtracts from `2pi` after the product instead
  of complementing the fraction before it. A prototype that complements
  first gave a maximum of 0.79 units for negative arguments at 47 ns
  (84 ns now).
- **1.2** also degrades without warning for large arguments: `mod2pi`
  reaches 46 units at `1e15` and `6.7e6` units at `1e20`. Neither function
  states a limit.
- **1.7**: 115 of 270 tested values (27 complex functions at 10 points
  with an infinite part) disagree with `Complex{Float64}`.
- **1.12** is reachable from the SpecialFunctions extension:
  `gamma(Double32(40.0))` returns `(Inf32, -Inf32)`, and `Float64` of that
  is `NaN`. The fix is one `ifelse` (17 ns to 20 ns for the conversion).
- **1.9, cause found later:** `Float128(x::Double64)` is
  `Float128(x.hi) + x.lo`, which turns `-0.0` into `+0.0`
  (`signbit(Float128(Double64(-0.0)))` is `false`). Every `Float128`
  route loses the sign of a negative zero argument, not only complex
  `sqrt`. The fix belongs in the conversion.
- **1.13**: checking the high words for a non-finite value after the
  product and re-running the scalar kernel costs nothing measurable (97.7
  against 97.9 microseconds at n = 64).

### Non-canonical infinities and NaNs

Found while the plan was written: `log(Double64(0))` is `(-Inf, -Inf)`,
a producer not listed in the table above, so the list of offenders here
is not complete and a sweep over every function is needed. Arithmetic is
already canonical (`Inf - Inf`, `0/0`, `Inf*0`, `1/0`, overflow, and the
two-argument constructor all store a zero low word), so only the cold
special-value exits break the rule.

`DoubleFloat`'s docstring says a value that is not finite stores a zero
low word. `_special_value` (`src/core/specialvalues.jl:4`) stores the
value in both words, so `asech(Double64(0))` is `(Inf, Inf)`, and unary
minus and `abs` preserve that. `isequal`, `==`, and `hash` treat the two
forms alike, but `===` does not, and 1.11 and 1.12 are the same class of
result. One canonical form (low word zero) would let `-` drop its
`isnan(lo)` test.

### Stepping and `eps` at powers of two

`nextfloat(-x) === -prevfloat(x)` fails for every power of two tested
(21 of 21 for each of the three types) and for none of 200,000 other
values. `eps(Double64(-1))` is `2^-105` and `eps(Double64(1))` is
`2^-104`; Base's `eps(-1.0) == eps(1.0)`. The cause is `ulp` and `posulp`
(`src/core/reflection.jl:98-100`), which are the same sign-dependent
function. Making the step symmetric changes stored results at powers of
two, so it needs a corpus update.

**Decided:** make the step symmetric, in 2.1.0, with the corpus entries
at powers of two regenerated.

### Smaller

- `clamp` (`src/contract/clamp.jl`): the two mixed methods return
  `Union{Float64, Double64}`, and `clamp.(Double64[0.5, 5], 0.0, 1.0)` is
  a `Vector{AbstractFloat}`. The package methods send NaN to the lower
  bound; with integer bounds Base's method is used and returns NaN.
  Deleting all three methods gives one behaviour and a 3x faster broadcast
  (51 to 15 microseconds on 10^4 elements). **Decided:** match Base.
  Delete the three methods, so a NaN argument gives NaN. The NaN rule
  was a side effect of the order of tests in the 2019 method
  (`11115ee4`), not a recorded choice.
- `expm1(::Matrix)` is `exp(m) - I` and cancels: relative error `5e-21`
  for a diagonal of `1e-20`.
- `string(ComplexDF64(1, NaN))` prints `1.0 + NaNim`; Base prints
  `NaN*im`.
- `ellipk(Double64(-1.0))` throws; `ellipk(-1.0)` is `1.311`.
- `Double64(ComplexF128(1, 2))` returns `1.0`; `Float64(1 + 2im)` throws.
- `isainf` (`src/arith/nonfinite.jl`) is true for a signalling NaN. The
  file is dead (4.2), so deletion settles it.

## 2. Speed with identical results

"Identical" means `===` on both words over the stated sample. Times are
before and after.

### Matrices

| # | Where | Change | Evidence |
|---|---|---|---|
| 2.1 | `src/linalg/matmul.jl:90, 105` | Accept `Adjoint`, `Transpose`, and strided views in the plane-kernel `mul!`. `_planes` already takes `AbstractMatrix`. | `A'*B`: 1533 to 101 microseconds at n = 64, 93.9 to 6.0 ms at n = 256. Re-run: 1375 against 98 for `A*B`. No new ambiguities. Same kernel as `A*B`, so the same accuracy, though not the words the generic path gives. |
| 2.2 | `matmul.jl:324, 380` | Remove the n ≤ 64 cap on the packed LU and relax the head bound from `2^-20` to `2^-300` or zero. | 2836 to 726 microseconds at n = 128; 22.6 to 5.4 ms at n = 256. Same pivots and factors on random, sparse, integer, triangular, and graded matrices; one signed-zero difference seen. The reason for `2^-20` is not recorded: confirm it first. (It came in with `01c83931`; neither `docs/` nor `planning/` explains it.) |
| 2.3 | `matmul.jl:304` | Give `mul!(y, A, x)` the matrix-vector kernel that `A*x` has. | 14.0 to 1.9 microseconds at n = 64. |
| 2.4 | `src/linalg/matfun.jl:42-68` | Reuse one block buffer in `_ps_polyval`. | n = 64 `exp`: 1568 to 1413 microseconds, 7.0 to 2.7 MB. |
| 2.5 | `matmul.jl:105, 185, 263` | Complex `mul!`: use `_pack_planes!` and its `negate` flag in place of `real.(A)`, `imag.(A)`, and negated copies. | n = 256: 11.3 to 6.1 MB, time within 2%. |

### Scalar

| # | Where | Change | Evidence |
|---|---|---|---|
| 2.6 | `src/contract/hash.jl:12` | For a `Double64` with a nonzero low word, form the numerator as `Int128` when the word exponents are within 70 bits, and pass it to Base's algorithm. | 186 to 15 ns, 20 allocations to 0. No mismatch on 200,000 values, `hash(big(x))` included. Re-run of the current cost: 161 ns. |
| 2.7 | `src/elementary/complex.jl:53-63, 96-116, 237-264`; `trig.jl:480-484` | Use `sincos` and one shared (sinh, cosh) helper instead of four separate calls. | `ComplexDF64` `sin` 193 to 121 ns, `exp` 140 to 85, `cis` 129 to 67. No mismatch on 10^5 per function. |
| 2.8 | `src/elementary/hyperbolic.jl:16-30` | Use the unguarded `_batch_*` operations in the ordinary branch, as `asinh` already does. | `sinh` 35.2 to 27.7 ns, `tanh` 40.1 to 27.9. No mismatch on 3 to 5 x 10^5. |
| 2.9 | `src/random/rand.jl:21-26` | Two multiplications and `two_hilo_sum_` in place of two `ldexp` calls and the normalizing constructor. | `Double64` 9.9 to 2.7 ns; same stream on 10^6 draws per type. |
| 2.10 | `src/arith/operators.jl:25-39, 194-275` | `add2` and `sub2` normalize a result that `two_sum` already normalized. `mul2` and `div2` need the second pass only near underflow. | `add2` 2.3 to 1.9 ns scalar, 1.74 to 0.71 microseconds per 1000 in a loop. `mul2` 5.1 to 1.8 ns and 4.40 to 0.54 per 1000 with a range test and the current code as fallback. No mismatch on 2 x 10^6 inputs per word type, every bit pattern included. Without the range test `mul2` and `div2` differ below `floatmin * 2^(p+2)`. |
| 2.11 | `src/elementary/reduce.jl:11, 33, 55, 77` | `map` over the tuple instead of an array comprehension. | `mod2pi` 84 to 50 ns, 160 bytes to 0. |
| 2.12 | `src/arith/mixed.jl:18-26` | Add `Double32 - Float64` and `Float64 - Double32` beside the existing `+`. | 6.2 to 3.0 ns. Re-run of the gap: 6.2 against 2.2 for `+`. |
| 2.13 | `src/contract/convert.jl:46-51` | `Int128(x)` from the two words when `abs(hi) < 2^126`. | 124 to 4.8 ns, 13 allocations to 0. |
| 2.14 | `src/arith/operators.jl:303-320` | `Double16` has a `Float64` route for `+ * /` and none for `-`. Define `x - y` as `x + (-y)`. | 37.7 to 27.9 ns. The result changes, for the better: maximum error 2.27 to 0.50 units of `2^-22` (correctly rounded, as `+` is). |
| 2.15 | `src/contract/divrem.jl:393` | `Double16` quotient and remainder through the exact `Float64` value, as `Double32` does. | `fld` 57 to 16 ns, `mod` 57 to 26. No mismatch on 12 x 10^6 cases. |
| 2.16 | `src/precompile.jl` | Add `inv`, `\`, `exp` of a matrix, `mod`, `rem`, `hash`, `show(::IO, …)`, `^`, and the `Double32` entry points. | First call now: `inv(A)` 0.74 s, `exp(A)` 0.42 s, `mod` 0.16 s, `show` 0.06 s, `hash` 0.05 s. `lu` is precompiled and `inv` is not. No run-time cost. |

### Device (`GPUDouble32`), measured on the host

| # | Where | Change | Evidence |
|---|---|---|---|
| 2.17 | `src/elementary/gpu32_power.jl:12-35` | Taper the two polynomials (one word, then pairs, then triples) and use a lean triple product. | `^` 3170 to 558 ns. Identical on 200,000 inputs. The derivation in `docs/reports/device-power.md` must be redone for the new product. |
| 2.18 | `gpu32_trig.jl:148-153, 190-191` | Evaluate one series, chosen by quadrant parity, in `sin` and `cos`. | 34.6 to 20.0 ns for small arguments. Identical. |
| 2.19 | `gpu32_hyperbolic.jl:18-103`, `gpu32_arctrig.jl` | Stay in word kernels for operands already known to be ordinary. | `sinh` 80.4 to 48.6 ns, `tanh` 58.5 to 41.7. Identical on 80,014 inputs. The other functions of the same shape were not measured. |
| 2.20 | `gpu32_trig.jl:79-116` | The Cody–Waite path is slower than the Payne–Hanek path it guards (103 against 51 ns). Use Payne–Hanek for every `abs(h) >= 0.75` and delete the Cody–Waite code and its certificate generator (about 100 lines of `gen/constants32.jl`). | `sin` 121 to 83 ns. 129 of 100,000 results differ near multiples of `pi/2`; maximum and mean error unchanged to three digits. **Device cost is unmeasured**: Payne–Hanek uses 64-bit integer multiplies. **Decided: not adopted; Cody–Waite is kept.** |
| 2.21 | `src/batch/blocks.jl:63` | A `@simd` reduction for block admission instead of short-circuit `all`. | `Double64` `inv` 1.77 to 1.30 ns per element. All-rejected inputs slow by up to 14% (`exp` 2.43 to 2.77), so this is not free in every case. **Decided: held. Measure across all batch functions, on mixed inputs, and with a hybrid form; adopt only if no workload slows, otherwise drop.** |

## 3. Speed with a bounded accuracy change

### 3.1 `Double32` through exact `Float64` (recommended)

`src/elementary/double32.jl:3-9` sends nine functions on narrow ranges
through `Float64` when `hi + lo` is exact in a `Float64`. The argument is
exact, so conditioning does not matter, and the same test admits many more
functions and ranges. Measured, current to proposed:

| Function, range of the high word | Maximum error | ns |
|---|---|---|
| `asin`, `acos`, within ±0.999 | 0.125 to 0.133 | 632 to 140 |
| `acot` ±20; `acsc` 1.01 to 20 | 0.125 to 0.140 | 376 to 79; 490 to 100 |
| `atan` ±1000 | 0.124 to 0.130 | 81 to 22 |
| `tan` 0.5 to 4 | 0.125 to 0.132 | 92 to 24 |
| `sinh`, `cosh` 1 to 20; `tanh` 1 to 12 | 0.125 to 0.138 | 56 to 16 |
| `asinh`, `acosh`, `atanh` | 0.125 to 0.138 | 59–71 to 21–24 |
| `cot`, `sec`, `csc`, `coth`, `sech`, `csch` | 0.125 to 0.137 | 58–119 to 18–33 |
| `sinpi`, `cospi` ±3 | 0.125 to 0.132 | 101 to 24 |
| `expm1` 0.5 to 20; `log1p` 1/16 to 50 | 0.125 to 0.133 | 37 to 12–14 |
| `log`, `log2` 8 to 10^6 | 0.125 to 0.132 | 24 to 9.5 |
| `exp10` ±5 | 1.23 to 1.23 (mean 0.094 to 0.044) | 16.5 to 6.7 |

The error rises by about 0.01 unit and stays far below 1. Leave out
`asec` (0.25) and `asech` (0.44), where Base takes a reciprocal first.
Each new range needs the zero-sign and overflow exclusions the existing
ranges have. The re-run confirms the current cost: `asin(Double32(0.4))`
takes 433 ns against 4.8 ns for `sin`.

`widened.jl` (`_MachineScalar`) and `double32.jl` (`_Double32Scalar`) are
two implementations of this one idea. The second is 8 to 16% faster on
`sin`, `cos`, and `log10` with identical results; merge on it.

### 3.2 `Double64` `coth` (recommended: faster and more accurate)

`src/elementary/hyperbolic.jl:37` computes `cosh(x)/sinh(x)`. With
`(1 + w)/(1 - w)`, `w = exp(-2|x|)` for `|x| > 1` and `inv(tanh(x))`
otherwise: 73 to 35 ns and maximum error 1.88 to 1.11 on 1 to 5; 54 to
44 ns and 1.49 to 0.80 on ±1. The first form must not be used at or below
1 (4,340 units there).

### 3.3 `Float128` round trips (decided: keep, with a bar for replacing)

Three groups of `Double64` functions go through `Float128` and are
correct to about 0.13 unit at 400 to 850 ns. Native forms are 4 to 8
times faster at about 1 to 1.6 units, the level the package already
accepts inside `|x| < 6.28` and for `asec`.

| Function | ns | Maximum error |
|---|---|---|
| `sin`, `cos`, `tan` for `6.28 < abs(x) < 1600` | 484 to 90; 482 to 88; 543 to 131 | 0.126 to 0.84; 0.94; 1.46 |
| `asin`; `acos`; `acsc`; `atan(y, x)` | 623 to 80; 638 to 78; 494 to 77; 405 to 58 | 0.126 to 1.64; 0.78; 1.19; 1.35 |
| `sqrt(::ComplexDF64)` | 852 to 213 | 0.127 to 1.5 per part |

This fails the "no diminution" test as stated, so it was listed for a
decision and not recommended outright.

**Decided:** the native forms are not adopted at these error levels. A
function leaves its `Float128` route only when a native form is shown
at or below 0.5 unit. `acos` (0.78) and trigonometric reduction (0.84
to 0.94) are the mildest and are the two to attempt; whether either can
reach 0.5 is not yet known. `asin`, `acsc`, `atan(y, x)`, `tan`, and
complex `sqrt` keep `Float128`. The complex inverse functions
are a separate, larger cost (`asin(::ComplexDF64)` takes 15.9
microseconds through `BigFloat`); a source comment says that is
deliberate.

## 4. Dead code

### 4.1 Removed in a scratch copy; `Pkg.test()` passes

243 lines with no reference in `src/`, `ext/`, `test/`, or `benchmark/`:

- `src/elementary/trig.jl`: `sin_circle`, `cos_circle`, `tan_circle`,
  `sin_kernel`, `cos_kernel`; the generic `Base.sin`, `Base.cos`,
  `Base.cot` methods at 281-291 and 473-478 (every width dispatches
  elsewhere); `twopi`, `sixteenthpi`, `threesixteenthpi`,
  `thirtysecondpi`.
- `src/elementary/explog.jl`: `inv_oddint_f64`, `inv_oddint_lo`, both
  `_log2_10`, `_log1p_direct`, `_expm1_series`, `_expm1_horner`,
  `_expm1_double`, and the `_expm1_coeffs` loop, which builds `BigFloat`
  tables at load.
- `src/constants/tables.jl`: `exp_int` (64 entries), `nused_inv_fact`.
- `src/constants/triple.jl`: `mul232`, `sub232`, two-argument `clean0s`.
- `src/constants/triple_pi.jl`: `x_minus_qrtrpi`.

The `Float32` instances of `exp`, `log`, `log2`, `log1p`, `expm1` on
`DoubleFloat{T} where T<:_DF64or32` cannot be reached, because
`double32.jl` defines `Double32` methods. Their `T === Float64` tests are
constants, and `_ln_2(Float32)`, `_log10_2(Float32)`, `_log2_e(Float32)`,
`_log_tiny(Float32)` are stranded with them.

### 4.2 Verified by search, not yet removed

- `src/arith/nonfinite.jl`: the whole file (`isnotfinite`, `isqnan`,
  `isainf`).
- `src/arith/operators.jl:111-129`: the four `*_dbdb_db_nonfinite`
  functions; `two_cbrt` (293).
- `src/eft/errorfree.jl`: `two_sum4_`. `src/core/reflection.jl`:
  `negulp`.
- `src/contract/quadmath.jl:44, 46`: `ComplexDF32ComplexF128`,
  `ComplexDF16ComplexF128` (the second has the wrong argument type and
  would throw).
- `src/random/rand.jl:28-35`: the `CloseOpen01{Complex{…}}` sampler,
  whose type cannot be constructed.
- `src/deprecated.jl:11-23`: eight `via_df64`/`dot_df64` functions, not
  exported, documented, or called (the macros of the same name are
  separate).
- `src/constants/generated32.jl`: `_GPU32_ATAN_TABLE`,
  `_GPU32_EXP_COEFFS`, `_GPU32_ATAN_COEFFS`, `_GPU32_SIN_COEFFS`,
  `_GPU32_COS_COEFFS`. The values in use are recomputed with `BigFloat`
  at precompile time (`gpu32_trig.jl:118-126`, `gpu32_arctrig.jl:1-5`)
  and are bit-equal to these. Use the generated tables and delete the
  recomputation, not the reverse. `_GPU32_HALF` is dead.
- `routes(^, GPUDouble32, GPUDouble32)` (`gpu32_power.jl:238`): no
  caller.

### 4.3 Kept alive only by tests or benchmarks

`inv_dd_dd`, `unsafe_inv_dd_dd`, `add_fpdd_dd`, `sub_fpdd_dd`,
`sub_ddfp_dd`, `add_ddfp_dd`, `mul_ddfp_dd`, `dvi_ddfp_dd`, `two_inv`,
`two_sqrt`, `frexps`, `ldexps`, `modhalfpi`, `modqrtrpi`, `qrtrpi`. The
guarded-kernel tests use the first eight as reference implementations.
Move them to `test/support/` so `src/arith/kernels.jl` holds only what
the package runs.

## 5. Duplication and conciseness

- **`FloatWithFMA`** (`src/eft/errorfree.jl:12`) `=== Base.IEEEFloat`.
  It appears 30 times beside 454 uses of `IEEEFloat`. Use one name.
- **Two families of error-free transforms.** The guarded `two_sum`,
  `two_diff`, `two_hilo_sum`, `two_prod` survive in `constants/triple*.jl`,
  `arith/fma.jl`, `contract/divrem.jl`, and a few other places; everything
  on the hot path uses the unguarded `*_` cores. The file also carries a
  commented-out implementation at the top and two docstrings for
  `two_hilo_sum`. The second docstring says an operand swap corrects a
  violated precondition; the code has no swap.
- **`floatmax`** (`src/core/specialvalues.jl`): three literal methods
  equal one generic `unsafe_double(F, floatmax(F), ldexp(floatmax(F),
  -(precision(F) + 1)))` (checked with `===` for all three types).
- **`ulp`, `posulp`** are the same function, and `posulp(::Type)` and
  `negulp(::Type)` both return a positive value.
- **`src/core/type.jl`**: `HI`/`LO`/`HILO` on `Tuple{T,T}` are covered by
  the `Tuple{T1,T2}` methods; `Complex{DoubleFloat{F}}(x::Real)` and
  `ComplexDF64(x::ComplexDF64)` restate Base.
- **`src/core/constructors.jl`**: `_round_to` repeats the body of
  `_rounds_alone`, and `_narrow_pair_fast` repeats it again with literal
  masks.
- **Restated Base fallbacks**, timed equal to the generic: nine `convert`
  methods (`contract/convert.jl:177-190`), twelve more and six `Complex`
  constructors in `contract/quadmath.jl`, seven for `GPUDouble32`
  (`core/gpudouble32.jl:43-48`), and three identical `muladd` bodies
  (`arith/fma.jl:141-149`). `quadmath.jl` is three per-type copies of
  one file.
- **`src/elementary/reduce.jl`**: four `mod*pi` bodies are one 20-line
  function with different constants.
- **Pi is stored four times** (`pi_1o1_d64`, `onepi`, `pi_1o1_t64`,
  `_trig_pi`), all bit-equal; likewise `log(2)` and its reciprocal.
- **`constants/triple.jl`**: `mul323` and `mul322` differ in their last
  four lines.
- **`contract/divrem.jl`**: the `up = …` line appears seven times and
  the `rneg = …` line four.
- **`linalg/matmul.jl`**: the four-product complex sequence is written
  three times; `_planes` duplicates `_pack_planes!`.
- **`linalg/matrixfunction.jl`**: four `^` methods share one body.
- **Device routes**: one eleven-field `Route(…)` record is written out
  seven times, and sixteen `Base.f(x::GPUDouble32) = evaluate(…)` lines
  are hand-written where the arctrig and hyperbolic files use a loop.
  Routed and direct `exp` both take 15.7 ns, so a table and a loop cost
  nothing.
- **Extensions**: the SpecialFunctions extension has 27 one-line
  per-type methods; the real and complex `eigen` bodies differ only in
  the last step.
- **`complex.jl`**: 488 of 1,074 lines are commented Maple output,
  warnings included, plus a commented-out `sqrt`. For six functions with
  no scalar window (`asin`, `acsc`, `asec`, `asinh`, `atanh`, `acsch`)
  the long formula runs only for zero or NaN, because the wide route
  takes every other input. Explicit special values would be shorter and
  would fix part of 1.7.

## 6. Idiomatic Julia

- **Arithmetic with tuples** (`src/arith/operators.jl:88-98`): `+ - * /`
  between a `DoubleFloat` and a `Tuple{T,T}`, through `unsafe_double` on
  words that may not be normalized. No caller in `src`, `ext`, or `test`.
- **Array plus scalar** (`src/arith/mixed.jl:5-16`):
  `Vector{DoubleFloat{T}} + T` is defined, which Base deliberately does
  not define for arrays, and only for an array on the left with a word on
  the right. `1.0 + v`, `v + 1`, and `v + Double64(1)` throw. No caller.
  Deprecate.
- **Branches on type inside one method** where dispatch would say it:
  `DoubleFloat{F}(x::DoubleFloat{W})` tests `W === Float32 && F ===
  Float64`; the unreachable `T === Float64` tests of 4.1; `divrem.jl:
  600-608` is written for `IEEEFloat` and serves `Float16` only.
- **Signatures**: `where {T<:Float64}` (`triple_pi.jl:51`); bare `where
  {T}` beside `{T<:IEEEFloat}` siblings (17 places); `f(x::T) where
  {T<:…}` where the parameter is unused (21 places).
- **Errors**: `ErrorException("matrix must be square")`
  (`matfun.jl:346, 371, 422, 444`) where `exp` uses `checksquare` and
  Base throws `DimensionMismatch`.
- **Deprecation messages name private functions**: `nan(T)` advises
  `_special_value(T, NaN)`. The upgrade guide says `T(NaN)`. Seven
  deprecated exports have no docstring.
- **Stale comments**: the header of `core/predicates.jl` lists
  predicates that are not defined there; `explog.jl` cites `math/ops`,
  `archyptrig.jl`, `_atan_small`, and line numbers in another package;
  its section headings start at "3."; `tables.jl:3-4` describes an unused
  table.
- **`@inline`** appears 1,001 times. Many are on one-line constant
  getters where it does nothing. This is noise and not a cost; removing
  it wholesale is not worth the risk to tuned paths.

## 7. Coherence of the public surface

- **Routes.** `route(atan, x, y)` on `GPUDouble32` returns `nothing`
  while `route(^, x, y)` returns a record: two-argument `atan` is filed
  under a third meaning of the third argument of `routes`. Choose one
  arity convention.
- **Guarantees.** `Route` and `Guarantee` are returned by public
  functions and are neither public nor documented. `guarantee(f, T,
  r::Route)` needs a record that the public `route(f, values)` does not
  return. Records carry `samples = nothing` for most sampled routes; all
  six `Double32` batch routes report `(-8, 8)` where the predicates admit
  ranges as narrow as ±0.06; the field `identical` is never true; two
  `Metric` values are used only by a test fixture.
- **Sources.** Eleven route records, and so the public `guarantee(sin,
  Double64).source`, cite `planning/checkpoint.md`, a 973-line working
  log.
- **`simdmap` and `simdmap!`** accept different argument shapes, and
  `threaded = true` is ignored without notice for `GPUDouble32` and for
  functions outside the batch set.
- **`GPUDouble32` mixing.** `x + 1.0` and `x == 1.5` throw a promotion
  error; `convert(Int, gpu32"1.5")` returns 1 where `Double64` throws.
  Neither is stated in `docs/src/device.md`. **Decided:** the promotion
  error stays and is documented, since a device type must not pull in
  `Float64`; the conversion throws `InexactError` on the host, as
  `Double64` does.
- **Type-changing results.** `agm`, `agm1`, and `ellipk` return
  `Double64` for narrower arguments (1.6).
- **`maxintfloat`.** `Double64` gives `2^106 + 2^53` and `Double32`
  gives `2^48 + 2^24`, with no derivation in the source.

## 8. Documentation

**Status, 2026-12-09:** the factual errors and the stale metadata below
were corrected in the working tree (not yet committed). The corrections
state what the code does today, so `special.md` now says that `agm`,
`agm1`, and `ellipk` widen; it changes again when 1.6 is fixed. One
entry was itself inexact: `test/gpu32/README.md` says CI checks three
CUDA methods, and that is what CI checks; it now names the three and
says the other overlays are outside that check. "Structure" is not
started.

### Factual errors

1. **CUDA overrides.** The extension overlays `acosh`, `asech`, complex
   `atan`, `inv`, `hypot`, and quotient and remainder.
   `docs/src/device.md:16-17` and `test/gpu32/README.md:25` list three;
   `LowLevelChanges.md:33-35` lists five.
2. **Multiplication.** `LowLevelChanges.md:173-175` and
   `docs/upstream.md` say `Double64` multiplication orders its operands
   by magnitude. The source and `technicalguide.md:39-41` use the
   symmetric kernel with no ordering.
3. **`docs/src/special.md:3-4`** does not say that `agm` and `ellipk`
   widen (or 1.6 is fixed and this becomes true).
4. **`CONTRIBUTING.md`** says internal names begin with an underscore
   (`unsafe_double`, `routes`, `two_sum`, `matrixfunction` do not), lists
   four test suites of thirteen, and calls the corpus a recording of
   "1.13.3". **`addingfunctions.md`** names `src/special/`, which does
   not exist, and allows `import`, which `CONTRIBUTING.md` forbids.

### Stale metadata

- `CITATION.cff`: version 1.2.2, released 2022-06-25.
- `WhatIsNew.md:46-49`: four links to a `release-2.0.0` branch that does
  not exist. Use the tag `v2.0.0`.
- `test/README.md`: stale throughout (old paths, five empty sections, a
  sentence that stops midway).
- `README.md:67`: "Antropic". README links mix hosted pages with raw
  manual sources that GitHub cannot render.
- `docs/reports/accuracy_report.md` predates the kernel changes of
  2026-12-08 and records no commit.

### Structure

- **The 1.12 to 2.0 changes live in three places**: `WhatIsNew.md`,
  `docs/src/upgrade.md`, and `LowLevelChanges.md`, a single list of about
  75 bullets. Promotion of `0.5 * x`, constructor normalization, text
  round trip, and optional dependencies are each explained four times.
  Suggested homes: `upgrade.md` for how to migrate; one `NEWS.md`,
  grouped by topic, for the full list, with the present `WhatIsNew` as
  its opening section.
- **Installation and compatibility** appear in five documents. Home:
  `docs/src/index.md`.
- **Precision floors** appear in `characteristics.md` and `device.md`.
  Home: `characteristics.md`.
- **The batch interface** is described in four pages. Home:
  `userguide.md`. `technicalguide.md` has four sections that only point
  elsewhere.
- **Glossary**: 33 of 132 entries are linked from nowhere in the manual
  (17 serve only `docs/multifulcrum.md`). "Head", "route", "tier", and
  "carrier" are used throughout and not defined.
- **Vocabulary.** The value is a "pair", "two-word", "double-word", or
  "double-double" value; its parts are "words", "components", "limbs",
  or "head" and "tail". Suggested: pair, high word and low word, kernel
  for code, route for the declared record.
- **Working documents**: about 18,000 lines (`docs/*.md` 6,700,
  `planning/` 9,500, `docs/reports/` 1,900). Several declare themselves
  superseded. Unique material to keep: `docs/reports/arithmetic.md`
  (bounds for `+ - * /`, absent from the manual), `docs/downstream.md`
  and `upstream.md`, `docs/worstulps.md`,
  `docs/reports/device/qualification.toml`. Retarget the route `source`
  strings (section 7) before archiving anything.

## 9. Examined and left alone

- `add_g`, `mul_g`, `div_g`, `inv_g` and their cold exits; the
  bit-pattern range tests; the symmetric product.
- `Double64` exp and log kernels, the tapered polynomials, the `atan`
  anchors, the local `tan`, `sinh`, `cosh` kernels, `index_npio32` (a
  computed index measured slower: 6.7 against 4.4 ns).
- Comparison, `isless`, the ordering hook, rounding to integers, `div`,
  `fld`, `cld`, `rem`, `mod` for `Double64` and `Double32`, `fma`,
  `hypot`, hashing when the low word is zero.
- Text: every sampled pair re-parses to the same value; parsing costs
  what `BigFloat` parsing costs.
- The dense `A*B` kernel and its loop order; `lq`.
- Route dispatch (inlines fully; every unary function infers concretely
  except those in 1.5 and 1.6); `simdmap!` (no allocation, vectorizes,
  no overhead below 64 elements).
- Load time: `using DoubleFloats` takes 0.04 s.
- Aqua reports no piracy, ambiguity, or unbound parameter in the main
  module.

## 10. Suggested order

1. **Section 1 defects**, starting with reduction (1.1 to 1.4), the
   non-canonical special values (1.11, 1.12, `_special_value`), and the
   matrix guard (1.13). Small, independent, and each removes a wrong
   answer.
2. **Dead code** (section 4). 4.1 is already proven by a passing suite;
   it shortens everything that follows.
3. **Identical-result speed** with the largest return for the least
   code: 2.1, 2.6, 2.7, 2.9, 2.10, 2.16, then 2.2 after its bound is
   explained.
4. **3.1 and 3.2**, with the merge of the two `Double32` mechanisms.
5. **Documentation facts and metadata** (section 8, first two groups),
   then the route `source` strings.
6. **Implement the decisions** on 3.3, the stepping symmetry, and the
   `GPUDouble32` mixing rules (see "Decisions"). These change results
   or contracts and go in 2.1.0.
7. **Device items** 2.17 to 2.19, qualified on a device by the
   maintainer. 2.20 is not adopted.
8. **Duplication and idiom** (sections 5 and 6) as files are touched for
   the items above.

`docs/reassessed.md` follows this order with two changes: a preparation
phase comes first (benchmarks and test helpers), and the proven
dead-code removal of 4.1 is done before the defects, because three
defect sites lie in that dead code.

## Decisions

Ruled by the maintainer on 2026-12-09. The numbering is that of
`docs/reassessed.md`.

| # | Item | Ruling |
|:--|:--|:--|
| D1 | `Float128` round trips (3.3) | Keep. Replace one only with a native form at or below 0.5 unit. |
| D2 | Stepping and `eps` at powers of two | Make symmetric, in 2.1.0. |
| D3 | `GPUDouble32` mixing (section 7) | Promotion error stays and is documented; `convert(Int, x)` throws `InexactError` for a non-integer on the host. |
| D4 | `cot` pole band (1.4) | Match Base: remove the band. |
| D5 | `clamp` with a NaN argument | Match Base: delete the package methods; NaN gives NaN. |
| D6 | Versions | 2.0.1: defects, dead code, identical-result speed, documentation. 2.1.0: 3.1, 3.2, D1 to D3, device items, deprecations. |
| D7 | Device runs (2.17 to 2.19) | The maintainer, on the card of the recorded runs in `docs/reports/device/qualification.toml` (NVIDIA GeForce RTX 5090). |
| D8 | Device reduction (2.20) | Keep Cody–Waite. Not adopted. |
| D9 | Block admission (2.21) | Hold. Measure first (every batch function; all-admitted, all-rejected, 1% and 10% rejected blocks; a hybrid form). Adopt only if no workload slows; otherwise drop. |

D4 and D5 were taken as recommended (match Base), reversed, and then
restored the same day once each behaviour was traced to a 2019 commit
with no recorded reason and no test. D8 was added at the reversal and
stands. D9 was added after the case for and against 2.21 was set out;
its outcome depends on measurements not yet made.

## Reproduction

The prototypes and probe scripts were kept outside the repository and
are not part of this commit. Each table row gives the file and lines to
change and the sample on which the comparison was made; the reproducers
in section 1 run as written against `df57d144`.
