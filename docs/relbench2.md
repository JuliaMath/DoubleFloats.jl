# CPU math functions: 2.0 source vs 1.12.0

Ratio below 1 means the 2.0 source is faster.

## Setup

- A: registered DoubleFloats 1.12.0. B: this working tree (`path:.`, branch `upstream`, version 2.0.0-DEV, with uncommitted changes in `src/`).
- Julia 1.13.3, raptorlake, one process pinned with `taskset -c 2`.
- Harness: `benchmark/compare.jl`, run from a copy of `benchmark/benchmarks.jl` cut to the `scalar` group. The arithmetic, compare, text and matrix groups and the 2.0-only `simdmap!` batch group are removed. Each benchmark is a loop over 1024 stored inputs that sums `f(x)`. Inputs are the same in both versions.
- Minimum of 3 rounds, alternating versions. Times are microseconds per 1024 calls. Command: `julia compare.jl 1.12.0 path:. 1.1 3`.
- Measured on Julia 1.13.3, not 1.12.7, so absolute times differ from `docs/regainspeed.md`.

## Summary

- Double32: 29 workloads, geometric mean 0.53, faster by >10%: 18, slower by >5%: 1
- Double64: 34 workloads, geometric mean 0.70, faster by >10%: 21, slower by >5%: 3

Slower by 10% or more: Double64 `inv` (1.14) and Double64 `sin` (1.11). Double32 `asinh` sits at 1.10. Double64 `cos` is 1.08. The 10 to 100 range `sin`/`cos` for Double64 are 1.04, and `asinh` is 1.03. The remaining ratios of 1.0 to 1.02 (acos, asin, atan(y, x), acosh) are within noise.

Largest gains are in Double32 `expm1` (0.09), `cos`/`sin`/`cbrt`/`exp` (0.15 to 0.18), `sinpi`/`cospi` (0.26), and Double64 `cbrt` (0.19), `sinpi`/`cospi` (0.24), `expm1` (0.36), `atan` (0.47).

No change: `acos`, `asin` and `atan(y, x)`, about 600 μs, 600 μs and 400 μs for both versions. These are the slowest functions in both.

## Caveats

- Single machine, one pinned core, no isolated noise measurement. Ratios within about 5% of 1 are not reliable. Rerun `inv` and `sin` for Double64 before treating them as regressions.
- The working tree has uncommitted edits, so this is not a release candidate commit.
- Only scalar calls are measured. Accuracy is not compared here; see `docs/worstulps.md`.

## Double64

| Function | 1.12.0 (μs) | 2.0 (μs) | 2.0 / 1.12.0 |
|:--|--:|--:|--:|
| abs | 7.36 | 5.11 | 0.69 |
| acos | 624.9 | 625.24 | 1.00 |
| acosh | 72.51 | 59.27 | 0.82 |
| asin | 606.31 | 605.79 | 1.00 |
| asinh | 85.12 | 87.33 | 1.03 |
| atan | 151.51 | 71.05 | 0.47 |
| atan(y, x) | 403.01 | 401.44 | 1.00 |
| atanh | 78.59 | 63.69 | 0.81 |
| cbrt | 126.39 | 23.62 | 0.19 |
| cos | 69.38 | 74.82 | 1.08 |
| cos, 10 to 100 | 461.74 | 479.71 | 1.04 |
| cosh | 66.88 | 42.73 | 0.64 |
| cospi | 391.33 | 93.34 | 0.24 |
| exp | 38.93 | 22.38 | 0.57 |
| exp, -600 to 600 | 38.92 | 22.39 | 0.58 |
| exp10 | 38.91 | 35.74 | 0.92 |
| exp2 | 35.1 | 22.66 | 0.65 |
| expm1 | 107.64 | 38.29 | 0.36 |
| floor | 7.26 | 5.04 | 0.69 |
| inv | 7.81 | 8.93 | 1.14 |
| log | 34.61 | 24.01 | 0.69 |
| log, 1e-200 to 1e200 | 34.48 | 35.04 | 1.02 |
| log10 | 34.68 | 34.74 | 1.00 |
| log1p | 37.9 | 30.41 | 0.80 |
| log2 | 31.4 | 23.97 | 0.76 |
| round | 7.48 | 6.2 | 0.83 |
| sin | 68.86 | 76.54 | 1.11 |
| sin, 10 to 100 | 461.2 | 481.84 | 1.04 |
| sinh | 80.26 | 47.24 | 0.59 |
| sinh, 100 to 700 | 42.07 | 26.73 | 0.64 |
| sinpi | 389.2 | 94.84 | 0.24 |
| sqrt | 7.19 | 5.05 | 0.70 |
| tan | 82.04 | 77.81 | 0.95 |
| tanh | 74.43 | 47.84 | 0.64 |

## Double32

| Function | 1.12.0 (μs) | 2.0 (μs) | 2.0 / 1.12.0 |
|:--|--:|--:|--:|
| abs | 6.79 | 6.42 | 0.95 |
| acos | 621.58 | 621.29 | 1.00 |
| acosh | 80.01 | 81.67 | 1.02 |
| asin | 604.9 | 603.96 | 1.00 |
| asinh | 94.36 | 103.36 | 1.10 |
| atan | 159.77 | 73.94 | 0.46 |
| atan(y, x) | 399.33 | 398.1 | 1.00 |
| atanh | 84.34 | 82.41 | 0.98 |
| cbrt | 130.76 | 21.63 | 0.17 |
| cos | 76.06 | 11.09 | 0.15 |
| cosh | 75.98 | 46.11 | 0.61 |
| cospi | 390.5 | 100.55 | 0.26 |
| exp | 46.9 | 8.49 | 0.18 |
| exp10 | 24.91 | 22.86 | 0.92 |
| exp2 | 22.49 | 8.14 | 0.36 |
| expm1 | 115.48 | 10.9 | 0.09 |
| floor | 6.81 | 6.35 | 0.93 |
| inv | 7.22 | 7.04 | 0.98 |
| log | 42.45 | 30.76 | 0.72 |
| log10 | 42.44 | 12.93 | 0.30 |
| log1p | 48.11 | 45.31 | 0.94 |
| log2 | 40.2 | 30.54 | 0.76 |
| round | 9.48 | 5.23 | 0.55 |
| sin | 75.54 | 11.4 | 0.15 |
| sinh | 88.26 | 48.62 | 0.55 |
| sinpi | 389.54 | 101.72 | 0.26 |
| sqrt | 6.73 | 5.76 | 0.86 |
| tan | 88.05 | 77.97 | 0.89 |
| tanh | 81.09 | 50.37 | 0.62 |

## Follow-up: sin and cos single-output route, Double64-to-Double32 narrowing

Microbenchmarks in a loop over 1024 inputs, same machine and core as above (ns per call, 1.12.0 / v2 before / v2 after):

| Operation | 1.12.0 | v2 before | v2 after |
|:--|--:|--:|--:|
| Double64 `sin` | 63.3 | 68.6 | 58.8 |
| Double64 `cos` | 63.6 | 68.9 | 61.7 |
| `Double32(::Double64)` | 0.35 | 3.86 | 3.10 |

- `sin` and `cos` formed both functions in `sincos_kernel` and dropped one. `_sincos_part` in `src/elementary/trig.jl` forms only the requested one, with the same operations. Results were bit-identical to the old path on 11,000,006 inputs, including inputs near multiples of π/2.
- `_narrow_pair_fast` in `src/core/constructors.jl` handles the ordinary case and returns `nothing` for midpoints, subnormal or overflowing results and other rare cases, which take the unchanged general path. Results were bit-identical to the general path on 21,988,989 inputs, including midpoints and extremes.
- `Pkg.test()` passes.
- The narrowing still costs about 9 times the 1.12.0 time, because 1.12.0 did not round to the nearest pair at midpoints. A much faster version needs a SIMD-friendly form with no early return.
- Not yet addressed: `inv` (about 1 ns slower, cause not found) and the guarded multiply, divide and `sqrt` helpers that `asinh` uses.

## Follow-up: Double64 `inv`

Loop over 1024 inputs, ns per call: 1.12.0 3.65, v2 before 4.8, v2 after 4.35.

- `inv_g` in `src/arith/totals.jl` inlined the whole branch-free `div_w` fallback next to the hot path. The fallback now goes through `_div_slow`, which is `@noinline`, as in `add_g`, `mul_g` and `div_g`. Results were bit-identical to `inv_w` on 5,997,060 inputs, including zeros, infinities, NaN, subnormals and the extremes of the range. `Pkg.test()` passes.
- 0.45 ns of the 1.15 ns gap is closed. The remaining gap is not explained. The same arithmetic chain runs at 4.4 ns when compiled in the 1.12.0 environment, and the 1.12.0 `inv` runs at 3.65 ns, so it is code layout or scheduling, not the kernel. Removing the guard, the call, or the vectorizer did not change it (the `-vectorize-slp=false` setting may not have taken effect).
- Double64 `*` costs about 1 ns more than in 1.12.0 because `mul_dbdb_db(::Double64, ::Double64)` orders its operands before multiplying, so that `x * y` and `y * x` agree bit for bit. A cheaper symmetric form is possible but changes the last bit of results, so it is a decision for the maintainers, not a drop-in speedup.
