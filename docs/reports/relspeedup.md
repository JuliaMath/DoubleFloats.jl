# Double64 CPU speedups on Julia 1.12

DoubleFloats **1.12.0** (`c8491416`) versus the **2.0.0 release candidate** (`4afe6d7e`), both on Julia **1.12.7**.
The CPU benchmarks cover scalar calls with real `Double64` values, including arithmetic, reciprocal and inverse functions, paired results, and the shared SpecialFunctions APIs. The `cis` and `cispi` calls return complex values.

Across **100 workloads**, v2 was at least 1.10× as fast as v1.12 on **40**, and v1.12 was at least 1.10× as fast as v2 on **22**. The remaining **38** fell between those cutoffs.
The geometric mean speedup was **1.12×** with equal weight per workload.

- The largest speedups were `sincospi` at **8.57×**, `cispi` at **8.43×**, `tanpi` at **7.69×**, and `cbrt` at **7.06×**.
- The largest slowdowns were `cld` and `fld` at about **0.07×**. In v2, these calls use the common quotient-and-remainder routine, which works from the exact values of both input pairs. In v1.12 they round the result of double-word division. [v2 quotient and remainder](../../src/contract/divrem.jl)
- Gamma, error, and Bessel function timings stayed close to parity on the measured domains.

## Method

- Intel Core i9-14900K on Linux x86-64. Each process was pinned to logical CPU 6 with one Julia, GC, and BLAS thread. BenchmarkTools 1.8.0, Quadmath 1.1.0, and SpecialFunctions 2.9.2 were shared by both environments.
- Each workload evaluated a scalar API on 1,024 prebuilt argument sets and wrote all outputs to a preallocated array of the native result type. The timing includes input loads, loop overhead, and output stores. Input construction, compilation, and one validation pass occurred before timing.
- The same deterministic `Float64` head and low word were passed to both versions. Each input vector preserved the requested pairs, and input SHA-256 digests matched across all processes. Each call returned a finite result on the measured domains. The comparison measures throughput. Numerical accuracy requires a reference calculation.
- The three fresh process pairs ran in order A→B, B→A, A→B. Each process used one evaluation per sample, with up to 300 BenchmarkTools samples or 200 ms per workload. The time columns show the median of the three process medians in ns per call. **Speedup** is the median of the three paired v1.12/v2 ratios, so it can differ from dividing the displayed times. A speedup above 1 favors v2. The range gives the smallest and largest paired ratios.

The input generator advances an unsigned 64-bit state by `state = state * 0x5851f42d4c957f2d + 0x14057b7ef767814f`, with wraparound. It uses the top 53 bits divided by `2^53` as a uniform variate. It draws every head for a vector first, then a fresh variate per low word. Ordinary heads are uniform over the stated interval. The wider `log` row samples the base-10 exponent uniformly in `[-200, 200]`.
The low word is `(2u - 1) * eps(head) / 8`. The primary arithmetic operand streams use seeds 11, 13, and 17 in argument order. The signed operands of `atan(y, x)` use seeds 13 and 11. The base and value of `log(b, x)` also use seeds 13 and 11. Ordinary unary panels use seed 19 and wider domains use seed 23.

## Results

### Arithmetic

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `+` | [0.5, 2]² | 2.32 | 2.16 | 1.05× | 1.04–1.09× |
| `-` | [0.5, 2]² | 2.30 | 2.21 | 1.05× | 1.02–1.06× |
| `*` | [0.5, 2]² | 1.64 | 2.64 | 0.61× | 0.61–0.68× |
| `/` | [0.5, 2]² | 2.15 | 2.66 | 0.81× | 0.75–0.83× |
| `hypot` | [0.5, 2]² | 17.1 | 15.6 | 1.11× | 1.04–1.61× |
| `min` | [0.5, 2]² | 0.75 | 0.86 | 0.88× | 0.88–0.91× |
| `max` | [0.5, 2]² | 0.78 | 0.84 | 0.94× | 0.90–1.09× |
| `mod` | [0.5, 2]² | 10.0 | 46.5 | 0.22× | 0.21–0.22× |
| `rem` | [0.5, 2]² | 17.5 | 46.1 | 0.38× | 0.38–0.39× |
| `div` | [0.5, 2]² | 5.60 | 46.3 | 0.12× | 0.12–0.12× |
| `fld` | [0.5, 2]² | 3.51 | 47.5 | 0.07× | 0.07–0.08× |
| `cld` | [0.5, 2]² | 3.49 | 50.0 | 0.07× | 0.07–0.07× |
| `divrem` | [0.5, 2]² | 10.4 | 46.7 | 0.22× | 0.22–0.23× |
| `fldmod` | [0.5, 2]² | 10.8 | 47.7 | 0.22× | 0.22–0.23× |
| `copysign` | [−2, 2] × [−2, 2] | 0.47 | 0.66 | 0.72× | 0.65–0.94× |
| `flipsign` | [−2, 2] × [−2, 2] | 0.48 | 0.65 | 0.74× | 0.70–0.89× |
| `fma` | [0.5, 2]³ | 5.83 | 4.68 | 1.23× | 0.72–1.25× |
| `muladd` | [0.5, 2]³ | 5.83 | 4.74 | 1.20× | 1.20–1.25× |
| `x^3` | [0.5, 2] | 14.0 | 5.69 | 2.43× | 2.42–2.47× |
| `x^y` | [0.5, 2]² | 88.7 | 55.1 | 1.64× | 1.57–1.65× |
| `atan(y, x)` | [−2, 2]² | 420.8 | 424.0 | 1.01× | 0.98–1.02× |
| `log(b, x)` | [1.5, 4] × [0.5, 2] | 65.3 | 41.1 | 1.59× | 1.53–1.61× |
| `square` | [0.5, 2] | 4.30 | 1.62 | 2.66× | 2.59–2.70× |
| `cube` | [0.5, 2] | 2.27 | 2.97 | 0.76× | 0.76–0.77× |

### Roots and rounding

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `sqrt` | [0.1, 20] | 1.80 | 1.78 | 1.02× | 0.98–1.03× |
| `cbrt` | [-20, 20] | 120.0 | 17.0 | 7.06× | 6.87–7.06× |
| `inv` | [0.1, 20] | 3.63 | 4.89 | 0.74× | 0.73–0.75× |
| `abs` | [-20, 20] | 0.52 | 0.73 | 0.71× | 0.58–0.73× |
| `abs2` | [-20, 20] | 4.45 | 1.64 | 2.71× | 2.70–2.71× |
| `sign` | [-20, 20] | 0.64 | 0.48 | 1.35× | 1.31–1.36× |
| `floor` | [-50, 50] | 0.51 | 1.36 | 0.39× | 0.30–0.39× |
| `ceil` | [-50, 50] | 0.49 | 1.36 | 0.36× | 0.32–0.37× |
| `trunc` | [-50, 50] | 4.36 | 4.05 | 1.08× | 1.06–1.14× |
| `round` | [-50, 50] | 5.64 | 4.36 | 1.27× | 1.26–1.32× |
| `modf` | [-50, 50] | 5.55 | 5.37 | 1.04× | 0.99–1.07× |
| `frexp` | [0.1, 20] | 1.43 | 1.81 | 0.78× | 0.75–0.80× |
| `exponent` | [0.1, 20] | 2.91 | 3.54 | 0.89× | 0.80–1.07× |
| `significand` | [0.1, 20] | 2.10 | 4.89 | 0.46× | 0.43–0.48× |

### Exponential and logarithmic

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `exp` | [-5, 5] | 32.3 | 16.2 | 1.99× | 1.95–2.03× |
| `exp2` | [-5, 5] | 29.7 | 15.7 | 1.89× | 1.87–1.93× |
| `exp10` | [-3, 3] | 32.3 | 27.2 | 1.19× | 1.15–1.23× |
| `expm1` | [-0.3, 0.3] | 100.8 | 30.7 | 3.33× | 3.28–3.39× |
| `log` | [0.1, 20] | 29.6 | 18.3 | 1.61× | 1.59–1.64× |
| `log2` | [0.1, 20] | 27.4 | 18.6 | 1.47× | 1.47–1.52× |
| `log10` | [0.1, 20] | 29.1 | 27.2 | 1.06× | 1.06–1.09× |
| `log1p` | [-0.3, 0.3] | 33.3 | 23.0 | 1.47× | 1.43–1.47× |

### Trigonometric

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `sin` | [-3, 3] | 67.8 | 70.9 | 0.96× | 0.93–0.96× |
| `cos` | [-3, 3] | 67.1 | 72.8 | 0.92× | 0.92–0.93× |
| `tan` | [-1.5, 1.5] | 78.3 | 72.2 | 1.09× | 1.06–1.10× |
| `cot` | [0.1, 1.4] | 83.3 | 76.1 | 1.09× | 1.08–1.12× |
| `sec` | [-1.4, 1.4] | 69.8 | 75.8 | 0.92× | 0.92–0.93× |
| `csc` | [0.1, 1.4] | 71.9 | 76.7 | 0.93× | 0.92–0.94× |
| `sinpi` | [-1, 1] | 394.7 | 92.9 | 4.25× | 4.08–4.29× |
| `cospi` | [-1, 1] | 404.7 | 91.9 | 4.40× | 4.31–4.49× |
| `tanpi` | [-0.45, 0.45] | 747.0 | 97.0 | 7.69× | 7.65–7.82× |
| `sincos` | [-3, 3] | 67.9 | 73.2 | 0.93× | 0.92–0.93× |
| `sincospi` | [-1, 1] | 796.0 | 92.9 | 8.57× | 8.56–8.72× |
| `cis` | [-3, 3] | 136.1 | 145.6 | 0.94× | 0.93–0.95× |
| `cispi` | [-1, 1] | 790.5 | 93.2 | 8.43× | 8.07–8.74× |
| `asin` | [-0.9, 0.9] | 612.6 | 622.0 | 0.98× | 0.97–0.99× |
| `acos` | [-0.9, 0.9] | 628.9 | 633.4 | 0.99× | 0.98–1.01× |
| `atan` | [-5, 5] | 148.0 | 63.6 | 2.32× | 2.32–2.39× |
| `asec` | [1.1, 5] | 566.6 | 91.4 | 6.20× | 6.07–6.24× |
| `acsc` | [1.1, 5] | 548.3 | 559.0 | 0.99× | 0.98–1.01× |
| `acot` | [-5, 5] | 389.7 | 58.8 | 6.63× | 6.62–6.81× |

### Hyperbolic

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `sinh` | [-3, 3] | 69.7 | 33.5 | 2.08× | 2.07–2.08× |
| `cosh` | [-3, 3] | 55.1 | 30.6 | 1.79× | 1.79–1.80× |
| `tanh` | [-3, 3] | 66.7 | 41.5 | 1.61× | 1.42–1.61× |
| `sech` | [-3, 3] | 69.7 | 43.1 | 1.62× | 1.60–1.63× |
| `csch` | [0.1, 3] | 79.7 | 47.1 | 1.69× | 1.68–1.71× |
| `coth` | [0.1, 3] | 126.0 | 72.7 | 1.76× | 1.73–1.76× |
| `asinh` | [-5, 5] | 75.2 | 68.3 | 1.12× | 1.10–1.12× |
| `acosh` | [1.1, 9] | 65.1 | 52.7 | 1.25× | 1.23–1.25× |
| `atanh` | [-0.9, 0.9] | 71.1 | 52.5 | 1.34× | 1.33–1.66× |
| `asech` | [0.1, 0.9] | 75.6 | 67.0 | 1.15× | 1.13–1.17× |
| `acsch` | [0.1, 5] | 85.3 | 79.2 | 1.08× | 1.08–1.10× |
| `acoth` | [1.1, 5] | 60.2 | 43.5 | 1.40× | 1.38–1.42× |

### Roots and rounding

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `ldexp(x, 3)` | [0.1, 20] | 1.18 | 1.80 | 0.66× | 0.65–0.71× |
| `mod2pi` | [−100, 100] | 70.9 | 77.1 | 0.92× | 0.91–0.95× |
| `rem2pi(x, RoundNearest)` | [−100, 100] | 41.3 | 45.9 | 0.90× | 0.89–0.90× |
| `intpart` | [−50, 50] | 1.27 | 1.26 | 1.00× | 1.00–1.02× |
| `fracpart` | [−50, 50] | 1.63 | 1.62 | 1.01× | 1.00–1.03× |

### Wider domains

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `exp` | [-600, 600] | 31.8 | 15.9 | 2.00× | 1.96–2.03× |
| `sin` | [10, 100] | 467.0 | 471.2 | 0.99× | 0.97–1.00× |
| `cos` | [10, 100] | 467.6 | 471.1 | 0.98× | 0.98–1.01× |
| `sinh` | [100, 700] | 34.3 | 21.2 | 1.60× | 1.59–1.62× |
| `log` | 10⁻²⁰⁰ to 10²⁰⁰, uniform in log space | 29.4 | 20.4 | 1.44× | 1.43–1.47× |

### Special functions

| Function | Input domain | v1.12 ns/call | v2 ns/call | Speedup | Paired range |
|:---|:---|---:|---:|---:|---:|
| `gamma` | [0.25, 8] | 2466.6 | 2468.2 | 1.01× | 0.97–1.01× |
| `logabsgamma` | [0.25, 8] | 527.1 | 531.9 | 0.99× | 0.99–1.02× |
| `erf` | [-3, 3] | 1203.6 | 1195.7 | 1.00× | 1.00–1.02× |
| `erfc` | [-3, 3] | 1187.9 | 1189.5 | 1.00× | 0.99–1.00× |
| `ellipk` | [0.05, 0.95] | 230.1 | 224.7 | 1.02× | 1.01–1.02× |
| `besselj0` | [0.25, 12] | 2222.2 | 2232.2 | 1.00× | 1.00–1.00× |
| `besselj1` | [0.25, 12] | 2260.8 | 2224.6 | 1.02× | 1.00–1.02× |
| `bessely0` | [0.25, 12] | 2349.5 | 2342.2 | 1.00× | 0.99–1.01× |
| `bessely1` | [0.25, 12] | 2392.9 | 2396.4 | 1.00× | 0.99–1.01× |
| `besselj(2, x)` | [0.25, 12] | 4772.8 | 4734.6 | 1.01× | 1.00–1.01× |
| `bessely(2, x)` | [0.25, 12] | 4713.4 | 4661.8 | 1.01× | 1.00–1.02× |
| `agm` | [0.5, 2]² | 118.5 | 124.4 | 0.95× | 0.94–0.99× |
| `agm1` | [0.5, 2] | 109.6 | 116.2 | 0.94× | 0.93–0.96× |

## Comparability notes

- Both versions allocated for `mod2pi` (5,370 allocations per 1,024 calls) and `ellipk` (2,048). All other measured workloads were allocation-free.

## Quotient and remainder follow-up

### Why these calls slowed down

DoubleFloats 1.12 truncates the rounded double-word division for `div`, then uses `x - div(x, y) * y` for `rem` and the corresponding floor quotient for `mod`. The v2 implementation derives the integer quotient from the exact values of both word pairs and rounds the exact remainder back to a pair. Its shared routine decomposes four words, aligns the integer significands, divides two `UInt128` values in the compact case, then packs and bounds the results. The main benchmark's operands used the allocation-free compact path, which calls the 128-bit software division helper `__udivti3` on this machine. Pairs that do not fit the compact representation go through `BigInt`. Before the rewrite, the generated code for all three scalar entry points called the shared routine, which packed both outputs before the caller selected one. [v2 quotient and remainder](../../src/contract/divrem.jl)

### Implemented rewrites

1. **`div`.** For finite normal heads, use the quotient of their magnitudes as an estimate. A normalized pair's low word changes its head by at most one unit roundoff, and Float64 division contributes another unit roundoff. In the accepted range the exact ratio lies within `2^-50 * estimate` of the estimate. Accept the integer part only when its whole error interval stays between adjacent integers. A head ratio below one half also certifies a zero truncated magnitude. For other cases, retain exact integer division and pack only the quotient. Delegate zero, infinity, and NaN cases to the existing implementation.
2. **`rem`.** When the exact magnitude of the dividend is smaller, return the dividend with the canonical low zero. For quotient magnitude one, try subtracting the corresponding heads and tails separately. Sterbenz's lemma guarantees the head difference is exact when the ratio is within a factor of two. An error-free sum checks whether the tail difference is exact in one word. When both differences are exact, normalizing their sum gives the exact remainder in two words, with the dividend's sign.
3. **`mod`.** For equal signs, use the same calculation as `rem`. For opposite signs, the required magnitude is `abs(y) - abs(x)` when the truncated quotient is zero, or `2 * abs(y) - abs(x)` when its magnitude is one and the division has a nonzero remainder. Use those differences only when the same exactness tests pass, and apply the divisor's sign. Exact multiples retain a signed zero.

The remainder rewrites fall back to the exact integer representation if the floating-point guards fail. In the compact path, an integer quotient below four needs at most two conditional subtractions to get the remainder. Larger quotients use the existing division, and wide inputs retain the `BigInt` fallback. Pack only the remainder and retain the strict bound against the divisor. The direct returns guard subnormal low words, and the error-free subtraction shortcut is disabled in flush-to-zero mode.

### Timings after the rewrite

The table compares the three public scalar methods against commit `4afe6d7e` on Julia 1.12.7 and the same CPU used above. Three pairs of fresh Julia processes alternated version order. The speedup is the median of the paired ratios.

| Inputs | Function | Before ns/call | After ns/call | Speedup |
|:---|:---|---:|---:|---:|
| Positive operands in [0.5, 2] | `div` | 44.61 | 2.78 | **16.00×** |
| Positive operands in [0.5, 2] | `rem` | 44.01 | 7.34 | **6.00×** |
| Positive operands in [0.5, 2] | `mod` | 46.56 | 7.18 | **6.48×** |
| Mixed signs | `div` | 45.45 | 3.86 | 11.77× |
| Mixed signs | `rem` | 47.02 | 11.72 | 4.00× |
| Mixed signs | `mod` | 46.34 | 16.53 | 2.83× |
| Quotients up to about 4,000 | `div` | 48.58 | 2.32 | 20.94× |
| Quotients up to about 4,000 | `rem` | 48.22 | 42.25 | 1.14× |
| Quotients up to about 4,000 | `mod` | 50.04 | 42.36 | 1.17× |
| Near integer quotients | `div` | 38.96 | 28.29 | 1.38× |
| Near integer quotients | `rem` | 38.92 | 23.70 | 1.64× |
| Near integer quotients | `mod` | 39.45 | 23.89 | 1.65× |
| Wide `BigInt` fallback | `div` | 1,453.67 | 635.41 | 2.32× |
| Wide `BigInt` fallback | `rem` | 1,433.25 | 1,414.46 | 1.01× |
| Wide `BigInt` fallback | `mod` | 1,534.18 | 1,413.93 | 1.09× |

The positive domain matches the primary report. All three rewritten calls are below the v1.12 timings there (5.60 ns for `div`, 17.5 ns for `rem`, and 10.0 ns for `mod`). Those v1.12 timings come from the earlier comparison.

### Validation

Checks of the public methods covered 41,928 input pairs, including signed zeros, infinities, NaNs, wide exponents, subnormals, and perturbations on both sides of integer quotients. Finite test cases used exact rational references where the reference comparison applied, and all cases checked the high and low words against the existing v2 functions. A separate 50,000-case test compared the small-quotient unsigned kernel against `divrem(::UInt128, ::UInt128)`. The tests exercise the same exact fallback used by the public methods.

## Floor, ceiling, and paired quotient follow-up

### Source of the slowdown

On the primary positive workload, v2 `fld` and `cld` took about 14× as long as v1.12, and `divrem` and `fldmod` took about 4.5× as long. All four call the exact quotient-and-remainder kernel in the current v2 implementation. For `fld` and `cld`, the generated code calls the two-output kernel, packs the remainder, and then discards it. For `divrem` and `fldmod`, both outputs are needed. The added cost there comes from constructing the exact aligned integers, dividing them, and rounding the remainder. Even a quotient of zero or one takes this route today. [Exact quotient and remainder](../../src/contract/divrem.jl)

### Evaluated rewrites

1. **`fld`** uses the same certified Float64 quotient interval as `div`. For a certified nonintegral quotient, increase the truncated magnitude by one if the signs differ. At an integer boundary, derive the adjustment from whether the exact integer remainder is zero. Pack the quotient alone.
2. **`cld`** uses that interval with the complementary adjustment. Increase the magnitude by one when the signs agree and the quotient has a nonzero remainder. Preserve the current signed-zero and exceptional-input behavior through the exact path.
3. **`divrem`** returns the truncated quotient and remainder from a single calculation. An exact magnitude comparison can certify quotient zero and return the dividend. For quotient magnitude one, the error-free subtraction used by `rem` can certify both outputs. If the shortcut fails, run one exact division and pack both outputs. For head ratios above four, go straight to the existing exact kernel to limit overhead on larger quotients.
4. **`fldmod`** uses the truncating pair path for same-sign operands because their quotient is nonnegative and the remainder signs agree. For opposite signs, adjust the quotient and compute the complementary remainder together. The small-quotient path can use the exact differences `abs(y) - abs(x)` or `2 * abs(y) - abs(x)` when their guards pass. Use one exact integer division for remaining cases and apply the floor correction only to a nonzero remainder.

The prototype adds downward and upward quotient methods alongside the truncating `div` specialization. It shares the small-quotient check with the implemented scalar remainder paths. The implementation plan uses these helpers from the public methods, delegates ambiguous and special inputs to the exact path, and adds paired-result checks for `RoundUp` and opposite-sign exact multiples.

### Measured prototype speedups

Julia 1.12.7 on the same pinned CPU as the primary report. The baseline is the v2 worktree with the earlier `div`, `rem`, and `mod` changes. Three fresh process pairs alternated version order. The speedup is the median of the paired ratios.

| Function | Before ns/call | Prototype ns/call | Speedup on positive inputs [0.5, 2] | Paired range |
|:---|---:|---:|---:|---:|
| `fld` | 45.92 | 2.78 | **16.46×** | 15.17–16.85× |
| `cld` | 47.21 | 2.74 | **17.20×** | 17.12–18.14× |
| `divrem` | 45.06 | 8.83 | **5.16×** | 5.09–5.20× |
| `fldmod` | 46.92 | 8.60 | **5.41×** | 5.32–5.64× |

| Additional workload | `fld` | `cld` | `divrem` | `fldmod` |
|:---|---:|---:|---:|---:|
| Mixed signs | 20.19× | 21.39× | 3.27× | 2.20× |
| Quotients up to about 4,000 | 19.93× | 20.82× | 0.99× | 0.99× |
| Near integer quotients | 1.38× | 1.47× | 1.28× | 1.29× |
| Wide `BigInt` fallback | 2.24× | 2.33× | 1.00× | 1.00× |

The paired-result methods gained most when the small-quotient shortcut applied. They stayed close to the existing implementation on larger and wide quotients. The wide-input gains in `fld` and `cld` came from skipping remainder conversion and packing.

An isolated control for the existing truncating `div` measured 0.96–1.04× across the five workloads after retaining its dedicated entry point.

The scratch implementation matched the existing exact path word for word on 41,928 input pairs, including all three supported quotient rounding modes, signed zeros, subnormal tails, and values near integer boundaries. Finite checks also used exact rational references where applicable.

## Multiplication and division follow-up

### Multiplication

Version 1.12 rounds both cross products separately and adds them. The v2 multiply uses a fused cross-product correction and orders the input pairs by magnitude, including a low-word comparison on equal high magnitudes. The order makes the result bitwise commutative and preserves sign symmetry. Running the high-word product after that comparison and selection makes even the symmetric part of the calculation wait for the ordering.

The implemented rewrite starts `two_prod_(xh, yh)` directly from the original high words. It uses the ordered words for the cross-product correction and for the existing exceptional-result fallback. This keeps the same rounding schedule for the low word. A dedicated inline `Double64 * Double64` entry point lets the surrounding loop see the reordered work. In the standalone diagnostic, dropping the operand order altogether was faster but discarded the bitwise symmetry guarantee. [Scalar operators](../../src/arith/operators.jl) · [Operand ordering](../../src/arith/batchops.jl)

### Division

Both versions run two word divisions. V2 also checks the corrected result and guards the numerator's range before accepting it. The current correction computes a rounded high product and its error separately, subtracts them from the numerator, then uses FMA for the divisor's low word. In the positive-input diagnostic, moving to an operand-range check with the existing correction reduced the v2 time from about 2.65 to 1.68 ns per call. Fusing the high residual reduced it further to about 1.51 ns. [Guarded division](../../src/arith/totals.jl) · [Correction kernel](../../src/arith/kernels.jl)

The rewrite checks the input exponents first. In the accepted region, the head quotient and head product are normal and finite. The rounded product is close enough to the numerator that their difference is exact by Sterbenz's lemma, and the product's error is representable. Therefore `fma(-q, yh, xh)` recovers the same residual as subtracting the product and its error separately. The numerator low word, fused divisor-tail correction, and second division retain their existing order. Inputs outside the region use the existing guarded and scaled implementation.

### Public-operator timings

Julia 1.12.7 on the same pinned CPU as the primary report. The before and prototype columns compare v2 before the operator changes with the evaluated rewrite across three fresh process rounds. The speedup is the median of the paired ratios. The v1.12 column uses the same inputs in the same measurement rounds.

| Inputs | Operator | v1.12 ns/call | Before v2 ns/call | Prototype ns/call | Speedup |
|:---|:---|---:|---:|---:|---:|
| Positive operands in [0.5, 2] | `*` | 1.81 | 2.63 | 1.81 | 1.47× |
| Positive operands in [0.5, 2] | `/` | 2.06 | 2.69 | 1.58 | 1.71× |
| Mixed signs | `*` | 1.83 | 2.68 | 2.58 | 1.04× |
| Mixed signs | `/` | 2.10 | 2.66 | 1.67 | 1.61× |
| Equal high magnitudes | `*` | 1.79 | 5.97 | 4.51 | 1.32× |
| Equal high magnitudes | `/` | 2.03 | 2.67 | 1.59 | 1.68× |
| Both operands scaled by 2⁶⁰⁰ | `*` | 6.82 | 7.91 | 6.35 | 1.25× |
| Both operands scaled by 2⁶⁰⁰ | `/` | 2.03 | 2.66 | 1.57 | 1.69× |
| Operands scaled by 2⁻⁵⁰⁰ and 2⁵⁰⁰ | `*` | 1.79 | 2.32 | 1.62 | 1.43× |
| Operands scaled by 2⁻⁵⁰⁰ and 2⁵⁰⁰ | `/` | 33.59 | 34.54 | 33.61 | 1.03× |

The multiplication rewrite recovered v1.12 throughput on the original positive domain. The equal-head tie and mixed-sign workloads still cost more than v1.12 on this CPU. The division rewrite also accelerated operands scaled together by a large power of two. Inputs requiring the scaled division fallback stayed near baseline.

The division gate checks an unbiased numerator exponent from −900 to 1000, a normal divisor head, and an absolute difference between the head exponents of at most 1000. These limits keep the head quotient, product, and nonzero product error in the normal range, including with flush-to-zero enabled. An earlier narrower gate diverted large operands of similar magnitude to the fallback and slowed that workload.

The public prototype matched the existing operators bit for bit on 61,369 input pairs in each underflow mode. The inputs included equal-head ties, nonfinite values, signed zeros, and subnormal words. In 10,000 additional ordinary cases evaluated against rational references, the largest relative errors were 0.514 units for multiplication and 0.962 units for division, with units of `2^-104`.

The whole-range arithmetic conformance tests and the golden corpus also passed against the scratch implementation on Julia 1.12.7.

After integration, a fresh three-pair run measured **1.66×** for multiplication (3.11 to 1.88 ns) and **1.67×** for division (2.74 to 1.58 ns) on the positive workload. The mixed-sign workload measured **1.53×** and **1.70×**, respectively. The integrated arithmetic conformance, contraction, and layering tests passed on Julia 1.10.0, 1.11.9, 1.12.7, and 1.13.3. The bit-for-bit checks and golden corpus passed on Julia 1.12.7.
