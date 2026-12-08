# Benchmark tables: DoubleFloats 1.12.0 against 2.0, and GPUDouble32 on a device

Measured on 2026-12-08. Speedup is always the first time divided by the second, so a value above 1 means the second is faster.

- **CPU tables.** The time of the 1.12.0 function divided by the time of the 2.0 function, for the same type on the same domain. 1.12.0 is the registered release; 2.0 is the working tree of branch `upstream` (2.0.0-DEV with the uncommitted changes of `docs/newfixes.md`). Julia 1.12.7, one core of an Intel i9-14900K (`taskset -c 2`). Each row fills a 1024-element array with `f(x)` or `f(x, y)` in a scalar loop, from stored inputs that are identical in both versions; the time is the minimum over 300 samples of 4 passes and over 3 rounds, in nanoseconds per call. Harness: `benchmark/studies/relspeedup.jl 1.12.0 path:. 3`. The figures are those of `docs/btable.md` and `docs/reports/relspeedup2.md` (seventh run), which also describe the inputs.
- **Device table.** `GPUDouble32` on an NVIDIA GeForce RTX 5090 (CUDA.jl 6.6.0, Julia 1.12.7). The 1024 inputs of the Double32 row are converted with `GPUDouble32.(xs)`, repeated to 2^22 elements in a `CuArray`, and timed as `out .= f.(a)` (or `f.(a, b)`) with `CUDA.@sync`: the minimum of 15 runs, divided by 2^22, in nanoseconds per element. No transfer between host and device is included. The first 1024 results were compared with the host's 2.0 `Double32` results.
- **What the device comparison is.** The CPU figure is one core running a scalar loop; the device figure is the whole device running one broadcast over four million elements. The ratio is a throughput ratio between those two ways of working, not a ratio between two implementations on equal hardware.
- Inputs are normalized pairs: a high word drawn from the domain and a low word of up to a quarter of its last place. "word" rows use the constant 1.5 as the second operand.

## Double64 on the CPU: 1.12.0 against 2.0

131 rows. Geometric mean of the speedup 1.57×; 102 rows at 1.05× or more, 18 within 5% of 1.12.0, 11 below 0.95×. The integer quotient and remainder are exact in 2.0 and are not in 1.12.0, so a ratio below 1 in that group compares an exact result with a rounded one.

### Arithmetic on two pairs

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `+` | 0.5 to 2 | 2.25 | 1.95 | 1.15× |  |
| `+` | exact cancellation, y = -x | 2.24 | 1.97 | 1.14× | Zero result leaves the kernel; the exit returns it directly. |
| `+` | near cancellation, y = -x(1 - δ) | 2.24 | 1.94 | 1.15× |  |
| `+` | sum overflows | 7.84 | 2.47 | 3.18× | Result is infinite: settled in the exit, without the total form. |
| `+` | wide magnitudes, random signs | 2.24 | 1.94 | 1.15× |  |
| `-` | 0.5 to 2 | 2.21 | 1.95 | 1.13× |  |
| `-` | difference overflows | 7.84 | 2.62 | 3.00× | Result is infinite: settled in the exit, without the total form. |
| `-` | exact cancellation, y = x | 2.20 | 1.94 | 1.14× | Zero result leaves the kernel; the exit returns it directly. |
| `-` | near cancellation, y = x(1 - δ) | 2.20 | 1.96 | 1.13× |  |
| `-` | wide magnitudes, random signs | 2.22 | 1.95 | 1.14× |  |
| `*` | 0.5 to 2 | 1.60 | 1.04 | 1.54× |  |
| `*` | product overflows | 6.52 | 1.68 | 3.89× | Result is infinite: settled in the exit, without the total form. |
| `*` | product underflows | 1.59 | 1.24 | 1.29× | Every result is zero. |
| `*` | wide magnitudes, random signs | 1.60 | 1.04 | 1.54× |  |
| `/` | 0.5 to 2 | 1.97 | 1.56 | 1.26× |  |
| `/` | numerator above the scaling threshold | 1.96 | 1.93 | 1.02× | Numerators at or above floatmax/8: the exit tests the low words before returning the kernel's result. |
| `/` | numerator below the scaling threshold | 9.52 | 13.86 | 0.69× | Numerators of 1e-300 to 1e-200: those below the scaling threshold take the total form, and their subnormal low words dominate both versions. |
| `/` | quotient overflows | 6.41 | 2.15 | 2.98× | Result is infinite: settled in the exit, without the total form. |
| `/` | wide magnitudes, random signs | 1.97 | 1.56 | 1.26× |  |

### Arithmetic on a pair and a word

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `+ word` | Double + 1.5 | 1.92 | 1.76 | 1.09× |  |
| `- word` | Double - 1.5 | 1.93 | 1.77 | 1.09× |  |
| `* word` | Double * 1.5 | 1.51 | 0.675 | 2.23× | Dedicated pair-with-word kernel. |
| `/ word` | Double / 1.5 | 2.06 | 1.72 | 1.20× |  |

### Reciprocal, roots and hypot

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `inv` | 0.1 to 2 | 3.55 | 3.12 | 1.14× |  |
| `inv` | 1e-200 to 1e200 | 3.55 | 3.12 | 1.14× |  |
| `sqrt` | 0.1 to 2 | 1.76 | 1.76 | 1.00× | Same kernel in both versions. |
| `sqrt` | 1e-200 to 1e200 | 1.76 | 1.76 | 1.00× | Same kernel in both versions. |
| `cbrt` | 0.1 to 20 | 117.3 | 16.60 | 7.07× |  |
| `cbrt` | 1e-200 to 1e200 | 137.1 | 16.60 | 8.26× |  |
| `hypot` | 0.5 to 2 | 16.37 | 13.66 | 1.20× |  |
| `hypot` | wide, log-uniform | 21.57 | 3.80 | 5.68× | Far-apart magnitudes leave early. |

### Integer quotient and remainder

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `div` | wide magnitudes, random signs | 6.04 | 6.35 | 0.95× | A third of the quotients are above 2^96: pair quotient and one correction. 1.12.0 rounds `x / y`, which is not the exact integer quotient here. |
| `div` | x 0.5 to 2, y 1e-20 to 1e-10 | 6.17 | 4.27 | 1.44× | Quotients of 2^32 to 2^67: first and second tiers mixed. |
| `div` | x 0.5 to 20, y 0.5 to 2 | 5.52 | 1.28 | 4.32× | Quotient below 2^49: one division of the high words. |
| `div` | x 0.5 to 20, y 0.5 to 2, random signs | 6.63 | 1.32 | 5.02× | Quotient below 2^49: one division of the high words. |
| `div` | x 1e15 to 1e18, y 0.5 to 2 | 6.42 | 5.88 | 1.09× | Quotients of 2^49 to 2^61: pair-quotient tier. 1.12.0 is wrong for 81 of 2000 such pairs. |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | 5.51 | 1.28 | 4.31× | Quotient below 2^49: one division of the high words. |
| `div` | x 1e6 to 1e12, y 1e-3 to 1 | 5.55 | 1.35 | 4.11× | Quotient below 2^49: one division of the high words. |
| `fld` | wide magnitudes, random signs | 5.06 | 6.42 | 0.79× | A third of the quotients are above 2^96: pair quotient and one correction. 1.12.0 rounds `x / y`, which is not the exact integer quotient here. |
| `fld` | x 0.5 to 2, y 1e-20 to 1e-10 | 4.19 | 4.23 | 0.99× | Quotients of 2^32 to 2^67: first and second tiers mixed. |
| `fld` | x 0.5 to 20, y 0.5 to 2 | 3.42 | 1.43 | 2.39× | Quotient below 2^49: one division of the high words. |
| `fld` | x 0.5 to 20, y 0.5 to 2, random signs | 3.42 | 1.48 | 2.31× | Quotient below 2^49: one division of the high words. |
| `fld` | x 1e15 to 1e18, y 0.5 to 2 | 5.17 | 5.95 | 0.87× | Quotients of 2^49 to 2^61: pair-quotient tier. 1.12.0 is wrong for 81 of 2000 such pairs. |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | 3.42 | 1.43 | 2.39× | Quotient below 2^49: one division of the high words. |
| `fld` | x 1e6 to 1e12, y 1e-3 to 1 | 3.45 | 1.52 | 2.27× | Quotient below 2^49: one division of the high words. |
| `cld` | wide magnitudes, random signs | 4.88 | 6.42 | 0.76× | A third of the quotients are above 2^96: pair quotient and one correction. 1.12.0 rounds `x / y`, which is not the exact integer quotient here. |
| `cld` | x 0.5 to 2, y 1e-20 to 1e-10 | 4.34 | 4.26 | 1.02× | Quotients of 2^32 to 2^67: first and second tiers mixed. |
| `cld` | x 0.5 to 20, y 0.5 to 2 | 3.42 | 1.42 | 2.40× | Quotient below 2^49: one division of the high words. |
| `cld` | x 0.5 to 20, y 0.5 to 2, random signs | 3.41 | 1.46 | 2.34× | Quotient below 2^49: one division of the high words. |
| `cld` | x 1e15 to 1e18, y 0.5 to 2 | 5.25 | 6.13 | 0.86× | Quotients of 2^49 to 2^61: pair-quotient tier. 1.12.0 is wrong for 81 of 2000 such pairs. |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | 3.42 | 1.45 | 2.36× | Quotient below 2^49: one division of the high words. |
| `cld` | x 1e6 to 1e12, y 1e-3 to 1 | 3.45 | 1.51 | 2.28× | Quotient below 2^49: one division of the high words. |
| `rem` | wide magnitudes, random signs | 17.34 | 60.54 | 0.29× | Large quotients take several passes of the exact residual. 1.12.0 is not exact here. |
| `rem` | x 0.5 to 2, y 1e-20 to 1e-10 | 17.43 | 29.07 | 0.60× | Quotients of 2^32 to 2^67: one pass below 2^49, several above. |
| `rem` | x 0.5 to 20, y 0.5 to 2 | 17.03 | 5.45 | 3.12× | Quotient below 2^49: one pass, residual of four exact words. |
| `rem` | x 0.5 to 20, y 0.5 to 2, random signs | 17.24 | 5.55 | 3.11× | Quotient below 2^49: one pass, residual of four exact words. |
| `rem` | x 1e15 to 1e18, y 0.5 to 2 | 17.67 | 47.00 | 0.38× | Quotients of 2^49 to 2^61: two passes of the exact residual. The 1.12.0 remainder is off by up to a whole divisor. |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | 17.05 | 5.44 | 3.13× | Quotient below 2^49: one pass, residual of four exact words. |
| `rem` | x 1e6 to 1e12, y 1e-3 to 1 | 17.06 | 5.72 | 2.98× | Quotient below 2^49: one pass, residual of four exact words. |
| `mod` | wide magnitudes, random signs | 11.68 | 70.84 | 0.16× | Large quotients take several passes of the exact residual. 1.12.0 is not exact here. |
| `mod` | x 0.5 to 2, y 1e-20 to 1e-10 | 11.39 | 29.08 | 0.39× | Quotients of 2^32 to 2^67: one pass below 2^49, several above. |
| `mod` | x 0.5 to 20, y 0.5 to 2 | 9.69 | 5.73 | 1.69× | Quotient below 2^49: one pass, residual of four exact words. |
| `mod` | x 0.5 to 20, y 0.5 to 2, random signs | 9.72 | 6.40 | 1.52× | Quotient below 2^49: one pass, residual of four exact words. |
| `mod` | x 1e15 to 1e18, y 0.5 to 2 | 12.53 | 47.27 | 0.27× | Quotients of 2^49 to 2^61: two passes of the exact residual. The 1.12.0 remainder is off by up to a whole divisor. |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | 9.77 | 5.72 | 1.71× | Quotient below 2^49: one pass, residual of four exact words. |
| `mod` | x 1e6 to 1e12, y 1e-3 to 1 | 9.84 | 6.06 | 1.62× | Quotient below 2^49: one pass, residual of four exact words. |

### Exponential

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `exp` | -5 to 5 | 31.64 | 15.95 | 1.98× |  |
| `exp` | -600 to 600 | 31.62 | 15.95 | 1.98× |  |
| `exp` | -740 to -680 | 81.92 | 53.15 | 1.54× | Results near underflow: outside the fast range (-670 to 709.78). |
| `exp2` | -5 to 5 | 28.92 | 15.78 | 1.83× |  |
| `exp2` | -900 to 900 | 28.93 | 15.81 | 1.83× |  |
| `exp10` | -3 to 3 | 31.66 | 27.11 | 1.17× |  |
| `exp10` | -300 to 300 | 32.43 | 27.84 | 1.17× |  |
| `expm1` | -0.3 to 0.3 | 98.62 | 29.38 | 3.36× |  |
| `expm1` | -1 to 1 | 70.11 | 33.75 | 2.08× |  |
| `expm1` | 1.5 to 20 | 38.40 | 21.20 | 1.81× | Outside \|x\| ≤ 1: through `exp`. |

### Logarithm

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `log` | 0.1 to 20 | 28.44 | 17.90 | 1.59× |  |
| `log` | 1e-100 to 1e100 | 28.99 | 18.00 | 1.61× |  |
| `log` | 1e-300 to 1e-160 | 31.22 | 29.00 | 1.08× | Outside 2^-500 to 2^500. |
| `log` | 1e160 to 1e300 | 28.21 | 26.53 | 1.06× | Outside 2^-500 to 2^500. |
| `log2` | 0.1 to 20 | 26.65 | 17.89 | 1.49× |  |
| `log2` | 1e-100 to 1e100 | 27.17 | 17.84 | 1.52× |  |
| `log2` | 1e-300 to 1e-160 | 29.42 | 27.60 | 1.07× | Outside 2^-500 to 2^500. |
| `log10` | 0.1 to 20 | 28.37 | 26.60 | 1.07× |  |
| `log10` | 1e-100 to 1e100 | 29.12 | 26.95 | 1.08× |  |
| `log1p` | -0.1 to 0.1 | 27.14 | 21.66 | 1.25× |  |
| `log1p` | 0.2 to 20 | 34.97 | 22.16 | 1.58× | Outside \|x\| ≤ 0.125: through `log`. |
| `log1p` | 1e-300 to 1e-5 | 56.28 | 4.78 | 11.8× | Tiny arguments: short series. |

### Circular

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `sin` | -0.09 to 0.09 | 32.66 | 31.92 | 1.02× |  |
| `sin` | -6.2 to 6.2 | 65.42 | 59.00 | 1.11× |  |
| `sin` | 10 to 100 | 459.7 | 472.1 | 0.97× | Beyond the circle reduction (6.28): the extended route, as in 1.12.0. |
| `cos` | -0.09 to 0.09 | 34.26 | 33.80 | 1.01× |  |
| `cos` | -6.2 to 6.2 | 65.37 | 59.57 | 1.10× |  |
| `cos` | 10 to 100 | 459.9 | 472.5 | 0.97× | Beyond the circle reduction (6.28): the extended route, as in 1.12.0. |
| `tan` | -0.5 to 0.5 | 59.24 | 32.75 | 1.81× |  |
| `tan` | -6.2 to 6.2 | 103.2 | 96.39 | 1.07× |  |
| `tan` | 0.6 to 1.5 | 85.10 | 80.19 | 1.06× |  |
| `tan` | 10 to 100 | 513.4 | 524.8 | 0.98× | Beyond the circle reduction (6.28): the extended route, as in 1.12.0. |
| `sinpi` | -1 to 1 | 387.8 | 77.97 | 4.97× |  |
| `sinpi` | 10 to 60 | 474.6 | 85.74 | 5.54× |  |
| `cospi` | -1 to 1 | 388.9 | 78.44 | 4.96× |  |
| `cospi` | 10 to 60 | 472.8 | 85.88 | 5.50× |  |

### Inverse circular

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `asin` | -0.5 to 0.5 | 466.7 | 467.0 | 1.00× | Same algorithm in both versions. |
| `asin` | 0.9 to 1 | 847.7 | 823.1 | 1.03× | Same algorithm in both versions. |
| `acos` | -0.5 to 0.5 | 486.9 | 487.9 | 1.00× | Same algorithm in both versions. |
| `acos` | 0.9 to 1 | 879.3 | 829.8 | 1.06× | Same algorithm in both versions. |
| `atan` | -1 to 1 | 145.6 | 51.40 | 2.83× |  |
| `atan` | 1 to 1e6 | 114.4 | 64.34 | 1.78× |  |
| `atan` | 1e-300 to 1e-17 | 192.8 | 4.06 | 47.4× | Below 1.1e-16 the result is the argument. |
| `atan(y, x)` | -5 to 5 | 414.7 | 413.7 | 1.00× | Same algorithm in both versions. |
| `atan(y, x)` | 0.5 to 2 | 401.9 | 402.3 | 1.00× | Same algorithm in both versions. |

### Hyperbolic

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `sinh` | -1 to 1 | 97.30 | 25.04 | 3.89× |  |
| `sinh` | -5 to 5 | 63.96 | 33.60 | 1.90× |  |
| `sinh` | 40 to 700 | 33.57 | 21.74 | 1.54× |  |
| `sinh` | 709 to 710 | 551.9 | 553.4 | 1.00× | At the edge of overflow: general route, as in 1.12.0. |
| `cosh` | -1 to 1 | 54.63 | 24.01 | 2.28× |  |
| `cosh` | -5 to 5 | 54.64 | 30.17 | 1.81× |  |
| `cosh` | 40 to 700 | 33.27 | 17.91 | 1.86× |  |
| `cosh` | 709 to 710 | 551.7 | 552.3 | 1.00× | At the edge of overflow: general route, as in 1.12.0. |
| `tanh` | -1 to 1 | 75.82 | 32.58 | 2.33× |  |
| `tanh` | 1 to 3 | 59.96 | 40.46 | 1.48× |  |
| `tanh` | 3 to 20 | 59.99 | 40.20 | 1.49× |  |

### Inverse hyperbolic

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `asinh` | -5 to 5 | 74.87 | 59.14 | 1.27× |  |
| `asinh` | -64 to 64 | 75.13 | 61.02 | 1.23× |  |
| `asinh` | 1e17 to 1e300 | 38.76 | 33.65 | 1.15× |  |
| `acosh` | 1.0001 to 1.5 | 64.98 | 45.00 | 1.44× |  |
| `acosh` | 1.5 to 64 | 64.98 | 44.83 | 1.45× |  |
| `acosh` | 1e17 to 1e300 | 39.02 | 29.04 | 1.34× |  |
| `atanh` | -0.5 to 0.5 | 55.02 | 39.89 | 1.38× |  |
| `atanh` | 0.5 to 0.99 | 83.89 | 56.50 | 1.48× |  |
| `atanh` | 0.999999 to 1 | 83.88 | 56.60 | 1.48× |  |

## Double32 on the CPU: 1.12.0 against 2.0

106 rows. Geometric mean of the speedup 1.82×; 83 rows at 1.05× or more, 17 within 5% of 1.12.0, 6 below 0.95×. The integer quotient and remainder are exact in 2.0 and are not in 1.12.0, so a ratio below 1 in that group compares an exact result with a rounded one.

### Arithmetic on two pairs

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `+` | 0.5 to 2 | 2.05 | 1.87 | 1.10× |  |
| `+` | exact cancellation, y = -x | 2.05 | 1.99 | 1.03× | Zero result leaves the kernel; the exit returns it directly. |
| `+` | near cancellation, y = -x(1 - δ) | 2.05 | 1.88 | 1.09× |  |
| `+` | sum overflows | 6.61 | 2.40 | 2.75× | Result is infinite: settled in the exit, without the total form. |
| `+` | wide magnitudes, random signs | 2.05 | 1.87 | 1.10× |  |
| `-` | 0.5 to 2 | 2.04 | 1.91 | 1.07× |  |
| `-` | difference overflows | 6.69 | 2.49 | 2.69× | Result is infinite: settled in the exit, without the total form. |
| `-` | exact cancellation, y = x | 2.04 | 1.98 | 1.03× | Zero result leaves the kernel; the exit returns it directly. |
| `-` | near cancellation, y = x(1 - δ) | 2.04 | 1.90 | 1.07× |  |
| `-` | wide magnitudes, random signs | 2.04 | 1.90 | 1.07× |  |
| `*` | 0.5 to 2 | 1.42 | 1.19 | 1.19× |  |
| `*` | product overflows | 3.79 | 1.66 | 2.29× | Result is infinite: settled in the exit, without the total form. |
| `*` | product underflows | 17.73 | 18.81 | 0.94× | Every result is zero or subnormal; the processor's subnormal handling dominates both versions. |
| `*` | wide magnitudes, random signs | 1.45 | 1.23 | 1.18× |  |
| `/` | 0.5 to 2 | 1.80 | 1.69 | 1.06× |  |
| `/` | numerator above the scaling threshold | 1.79 | 2.06 | 0.87× | Numerators at or above floatmax/8: the exit tests the low words before returning the kernel's result. |
| `/` | numerator below the scaling threshold | 3.83 | 3.70 | 1.04× | Numerators of 1e-30 to 1e-20; those below 7.9e-31 take the total form. |
| `/` | quotient overflows | 2.52 | 2.02 | 1.25× | Result is infinite: settled in the exit, without the total form. |
| `/` | wide magnitudes, random signs | 1.80 | 1.70 | 1.06× |  |

### Arithmetic on a pair and a word

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `+ word` | Double + 1.5 | 1.87 | 1.77 | 1.06× | Inside the Double32 fast range. |
| `- word` | Double - 1.5 | 1.87 | 1.82 | 1.03× | Inside the Double32 fast range. |
| `* word` | Double * 1.5 | 1.61 | 1.11 | 1.46× | Inside the Double32 fast range. |
| `/ word` | Double / 1.5 | 2.51 | 2.01 | 1.24× | Inside the Double32 fast range. |

### Reciprocal, roots and hypot

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `inv` | 0.1 to 20 | 3.36 | 2.90 | 1.16× | One Float64 reciprocal for magnitudes of 2^-70 to 2^70. |
| `inv` | 1e-20 to 1e-3 | 3.37 | 2.90 | 1.16× | One Float64 reciprocal for magnitudes of 2^-70 to 2^70. |
| `inv` | 1e3 to 1e20 | 3.37 | 2.92 | 1.16× | One Float64 reciprocal for magnitudes of 2^-70 to 2^70. |
| `sqrt` | 0.1 to 2 | 1.06 | 1.16 | 0.91× | 2.0 normalizes the result pair, which 1.12.0 does not. |
| `sqrt` | 1e-30 to 1e30 | 1.08 | 1.20 | 0.91× | 2.0 normalizes the result pair, which 1.12.0 does not. |
| `cbrt` | 0.1 to 20 | 121.9 | 15.76 | 7.74× |  |
| `cbrt` | 1e-30 to 1e30 | 121.9 | 15.77 | 7.73× |  |
| `hypot` | 0.5 to 2 | 14.51 | 6.43 | 2.26× |  |
| `hypot` | wide, log-uniform | 34.83 | 11.36 | 3.06× | Far-apart magnitudes leave early. |

### Integer quotient and remainder

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `div` | wide magnitudes, random signs | 4.62 | 3.23 | 1.43× | Quotients up to 1e30: exact two-word quotient in Float64. 1.12.0 rounds `x / y`, which is not the exact integer quotient here. |
| `div` | x 0.5 to 20, y 0.5 to 2 | 3.65 | 1.10 | 3.30× | Quotient settled by one Float32 division. |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | 4.31 | 2.94 | 1.46× | Quotients up to 2e6, above the Float32 first tier (2^20) for some inputs, which take the Float64 tier. |
| `fld` | wide magnitudes, random signs | 3.50 | 3.38 | 1.04× | Quotients up to 1e30: exact two-word quotient in Float64. 1.12.0 rounds `x / y`, which is not the exact integer quotient here. |
| `fld` | x 0.5 to 20, y 0.5 to 2 | 2.93 | 1.22 | 2.41× | Quotient settled by one Float32 division. |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | 3.23 | 3.05 | 1.06× | Quotients up to 2e6, above the Float32 first tier (2^20) for some inputs, which take the Float64 tier. |
| `cld` | wide magnitudes, random signs | 3.59 | 3.35 | 1.07× | Quotients up to 1e30: exact two-word quotient in Float64. 1.12.0 rounds `x / y`, which is not the exact integer quotient here. |
| `cld` | x 0.5 to 20, y 0.5 to 2 | 2.93 | 1.25 | 2.34× | Quotient settled by one Float32 division. |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | 3.24 | 3.10 | 1.05× | Quotients up to 2e6, above the Float32 first tier (2^20) for some inputs, which take the Float64 tier. |
| `rem` | wide magnitudes, random signs | 11.06 | 16.56 | 0.67× | Large quotients take several passes of the exact residual. 1.12.0 is not exact here. |
| `rem` | x 0.5 to 20, y 0.5 to 2 | 9.97 | 6.29 | 1.58× | Exact remainder in one Float64 fused operation. |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | 10.42 | 6.52 | 1.60× | Exact remainder in one Float64 fused operation. |
| `mod` | wide magnitudes, random signs | 9.94 | 25.83 | 0.38× | Large quotients take several passes of the exact residual. 1.12.0 is not exact here. |
| `mod` | x 0.5 to 20, y 0.5 to 2 | 8.28 | 6.70 | 1.24× | Exact remainder in one Float64 fused operation. |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | 8.75 | 6.95 | 1.26× | Exact remainder in one Float64 fused operation. |

### Exponential

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `exp` | -60 to 80 | 37.93 | 4.77 | 7.95× | Inside the Double32 fast range. |
| `exp` | -87 to -65 | 37.84 | 22.11 | 1.71× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `exp` | 81 to 88 | 37.95 | 21.75 | 1.74× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `exp2` | -90 to 110 | 16.96 | 4.51 | 3.76× | Inside the Double32 fast range. |
| `exp2` | 113 to 127 | 16.97 | 14.82 | 1.15× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `exp10` | -3 to 3 | 19.57 | 16.36 | 1.20× |  |
| `exp10` | -30 to 30 | 19.70 | 16.43 | 1.20× |  |
| `expm1` | -0.5 to 0.5 | 109.4 | 6.59 | 16.6× | Inside the Double32 fast range. |
| `expm1` | 1 to 20 | 45.22 | 32.42 | 1.39× | Outside the Double32 fast range: computed in Double64 and narrowed. |

### Logarithm

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `log` | 0.15 to 0.85 | 34.86 | 6.28 | 5.55× | Inside the Double32 fast range. |
| `log` | 0.9 to 1.1 | 32.08 | 26.02 | 1.23× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `log` | 1.2 to 8 | 35.12 | 6.34 | 5.54× | Inside the Double32 fast range. |
| `log` | 10 to 1e30 | 35.10 | 23.86 | 1.47× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `log2` | 0.15 to 0.85 | 32.12 | 6.43 | 5.00× | Inside the Double32 fast range. |
| `log2` | 0.9 to 1.1 | 30.28 | 25.97 | 1.17× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `log2` | 1.2 to 8 | 32.23 | 6.46 | 4.99× | Inside the Double32 fast range. |
| `log2` | 10 to 1e30 | 32.24 | 23.75 | 1.36× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `log10` | 0.1 to 20 | 35.22 | 7.98 | 4.41× | Inside the Double32 fast range. |
| `log10` | 1e-30 to 0.05 | 34.86 | 32.88 | 1.06× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `log10` | 50 to 1e30 | 35.03 | 32.96 | 1.06× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `log1p` | -0.06 to 0.06 | 27.95 | 6.55 | 4.27× | Inside the Double32 fast range. |
| `log1p` | 0.1 to 20 | 41.38 | 34.16 | 1.21× | Outside the Double32 fast range: computed in Double64 and narrowed. |

### Circular

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `sin` | -4 to 4 | 69.71 | 7.31 | 9.53× | Inside the Double32 fast range. |
| `sin` | 10 to 30 | 453.3 | 458.7 | 0.99× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `sin` | 1e-6 to 1e-4 | 37.69 | 36.46 | 1.03× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `sin` | 50 to 1000 | 457.9 | 463.2 | 0.99× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `cos` | -4 to 4 | 69.96 | 7.30 | 9.58× | Inside the Double32 fast range. |
| `cos` | 10 to 30 | 454.0 | 458.0 | 0.99× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `cos` | 1e-6 to 1e-4 | 37.91 | 38.21 | 0.99× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `cos` | 50 to 1000 | 459.4 | 463.6 | 0.99× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `tan` | -0.5 to 0.5 | 63.98 | 6.30 | 10.2× | Inside the Double32 fast range. |
| `tan` | 0.6 to 1.5 | 90.22 | 85.05 | 1.06× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `sinpi` | -1 to 1 | 384.4 | 92.60 | 4.15× |  |
| `sinpi` | 10 to 60 | 470.7 | 100.8 | 4.67× |  |
| `cospi` | -1 to 1 | 386.2 | 91.98 | 4.20× |  |
| `cospi` | 10 to 60 | 471.0 | 100.2 | 4.70× |  |

### Inverse circular

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `asin` | -0.5 to 0.5 | 463.9 | 464.8 | 1.00× | Same algorithm in both versions. |
| `asin` | 0.9 to 1 | 840.7 | 820.0 | 1.03× | Same algorithm in both versions. |
| `acos` | -0.5 to 0.5 | 483.5 | 484.8 | 1.00× | Same algorithm in both versions. |
| `acos` | 0.9 to 1 | 877.2 | 825.9 | 1.06× | Same algorithm in both versions. |
| `atan` | -1 to 1 | 146.6 | 7.22 | 20.3× | Inside the Double32 fast range. |
| `atan` | 1.5 to 10 | 132.9 | 79.00 | 1.68× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `atan` | 1e-6 to 1e-3 | 123.0 | 6.32 | 19.5× | Inside the Double32 fast range. |
| `atan(y, x)` | -5 to 5 | 407.8 | 408.3 | 1.00× | Same algorithm in both versions. |
| `atan(y, x)` | 0.5 to 2 | 396.1 | 396.5 | 1.00× | Same algorithm in both versions. |

### Hyperbolic

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `sinh` | -1 to 1 | 103.4 | 6.54 | 15.8× | Inside the Double32 fast range. |
| `sinh` | 1.5 to 10 | 58.95 | 53.47 | 1.10× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `sinh` | 20 to 80 | 46.23 | 40.67 | 1.14× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `cosh` | -1 to 1 | 61.55 | 4.25 | 14.5× | Inside the Double32 fast range. |
| `cosh` | 1.5 to 10 | 58.74 | 48.54 | 1.21× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `cosh` | 20 to 80 | 46.08 | 35.06 | 1.31× | Outside the Double32 fast range: computed in Double64 and narrowed. |
| `tanh` | -1 to 1 | 84.36 | 6.11 | 13.8× | Inside the Double32 fast range. |
| `tanh` | 1.5 to 10 | 68.86 | 49.32 | 1.40× | Outside the Double32 fast range: computed in Double64 and narrowed. |

### Inverse hyperbolic

| Function | Domain | 1.12.0 (ns) | 2.0 (ns) | Speedup | Notes |
|:--|:--|--:|--:|--:|:--|
| `asinh` | -5 to 5 | 83.47 | 64.29 | 1.30× | Through Double64 in both versions. |
| `asinh` | 1e10 to 1e30 | 57.99 | 43.26 | 1.34× | Through Double64 in both versions. |
| `acosh` | 1.0001 to 1.5 | 70.23 | 60.58 | 1.16× | Through Double64 in both versions. |
| `acosh` | 1.5 to 64 | 70.25 | 60.46 | 1.16× | Through Double64 in both versions. |
| `atanh` | -0.5 to 0.5 | 61.90 | 58.50 | 1.06× | Through Double64 in both versions. |
| `atanh` | 0.5 to 0.99 | 88.18 | 70.58 | 1.25× | Through Double64 in both versions. |

## GPUDouble32 on the device against Double32 on the CPU

106 rows, the functions and domains of the Double32 tables above; 106 ran on the device. Two speedups per row: the 1.12.0 `Double32` CPU time divided by the `GPUDouble32` device time, and the 2.0 `Double32` CPU time divided by the same device time. Geometric means over the rows that ran: 2135× against 1.12.0 and 1174× against 2.0. All device results that were compared agree with the host's 2.0 `Double32` results to 2^-40 of the result. The integer quotient and remainder rows were measured again after the change to the division kernel recorded in `docs/newfixes.md`; the other rows are from the first device run. The cheapest rows, near 0.004 to 0.006 ns per element, are at the rate at which the device reads and writes the arrays, so their ratios measure memory traffic more than arithmetic.

### Arithmetic on two pairs

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `+` | 0.5 to 2 | 2.05 | 1.87 | 0.0043 | 478× | 436× |  |
| `+` | exact cancellation, y = -x | 2.05 | 1.99 | 0.0046 | 446× | 432× |  |
| `+` | near cancellation, y = -x(1 - δ) | 2.05 | 1.88 | 0.0048 | 428× | 391× |  |
| `+` | sum overflows | 6.61 | 2.40 | 0.0047 | 1406× | 511× |  |
| `+` | wide magnitudes, random signs | 2.05 | 1.87 | 0.0045 | 456× | 416× |  |
| `-` | 0.5 to 2 | 2.04 | 1.91 | 0.0046 | 443× | 415× |  |
| `-` | difference overflows | 6.69 | 2.49 | 0.0058 | 1154× | 429× |  |
| `-` | exact cancellation, y = x | 2.04 | 1.98 | 0.0059 | 346× | 335× |  |
| `-` | near cancellation, y = x(1 - δ) | 2.04 | 1.90 | 0.0059 | 345× | 322× |  |
| `-` | wide magnitudes, random signs | 2.04 | 1.90 | 0.0045 | 453× | 421× |  |
| `*` | 0.5 to 2 | 1.42 | 1.19 | 0.0059 | 241× | 202× |  |
| `*` | product overflows | 3.79 | 1.66 | 0.0059 | 643× | 281× |  |
| `*` | product underflows | 17.73 | 18.81 | 0.0045 | 3939× | 4180× |  |
| `*` | wide magnitudes, random signs | 1.45 | 1.23 | 0.0044 | 330× | 280× |  |
| `/` | 0.5 to 2 | 1.80 | 1.69 | 0.0050 | 359× | 339× |  |
| `/` | numerator above the scaling threshold | 1.79 | 2.06 | 0.0076 | 236× | 272× |  |
| `/` | numerator below the scaling threshold | 3.83 | 3.70 | 0.0062 | 618× | 596× |  |
| `/` | quotient overflows | 2.52 | 2.02 | 0.0074 | 341× | 273× |  |
| `/` | wide magnitudes, random signs | 1.80 | 1.70 | 0.0062 | 290× | 274× |  |

### Arithmetic on a pair and a word

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `+ word` | Double + 1.5 | 1.87 | 1.77 | 0.0063 | 297× | 281× |  |
| `- word` | Double - 1.5 | 1.87 | 1.82 | 0.0063 | 297× | 289× |  |
| `* word` | Double * 1.5 | 1.61 | 1.11 | 0.0063 | 256× | 176× |  |
| `/ word` | Double / 1.5 | 2.51 | 2.01 | 0.0063 | 398× | 320× |  |

### Reciprocal, roots and hypot

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `inv` | 0.1 to 20 | 3.36 | 2.90 | 0.0039 | 863× | 745× |  |
| `inv` | 1e-20 to 1e-3 | 3.37 | 2.90 | 0.0038 | 886× | 764× |  |
| `inv` | 1e3 to 1e20 | 3.37 | 2.92 | 0.0039 | 864× | 747× |  |
| `sqrt` | 0.1 to 2 | 1.06 | 1.16 | 0.0038 | 279× | 306× |  |
| `sqrt` | 1e-30 to 1e30 | 1.08 | 1.20 | 0.0040 | 271× | 299× |  |
| `cbrt` | 0.1 to 20 | 121.9 | 15.76 | 0.0067 | 18194× | 2352× |  |
| `cbrt` | 1e-30 to 1e30 | 121.9 | 15.77 | 0.0070 | 17418× | 2253× |  |
| `hypot` | 0.5 to 2 | 14.51 | 6.43 | 0.0077 | 1884× | 835× |  |
| `hypot` | wide, log-uniform | 34.83 | 11.36 | 0.0083 | 4196× | 1369× |  |

### Integer quotient and remainder

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `div` | wide magnitudes, random signs | 4.62 | 3.23 | 0.0258 | 179× | 125× | 0.46 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |
| `div` | x 0.5 to 20, y 0.5 to 2 | 3.65 | 1.10 | 0.0115 | 317× | 96.1× |  |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | 4.31 | 2.94 | 0.0162 | 266× | 181× |  |
| `fld` | wide magnitudes, random signs | 3.50 | 3.38 | 0.0300 | 117× | 113× | 0.32 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |
| `fld` | x 0.5 to 20, y 0.5 to 2 | 2.93 | 1.22 | 0.0119 | 246× | 102× |  |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | 3.23 | 3.05 | 0.0164 | 197× | 186× |  |
| `cld` | wide magnitudes, random signs | 3.59 | 3.35 | 0.0299 | 120× | 112× | 0.32 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |
| `cld` | x 0.5 to 20, y 0.5 to 2 | 2.93 | 1.25 | 0.0119 | 246× | 105× |  |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | 3.24 | 3.10 | 0.0167 | 194× | 185× |  |
| `rem` | wide magnitudes, random signs | 11.06 | 16.56 | 0.0413 | 268× | 401× | 0.88 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |
| `rem` | x 0.5 to 20, y 0.5 to 2 | 9.97 | 6.29 | 0.0096 | 1039× | 656× |  |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | 10.42 | 6.52 | 0.0269 | 387× | 242× | 0.26 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |
| `mod` | wide magnitudes, random signs | 9.94 | 25.83 | 0.0512 | 194× | 505× | 0.96 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |
| `mod` | x 0.5 to 20, y 0.5 to 2 | 8.28 | 6.70 | 0.0095 | 871× | 705× |  |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | 8.75 | 6.95 | 0.0274 | 319× | 254× | 0.16 ns per element before the kernel's sums were made branch-free and the bound on the quotient was lifted. |

### Exponential

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `exp` | -60 to 80 | 37.93 | 4.77 | 0.0076 | 4991× | 628× |  |
| `exp` | -87 to -65 | 37.84 | 22.11 | 0.0078 | 4851× | 2834× |  |
| `exp` | 81 to 88 | 37.95 | 21.75 | 0.0074 | 5128× | 2939× |  |
| `exp2` | -90 to 110 | 16.96 | 4.51 | 0.0048 | 3534× | 940× |  |
| `exp2` | 113 to 127 | 16.97 | 14.82 | 0.0049 | 3463× | 3024× |  |
| `exp10` | -3 to 3 | 19.57 | 16.36 | 0.0073 | 2681× | 2242× |  |
| `exp10` | -30 to 30 | 19.70 | 16.43 | 0.0073 | 2699× | 2250× |  |
| `expm1` | -0.5 to 0.5 | 109.4 | 6.59 | 0.0084 | 13023× | 785× |  |
| `expm1` | 1 to 20 | 45.22 | 32.42 | 0.0083 | 5449× | 3906× |  |

### Logarithm

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `log` | 0.15 to 0.85 | 34.86 | 6.28 | 0.0097 | 3594× | 647× |  |
| `log` | 0.9 to 1.1 | 32.08 | 26.02 | 0.0084 | 3818× | 3097× |  |
| `log` | 1.2 to 8 | 35.12 | 6.34 | 0.0097 | 3620× | 654× |  |
| `log` | 10 to 1e30 | 35.10 | 23.86 | 0.0098 | 3582× | 2435× |  |
| `log2` | 0.15 to 0.85 | 32.12 | 6.43 | 0.0106 | 3031× | 607× |  |
| `log2` | 0.9 to 1.1 | 30.28 | 25.97 | 0.0095 | 3188× | 2734× |  |
| `log2` | 1.2 to 8 | 32.23 | 6.46 | 0.0108 | 2984× | 598× |  |
| `log2` | 10 to 1e30 | 32.24 | 23.75 | 0.0108 | 2985× | 2199× |  |
| `log10` | 0.1 to 20 | 35.22 | 7.98 | 0.0111 | 3173× | 719× |  |
| `log10` | 1e-30 to 0.05 | 34.86 | 32.88 | 0.0103 | 3385× | 3192× |  |
| `log10` | 50 to 1e30 | 35.03 | 32.96 | 0.0102 | 3435× | 3231× |  |
| `log1p` | -0.06 to 0.06 | 27.95 | 6.55 | 0.0057 | 4903× | 1149× |  |
| `log1p` | 0.1 to 20 | 41.38 | 34.16 | 0.0102 | 4056× | 3349× |  |

### Circular

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `sin` | -4 to 4 | 69.71 | 7.31 | 0.0633 | 1101× | 116× |  |
| `sin` | 10 to 30 | 453.3 | 458.7 | 0.0341 | 13293× | 13452× |  |
| `sin` | 1e-6 to 1e-4 | 37.69 | 36.46 | 0.0076 | 4959× | 4797× |  |
| `sin` | 50 to 1000 | 457.9 | 463.2 | 0.0238 | 19239× | 19464× |  |
| `cos` | -4 to 4 | 69.96 | 7.30 | 0.0631 | 1109× | 116× |  |
| `cos` | 10 to 30 | 454.0 | 458.0 | 0.0341 | 13314× | 13432× |  |
| `cos` | 1e-6 to 1e-4 | 37.91 | 38.21 | 0.0078 | 4860× | 4899× |  |
| `cos` | 50 to 1000 | 459.4 | 463.6 | 0.0235 | 19549× | 19729× |  |
| `tan` | -0.5 to 0.5 | 63.98 | 6.30 | 0.0082 | 7803× | 768× |  |
| `tan` | 0.6 to 1.5 | 90.22 | 85.05 | 0.0674 | 1339× | 1262× |  |
| `sinpi` | -1 to 1 | 384.4 | 92.60 | 0.0089 | 43192× | 10404× |  |
| `sinpi` | 10 to 60 | 470.7 | 100.8 | 0.0093 | 50618× | 10834× |  |
| `cospi` | -1 to 1 | 386.2 | 91.98 | 0.0089 | 43394× | 10335× |  |
| `cospi` | 10 to 60 | 471.0 | 100.2 | 0.0094 | 50105× | 10655× |  |

### Inverse circular

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `asin` | -0.5 to 0.5 | 463.9 | 464.8 | 0.0112 | 41419× | 41502× |  |
| `asin` | 0.9 to 1 | 840.7 | 820.0 | 0.0114 | 73746× | 71931× |  |
| `acos` | -0.5 to 0.5 | 483.5 | 484.8 | 0.0121 | 39961× | 40069× |  |
| `acos` | 0.9 to 1 | 877.2 | 825.9 | 0.0112 | 78325× | 73737× |  |
| `atan` | -1 to 1 | 146.6 | 7.22 | 0.0131 | 11189× | 551× |  |
| `atan` | 1.5 to 10 | 132.9 | 79.00 | 0.0130 | 10224× | 6077× |  |
| `atan` | 1e-6 to 1e-3 | 123.0 | 6.32 | 0.0131 | 9391× | 482× |  |
| `atan(y, x)` | -5 to 5 | 407.8 | 408.3 | 0.0158 | 25807× | 25843× |  |
| `atan(y, x)` | 0.5 to 2 | 396.1 | 396.5 | 0.0151 | 26233× | 26259× |  |

### Hyperbolic

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `sinh` | -1 to 1 | 103.4 | 6.54 | 0.0207 | 4997× | 316× |  |
| `sinh` | 1.5 to 10 | 58.95 | 53.47 | 0.0155 | 3803× | 3449× |  |
| `sinh` | 20 to 80 | 46.23 | 40.67 | 0.0119 | 3885× | 3418× |  |
| `cosh` | -1 to 1 | 61.55 | 4.25 | 0.0179 | 3438× | 238× |  |
| `cosh` | 1.5 to 10 | 58.74 | 48.54 | 0.0138 | 4257× | 3517× |  |
| `cosh` | 20 to 80 | 46.08 | 35.06 | 0.0092 | 5008× | 3811× |  |
| `tanh` | -1 to 1 | 84.36 | 6.11 | 0.0167 | 5052× | 366× |  |
| `tanh` | 1.5 to 10 | 68.86 | 49.32 | 0.0126 | 5465× | 3914× |  |

### Inverse hyperbolic

| Function | Domain | 1.12.0 Double32, CPU (ns) | 2.0 Double32, CPU (ns) | 2.0 GPUDouble32, device (ns per element) | Speedup over 1.12.0 Double32 | Speedup over 2.0 Double32 | Notes |
|:--|:--|--:|--:|--:|--:|--:|:--|
| `asinh` | -5 to 5 | 83.47 | 64.29 | 0.0160 | 5217× | 4018× |  |
| `asinh` | 1e10 to 1e30 | 57.99 | 43.26 | 0.0131 | 4427× | 3302× |  |
| `acosh` | 1.0001 to 1.5 | 70.23 | 60.58 | 0.0144 | 4877× | 4207× |  |
| `acosh` | 1.5 to 64 | 70.25 | 60.46 | 0.0134 | 5242× | 4512× |  |
| `atanh` | -0.5 to 0.5 | 61.90 | 58.50 | 0.0146 | 4239× | 4007× |  |
| `atanh` | 0.5 to 0.99 | 88.18 | 70.58 | 0.0126 | 6999× | 5602× |  |
