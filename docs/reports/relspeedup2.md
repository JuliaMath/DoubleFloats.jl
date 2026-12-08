# Relative speedup of the CPU math functions and arithmetic, 2.0 over 1.12.0

Speedup is the 1.12.0 time divided by the 2.0 time. Above 1 means the 2.0 source is faster. All timings are from Julia 1.12.7 only. The report has three parts: the elementary and root functions, the four arithmetic operations (`+ - * /`), and the integer-valued division family (`div rem fld cld mod`).

## Setup

- A: registered DoubleFloats 1.12.0. B: this working tree (branch `upstream`, version 2.0.0-DEV, with uncommitted changes in `src/`, including the sin/cos, narrowing and `inv` changes described in `docs/relbench2.md`).
- Julia 1.12.7 for the driver and for every worker process. Julia reports the CPU as `alderlake`. The run was pinned to one core with `taskset -c 2`.
- Harness: [benchmark/studies/relspeedup.jl](../../benchmark/studies/relspeedup.jl). Run it as `taskset -c 2 julia +1.12 benchmark/studies/relspeedup.jl 1.12.0 path:. 3`. The exactness check in [benchmark/studies/divrem_exactness.jl](../../benchmark/studies/divrem_exactness.jl) was run separately against both versions.
- Each entry fills a 1024-element destination with `f(x)` or `f(x, y)` from stored inputs that are identical in both versions. The time is the minimum of 300 samples of 4 passes, then the minimum over 3 alternating rounds, in nanoseconds per call.
- Inputs are normalized pairs: a head drawn from the domain, plus a low word of up to a quarter ulp of the head. Domains marked log-uniform draw magnitudes log-uniformly. Operations with a word operand use the constant 1.5.
- 237 entries: 131 for Double64 and 106 for Double32. Raw data is in [relspeedup2.tsv](relspeedup2.tsv).
- Reproducibility: the math-function entries were also timed in an earlier complete run with the same harness. No ratio differs between the two runs by more than 2.4%.

## Fast-path domains

The "Fast path" column says where the domain lies relative to the input-dependent fast paths in the 2.0 source.

- `in`: inside a 2.0 route or kernel specific to that input range. `out`: outside it, so 2.0 takes its general or total route for that input. `mixed`: only some inputs of the domain take the fast route. `any`: the function has no input-dependent fast path for that type, or both versions share the algorithm.
- Double64 math ranges (from `src/elementary/`): `exp` −670 to 709.78; `log`, `log2` 2^−500 to 2^500; `log1p` |x| ≤ 0.125; `expm1` |x| ≤ 1; `sin`, `cos` Taylor kernel |x| ≤ π/32 and circle reduction below 6.28125, with a Float128 or MPFR route beyond; `tan` |x| ≤ 0.5 and the circle route below 6.28125; `atan` |x| ≤ 1.1e−16 and |x| ≤ 1; `sinh`, `cosh`, `tanh` central |x| ≤ 1 and the exponential routes beyond.
- Double32 math ranges (from `_double32_range` and `_machine_range`): `exp` −64 to 80; `exp2` −96 to 112; `log`, `log2` 0.125 to 0.875 and 1.125 to 8; `log10` 0.0625 to 32; `log1p` 2^−40 to 0.0625; `expm1`, `tan` 2^−40 to 0.5; `atan`, `sinh`, `cosh`, `tanh` 2^−40 to 1; `sin`, `cos` 2^−10 to 4; `inv` 0.0625 to 32. Double32 `asin`, `acos`, `asinh`, `acosh` and `atanh` go through Double64 in both versions, and Double32 `exp10` has no route, so these are `any`.
- Arithmetic (`src/arith/totals.jl`, `operators.jl`): `+ - * /` run a bare kernel and take the total form, through an out-of-line call, unless the result is finite and nonzero. Division also takes the total form when the numerator is below `_small` (about 1.3e−292 for Double64, 7.9e−31 for Double32) or at or above `_big` (floatmax/8). Entries named for overflow, underflow, exact cancellation or a numerator beyond those thresholds are `out`.
- Double64 `div`, `rem`, `fld`, `cld`, `mod` (`src/contract/divrem.jl`): the quotient and remainder are exact. When all four words of both operands lie within 126 bits of one another the division runs in a 128-bit unsigned integer (`in`). Otherwise it runs in `BigInt` (`out`). I measured the compact fraction directly: x in 0.5 to 20 with y in 0.5 to 2 was compact for 512 of 512 pairs, x in 1e3 to 1e6 with y in 0.5 to 2 for 222 of 512 (`mixed`), and x in 1e6 to 1e12, x in 1e15 to 1e18 and y below 1e−10 for none. Double32 always divides in a fixed-width 32-bit limb integer (`any`). 1.12.0 truncates or floors the rounded quotient `x / y` for all of these.

## Summary

### Elementary and root functions

| Type | Fast path | Entries | Geometric mean | Smallest | Largest | Entries below 0.95× |
|:--|:--:|--:|--:|--:|--:|--:|
| Double64 | in | 42 | 1.66× | 0.91× | 47.47× | 4 |
| Double64 | out | 11 | 1.15× | 0.97× | 1.74× | 0 |
| Double64 | any | 20 | 1.78× | 0.83× | 8.25× | 2 |
| Double32 | in | 18 | 7.50× | 1.06× | 19.87× | 0 |
| Double32 | out | 26 | 0.99× | 0.79× | 1.61× | 10 |
| Double32 | any | 24 | 1.57× | 0.90× | 7.73× | 4 |

Inside the fast-path domains the largest gains are:

- **Double64:** `atan` below 1.1e−16 (47×), `log1p` for tiny arguments (12×), `cbrt` (7 to 8×), `sinpi`/`cospi` (4 to 5×), `sinh` at |x| ≤ 1 (3.9×) and `expm1` for |x| ≤ 0.3 (3.4×).
- **Double32:** `atan` (19 to 20×), `expm1` (16×), `sinh` and `cosh` at |x| ≤ 1 (14 to 15×), `tanh` (13×), `tan` (9.7×), `sin` and `cos` (9×), `exp` (7.5×) and `cbrt` (7.7×).
- **Unchanged:** `asin`, `acos`, `atan(y, x)` and Double64 `sqrt`. `asin` and `acos` are the slowest functions in both versions.

### Arithmetic

| Type | Fast path | Entries | Geometric mean | Smallest | Largest | Entries below 0.95× |
|:--|:--:|--:|--:|--:|--:|--:|
| Double64 | in | 14 | 0.81× | 0.34× | 1.06× | 8 |
| Double64 | out | 9 | 0.49× | 0.13× | 1.11× | 7 |
| Double32 | in | 14 | 0.90× | 0.75× | 1.00× | 7 |
| Double32 | out | 9 | 0.49× | 0.14× | 1.17× | 7 |

- **Same speed as 1.12.0 where the kernel runs:** `+` and `-` (0.97 to 1.06×).
- **Slower where the kernel runs:** Double64 `*` (0.69 to 0.70×, Double32 0.89×), `/` (0.75 to 0.76×, both types), and the word forms `+ word` and `- word` (0.82 to 0.86×), `/ word` (0.65 to 0.75×) and Double64 `* word` (0.34×; Double32 `* word` is level with 1.12.0).
- **Much slower on inputs that take the total form:** exact cancellation (`x - x`, `x + (-x)`) runs at 0.31 to 0.34×, which by the source is because the zero result fails the finite-and-nonzero test and takes the out-of-line call. Product underflow runs at 0.13× (Double64) and 0.58× (Double32), and division with a numerator below the scaling threshold at 0.65× (Double64) and 0.14× (Double32). Division with a numerator above the threshold runs at 0.27 to 0.31×.
- **Overflow:** sums and differences that overflow are faster than in 1.12.0 (1.07 to 1.17×), and products and quotients that overflow are slower (0.84× and 0.94× for `*`, 0.64× and 0.45× for `/`).

### Integer-valued division: div, rem, fld, cld, mod

| Type | Fast path | Entries | Geometric mean | Smallest | Largest | Entries below 0.95× |
|:--|:--:|--:|--:|--:|--:|--:|
| Double64 | in | 10 | 0.13× | 0.07× | 0.36× | 10 |
| Double64 | out | 20 | 0.005× | 0.003× | 0.01× | 20 |
| Double64 | mixed | 5 | 0.01× | 0.006× | 0.03× | 5 |
| Double32 | any | 15 | 0.05× | 0.02× | 0.17× | 15 |

- **Cost of exactness:** in 2.0 the quotient and remainder are exact, and in 1.12.0 they are not (see the next table). The price is 3 to 14 times the time inside the compact Double64 domain (47 to 51 ns against 3.4 to 17 ns), and 70 to 400 times in the `BigInt` domain, where a call takes 1.2 to 1.6 μs against 3.4 to 17.7 ns.
- **Cost by operation:** in 2.0 all five cost about the same for a given domain, because one exact division yields both quotient and remainder. In 1.12.0 they differ: `fld` and `cld` take 3.4 ns, `div` 5.5 ns, `mod` 9.7 ns and `rem` 17 ns in the compact domain, so `rem` loses the least (0.36×) and `fld`/`cld` the most (0.07×).
- **Double32:** 2.0 takes 60 ns for operands in 0.5 to 20 and about 140 ns for larger or wider operands, where 1.12.0 takes 3 to 11 ns.

#### What the exactness buys

`benchmark/studies/divrem_exactness.jl` compares `rem` and `div` with a 600-bit reference on 2000 random pairs per row. The largest remainder error is given relative to |y|. A 2.0 error near 5e−33 (Double64) or 1.6e−15 (Double32) is the rounding of the exact remainder to a pair, which is the best a pair can do.

| Type | x range | y range | 1.12.0 largest `rem` error | 2.0 largest `rem` error | 1.12.0 `div` wrong | 2.0 `div` wrong |
|:--|:--|:--|--:|--:|--:|--:|
| Double64 | 0.5 to 20 | 0.5 to 2 | 3.4e−31 | 5.5e−33 | 0 | 0 |
| Double64 | 1e3 to 1e6 | 0.5 to 2 | 1.3e−26 | 5.9e−33 | 0 | 0 |
| Double64 | 1e15 to 1e18 | 0.5 to 2 | 1.0 | 5.5e−33 | 81 | 0 |
| Double32 | 0.5 to 20 | 0.5 to 2 | 5.9e−14 | 1.6e−15 | 0 | 0 |
| Double32 | 1e3 to 1e6 | 0.5 to 2 | 5.4e−9 | 1.6e−15 | 0 | 0 |

At x near 1e15 to 1e18 the 1.12.0 remainder is wrong by up to a whole divisor, and its integer quotient is wrong for 81 of 2000 pairs.

## Entries below 0.95× in the math functions

- Double32 `inv`, 1e3 to 1e20: 0.79×
- Double32 `log10`, 1e-30 to 0.05: 0.80×
- Double32 `log10`, 50 to 1e30: 0.80×
- Double32 `inv`, 1e-20 to 1e-3: 0.81×
- Double32 `exp`, -87 to -65: 0.82×
- Double32 `cos`, 1e-6 to 1e-4: 0.83×
- Double64 `inv`, 1e-200 to 1e200: 0.83×
- Double64 `inv`, 0.1 to 2: 0.84×
- Double32 `sin`, 1e-6 to 1e-4: 0.84×
- Double32 `log2`, 0.9 to 1.1: 0.87×
- Double32 `tan`, 0.6 to 1.5: 0.89×
- Double32 `sqrt`, 0.1 to 2: 0.90×
- Double32 `sqrt`, 1e-30 to 1e30: 0.91×
- Double32 `asinh`, -5 to 5: 0.91×
- Double64 `tan`, 0.6 to 1.5: 0.91×
- Double32 `hypot`, wide, log-uniform: 0.92×
- Double64 `asinh`, -64 to 64: 0.93×
- Double32 `log`, 0.9 to 1.1: 0.94×
- Double64 `asinh`, -5 to 5: 0.94×
- Double64 `tan`, -6.2 to 6.2: 0.95×

- Double64 and Double32 `asinh` use the same algorithm as 1.12.0. The loss is in the guarded arithmetic helpers (the `/` and `sqrt` calls inside it), as in `docs/relbench2.md`.
- Double64 `inv` and Double32 `inv` outside 0.0625 to 32 lose about 0.7 ns per call (3.5 to 4.2 ns). Double32 `sqrt` loses 0.1 ns of 1.1 ns, which is near the timer's resolution.
- Double32 `sin` and `cos` below 2^−10, `exp` below −64, `log10` outside 0.0625 to 32, and `log2` near 1 lose 14 to 20%. These inputs fail the fast-path admission test and take the Double64 route, and I did not profile which step costs the 0.8 to 0.9 ratio. Double32 `sin` and `cos` for 10 to 1000 are level with 1.12.0.

## Math functions: Double64

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|
| `acos` | -0.5 to 0.5 | in | 486.9 | 487.6 | 1.00× |
| `acos` | 0.9 to 1 | in | 877.6 | 827.7 | 1.06× |
| `acosh` | 1.0001 to 1.5 | in | 64.9 | 51.5 | 1.26× |
| `acosh` | 1.5 to 64 | in | 64.9 | 51.6 | 1.26× |
| `acosh` | 1e17 to 1e300 | in | 38.7 | 30.3 | 1.27× |
| `asin` | -0.5 to 0.5 | in | 466.5 | 467.0 | 1.00× |
| `asin` | 0.9 to 1 | in | 844.7 | 823.0 | 1.03× |
| `asinh` | -5 to 5 | in | 74.9 | 79.8 | 0.94× |
| `asinh` | -64 to 64 | in | 75.1 | 81.1 | 0.93× |
| `asinh` | 1e17 to 1e300 | in | 38.8 | 34.6 | 1.12× |
| `atan` | -1 to 1 | in | 145.0 | 51.4 | 2.82× |
| `atan` | 1 to 1e6 | in | 114.6 | 64.8 | 1.77× |
| `atan` | 1e-300 to 1e-17 | in | 192.8 | 4.1 | 47.47× |
| `atan(y, x)` | -5 to 5 | any | 414.4 | 413.7 | 1.00× |
| `atan(y, x)` | 0.5 to 2 | any | 402.4 | 401.6 | 1.00× |
| `atanh` | -0.5 to 0.5 | in | 55.0 | 45.3 | 1.21× |
| `atanh` | 0.5 to 0.99 | in | 83.9 | 59.8 | 1.40× |
| `atanh` | 0.999999 to 1 | in | 83.9 | 59.8 | 1.40× |
| `cbrt` | 0.1 to 20 | any | 117.2 | 16.6 | 7.05× |
| `cbrt` | 1e-200 to 1e200 | any | 137.1 | 16.6 | 8.25× |
| `cos` | -0.09 to 0.09 | in | 33.8 | 33.8 | 1.00× |
| `cos` | -6.2 to 6.2 | in | 65.4 | 63.8 | 1.02× |
| `cos` | 10 to 100 | out | 459.0 | 471.4 | 0.97× |
| `cosh` | -1 to 1 | in | 54.7 | 24.0 | 2.28× |
| `cosh` | -5 to 5 | in | 54.7 | 31.3 | 1.75× |
| `cosh` | 40 to 700 | in | 33.2 | 17.7 | 1.87× |
| `cosh` | 709 to 710 | out | 551.6 | 551.8 | 1.00× |
| `cospi` | -1 to 1 | any | 388.6 | 90.0 | 4.32× |
| `cospi` | 10 to 60 | any | 473.7 | 99.0 | 4.79× |
| `exp` | -5 to 5 | in | 31.7 | 15.9 | 1.99× |
| `exp` | -600 to 600 | in | 31.7 | 15.9 | 1.99× |
| `exp` | -740 to -680 | out | 81.4 | 53.1 | 1.53× |
| `exp10` | -3 to 3 | any | 31.7 | 27.1 | 1.17× |
| `exp10` | -300 to 300 | any | 32.4 | 27.9 | 1.16× |
| `exp2` | -5 to 5 | any | 28.9 | 15.8 | 1.83× |
| `exp2` | -900 to 900 | any | 28.9 | 15.8 | 1.83× |
| `expm1` | -0.3 to 0.3 | in | 98.6 | 29.4 | 3.35× |
| `expm1` | -1 to 1 | in | 70.2 | 33.7 | 2.08× |
| `expm1` | 1.5 to 20 | out | 38.4 | 22.0 | 1.74× |
| `hypot` | 0.5 to 2 | any | 16.3 | 15.4 | 1.06× |
| `hypot` | wide, log-uniform | any | 21.5 | 21.7 | 0.99× |
| `inv` | 0.1 to 2 | any | 3.6 | 4.2 | 0.84× |
| `inv` | 1e-200 to 1e200 | any | 3.6 | 4.3 | 0.83× |
| `log` | 0.1 to 20 | in | 28.4 | 18.0 | 1.58× |
| `log` | 1e-100 to 1e100 | in | 29.1 | 18.0 | 1.61× |
| `log` | 1e-300 to 1e-160 | out | 31.3 | 29.0 | 1.08× |
| `log` | 1e160 to 1e300 | out | 28.2 | 26.5 | 1.06× |
| `log10` | 0.1 to 20 | any | 28.4 | 26.6 | 1.07× |
| `log10` | 1e-100 to 1e100 | any | 29.1 | 26.7 | 1.09× |
| `log1p` | -0.1 to 0.1 | in | 27.1 | 21.7 | 1.25× |
| `log1p` | 0.2 to 20 | out | 35.0 | 22.8 | 1.53× |
| `log1p` | 1e-300 to 1e-5 | in | 56.3 | 4.7 | 11.86× |
| `log2` | 0.1 to 20 | in | 26.6 | 17.9 | 1.49× |
| `log2` | 1e-100 to 1e100 | in | 27.2 | 17.8 | 1.53× |
| `log2` | 1e-300 to 1e-160 | out | 29.5 | 27.6 | 1.07× |
| `sin` | -0.09 to 0.09 | in | 32.7 | 31.9 | 1.02× |
| `sin` | -6.2 to 6.2 | in | 65.6 | 63.3 | 1.04× |
| `sin` | 10 to 100 | out | 459.5 | 471.4 | 0.97× |
| `sinh` | -1 to 1 | in | 97.4 | 25.0 | 3.89× |
| `sinh` | -5 to 5 | in | 63.9 | 35.3 | 1.81× |
| `sinh` | 40 to 700 | in | 33.5 | 21.5 | 1.56× |
| `sinh` | 709 to 710 | out | 551.6 | 552.3 | 1.00× |
| `sinpi` | -1 to 1 | any | 387.6 | 89.1 | 4.35× |
| `sinpi` | 10 to 60 | any | 474.3 | 98.5 | 4.82× |
| `sqrt` | 0.1 to 2 | any | 1.8 | 1.8 | 1.00× |
| `sqrt` | 1e-200 to 1e200 | any | 1.8 | 1.8 | 1.00× |
| `tan` | -0.5 to 0.5 | in | 59.3 | 32.8 | 1.81× |
| `tan` | -6.2 to 6.2 | in | 103.0 | 108.7 | 0.95× |
| `tan` | 0.6 to 1.5 | in | 85.1 | 93.3 | 0.91× |
| `tan` | 10 to 100 | out | 512.7 | 525.3 | 0.98× |
| `tanh` | -1 to 1 | in | 75.8 | 32.6 | 2.32× |
| `tanh` | 1 to 3 | in | 60.0 | 45.5 | 1.32× |
| `tanh` | 3 to 20 | in | 60.0 | 46.2 | 1.30× |

## Math functions: Double32

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|
| `acos` | -0.5 to 0.5 | any | 483.9 | 484.5 | 1.00× |
| `acos` | 0.9 to 1 | any | 876.5 | 825.8 | 1.06× |
| `acosh` | 1.0001 to 1.5 | any | 70.2 | 68.3 | 1.03× |
| `acosh` | 1.5 to 64 | any | 70.3 | 68.2 | 1.03× |
| `asin` | -0.5 to 0.5 | any | 463.4 | 464.7 | 1.00× |
| `asin` | 0.9 to 1 | any | 840.5 | 821.2 | 1.02× |
| `asinh` | -5 to 5 | any | 83.4 | 91.5 | 0.91× |
| `asinh` | 1e10 to 1e30 | any | 58.0 | 60.4 | 0.96× |
| `atan` | -1 to 1 | in | 146.1 | 7.4 | 19.87× |
| `atan` | 1.5 to 10 | out | 132.9 | 82.5 | 1.61× |
| `atan` | 1e-6 to 1e-3 | in | 123.1 | 6.5 | 19.05× |
| `atan(y, x)` | -5 to 5 | any | 407.4 | 406.4 | 1.00× |
| `atan(y, x)` | 0.5 to 2 | any | 395.9 | 395.5 | 1.00× |
| `atanh` | -0.5 to 0.5 | any | 61.8 | 63.6 | 0.97× |
| `atanh` | 0.5 to 0.99 | any | 88.1 | 76.5 | 1.15× |
| `cbrt` | 0.1 to 20 | any | 121.9 | 15.8 | 7.73× |
| `cbrt` | 1e-30 to 1e30 | any | 121.9 | 15.8 | 7.73× |
| `cos` | -4 to 4 | in | 70.1 | 7.6 | 9.20× |
| `cos` | 10 to 30 | out | 452.9 | 458.4 | 0.99× |
| `cos` | 1e-6 to 1e-4 | out | 37.9 | 45.8 | 0.83× |
| `cos` | 50 to 1000 | out | 459.0 | 463.9 | 0.99× |
| `cosh` | -1 to 1 | in | 61.6 | 4.3 | 14.23× |
| `cosh` | 1.5 to 10 | out | 58.7 | 55.5 | 1.06× |
| `cosh` | 20 to 80 | out | 46.0 | 38.9 | 1.18× |
| `cospi` | -1 to 1 | any | 386.6 | 97.4 | 3.97× |
| `cospi` | 10 to 60 | any | 470.5 | 105.5 | 4.46× |
| `exp` | -60 to 80 | in | 37.9 | 5.1 | 7.48× |
| `exp` | -87 to -65 | out | 37.9 | 46.1 | 0.82× |
| `exp` | 81 to 88 | out | 37.9 | 31.0 | 1.22× |
| `exp10` | -3 to 3 | any | 19.6 | 16.4 | 1.20× |
| `exp10` | -30 to 30 | any | 19.7 | 16.4 | 1.20× |
| `exp2` | -90 to 110 | in | 17.0 | 4.5 | 3.76× |
| `exp2` | 113 to 127 | out | 17.0 | 14.8 | 1.15× |
| `expm1` | -0.5 to 0.5 | in | 109.4 | 6.7 | 16.27× |
| `expm1` | 1 to 20 | out | 45.2 | 39.0 | 1.16× |
| `hypot` | 0.5 to 2 | any | 14.5 | 6.4 | 2.28× |
| `hypot` | wide, log-uniform | any | 34.8 | 38.0 | 0.92× |
| `inv` | 0.1 to 20 | in | 3.4 | 3.2 | 1.06× |
| `inv` | 1e-20 to 1e-3 | out | 3.4 | 4.2 | 0.81× |
| `inv` | 1e3 to 1e20 | out | 3.4 | 4.2 | 0.79× |
| `log` | 0.15 to 0.85 | in | 34.9 | 6.5 | 5.38× |
| `log` | 0.9 to 1.1 | out | 32.3 | 34.5 | 0.94× |
| `log` | 1.2 to 8 | in | 35.0 | 6.4 | 5.52× |
| `log` | 10 to 1e30 | out | 35.0 | 31.7 | 1.10× |
| `log10` | 0.1 to 20 | in | 35.2 | 8.2 | 4.32× |
| `log10` | 1e-30 to 0.05 | out | 34.9 | 43.5 | 0.80× |
| `log10` | 50 to 1e30 | out | 35.0 | 43.7 | 0.80× |
| `log1p` | -0.06 to 0.06 | in | 28.0 | 6.7 | 4.17× |
| `log1p` | 0.1 to 20 | out | 41.4 | 42.1 | 0.98× |
| `log2` | 0.15 to 0.85 | in | 32.1 | 6.7 | 4.82× |
| `log2` | 0.9 to 1.1 | out | 30.3 | 34.8 | 0.87× |
| `log2` | 1.2 to 8 | in | 32.2 | 6.4 | 5.01× |
| `log2` | 10 to 1e30 | out | 32.2 | 31.8 | 1.01× |
| `sin` | -4 to 4 | in | 70.0 | 7.6 | 9.19× |
| `sin` | 10 to 30 | out | 453.1 | 458.5 | 0.99× |
| `sin` | 1e-6 to 1e-4 | out | 37.7 | 44.8 | 0.84× |
| `sin` | 50 to 1000 | out | 458.0 | 463.3 | 0.99× |
| `sinh` | -1 to 1 | in | 103.3 | 6.8 | 15.28× |
| `sinh` | 1.5 to 10 | out | 59.0 | 60.7 | 0.97× |
| `sinh` | 20 to 80 | out | 46.1 | 45.5 | 1.01× |
| `sinpi` | -1 to 1 | any | 384.2 | 97.6 | 3.94× |
| `sinpi` | 10 to 60 | any | 471.0 | 106.3 | 4.43× |
| `sqrt` | 0.1 to 2 | any | 1.1 | 1.2 | 0.90× |
| `sqrt` | 1e-30 to 1e30 | any | 1.1 | 1.2 | 0.91× |
| `tan` | -0.5 to 0.5 | in | 63.9 | 6.6 | 9.70× |
| `tan` | 0.6 to 1.5 | out | 89.5 | 100.5 | 0.89× |
| `tanh` | -1 to 1 | in | 84.4 | 6.3 | 13.38× |
| `tanh` | 1.5 to 10 | out | 68.8 | 57.5 | 1.20× |

## Arithmetic: Double64

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|
| `*` | 0.5 to 2 | in | 1.6 | 2.3 | 0.69× |
| `*` | product overflows | out | 6.5 | 7.8 | 0.84× |
| `*` | product underflows | out | 1.6 | 12.0 | 0.13× |
| `*` | wide magnitudes, random signs | in | 1.6 | 2.3 | 0.70× |
| `* word` | Double * 1.5 | in | 1.5 | 4.4 | 0.34× |
| `+` | 0.5 to 2 | in | 2.2 | 2.1 | 1.06× |
| `+` | exact cancellation, y = -x | out | 2.2 | 7.0 | 0.32× |
| `+` | near cancellation, y = -x(1 - δ) | in | 2.2 | 2.1 | 1.05× |
| `+` | sum overflows | out | 7.8 | 7.1 | 1.11× |
| `+` | wide magnitudes, random signs | in | 2.2 | 2.1 | 1.06× |
| `+ word` | Double + 1.5 | in | 1.9 | 2.3 | 0.82× |
| `-` | 0.5 to 2 | in | 2.2 | 2.2 | 1.03× |
| `-` | difference overflows | out | 7.8 | 7.3 | 1.07× |
| `-` | exact cancellation, y = x | out | 2.2 | 7.1 | 0.31× |
| `-` | near cancellation, y = x(1 - δ) | in | 2.2 | 2.2 | 1.02× |
| `-` | wide magnitudes, random signs | in | 2.2 | 2.2 | 1.03× |
| `- word` | Double - 1.5 | in | 1.9 | 2.3 | 0.82× |
| `/` | 0.5 to 2 | in | 2.0 | 2.6 | 0.76× |
| `/` | numerator above the scaling threshold | out | 2.0 | 7.3 | 0.27× |
| `/` | numerator below the scaling threshold | out | 9.5 | 14.7 | 0.65× |
| `/` | quotient overflows | out | 6.3 | 9.8 | 0.64× |
| `/` | wide magnitudes, random signs | in | 2.0 | 2.6 | 0.76× |
| `/ word` | Double / 1.5 | in | 2.1 | 3.2 | 0.65× |

## Arithmetic: Double32

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|
| `*` | 0.5 to 2 | in | 1.4 | 1.6 | 0.89× |
| `*` | product overflows | out | 4.0 | 4.2 | 0.94× |
| `*` | product underflows | out | 17.7 | 30.8 | 0.58× |
| `*` | wide magnitudes, random signs | in | 1.4 | 1.6 | 0.89× |
| `* word` | Double * 1.5 | in | 1.6 | 1.6 | 1.00× |
| `+` | 0.5 to 2 | in | 2.1 | 2.1 | 0.97× |
| `+` | exact cancellation, y = -x | out | 2.0 | 6.0 | 0.34× |
| `+` | near cancellation, y = -x(1 - δ) | in | 2.0 | 2.1 | 0.98× |
| `+` | sum overflows | out | 6.7 | 5.7 | 1.17× |
| `+` | wide magnitudes, random signs | in | 2.0 | 2.1 | 0.98× |
| `+ word` | Double + 1.5 | in | 1.9 | 2.2 | 0.86× |
| `-` | 0.5 to 2 | in | 2.0 | 2.1 | 0.98× |
| `-` | difference overflows | out | 6.7 | 6.0 | 1.12× |
| `-` | exact cancellation, y = x | out | 2.0 | 6.0 | 0.34× |
| `-` | near cancellation, y = x(1 - δ) | in | 2.0 | 2.1 | 0.98× |
| `-` | wide magnitudes, random signs | in | 2.0 | 2.1 | 0.98× |
| `- word` | Double - 1.5 | in | 1.9 | 2.2 | 0.86× |
| `/` | 0.5 to 2 | in | 1.8 | 2.4 | 0.75× |
| `/` | numerator above the scaling threshold | out | 1.8 | 5.7 | 0.31× |
| `/` | numerator below the scaling threshold | out | 3.8 | 27.6 | 0.14× |
| `/` | quotient overflows | out | 2.6 | 5.9 | 0.45× |
| `/` | wide magnitudes, random signs | in | 1.8 | 2.4 | 0.75× |
| `/ word` | Double / 1.5 | in | 2.5 | 3.3 | 0.75× |

## div, rem, fld, cld, mod: Double64

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|
| `cld` | wide magnitudes, random signs | out | 5.2 | 1576.3 | 0.003× |
| `cld` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 4.6 | 1553.4 | 0.003× |
| `cld` | x 0.5 to 20, y 0.5 to 2 | in | 3.4 | 49.9 | 0.07× |
| `cld` | x 0.5 to 20, y 0.5 to 2, random signs | in | 3.4 | 50.8 | 0.07× |
| `cld` | x 1e15 to 1e18, y 0.5 to 2 | out | 5.2 | 1386.5 | 0.004× |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 3.4 | 529.2 | 0.006× |
| `cld` | x 1e6 to 1e12, y 1e-3 to 1 | out | 3.5 | 1312.0 | 0.003× |
| `div` | wide magnitudes, random signs | out | 5.9 | 1519.2 | 0.004× |
| `div` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 6.2 | 1458.2 | 0.004× |
| `div` | x 0.5 to 20, y 0.5 to 2 | in | 5.5 | 47.2 | 0.12× |
| `div` | x 0.5 to 20, y 0.5 to 2, random signs | in | 5.9 | 47.8 | 0.12× |
| `div` | x 1e15 to 1e18, y 0.5 to 2 | out | 6.4 | 1283.4 | 0.005× |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 5.5 | 487.7 | 0.01× |
| `div` | x 1e6 to 1e12, y 1e-3 to 1 | out | 5.5 | 1214.2 | 0.005× |
| `fld` | wide magnitudes, random signs | out | 5.3 | 1577.3 | 0.003× |
| `fld` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 4.2 | 1455.9 | 0.003× |
| `fld` | x 0.5 to 20, y 0.5 to 2 | in | 3.4 | 48.3 | 0.07× |
| `fld` | x 0.5 to 20, y 0.5 to 2, random signs | in | 3.4 | 48.1 | 0.07× |
| `fld` | x 1e15 to 1e18, y 0.5 to 2 | out | 5.2 | 1285.9 | 0.004× |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 3.4 | 490.6 | 0.007× |
| `fld` | x 1e6 to 1e12, y 1e-3 to 1 | out | 3.4 | 1213.7 | 0.003× |
| `mod` | wide magnitudes, random signs | out | 11.9 | 1583.9 | 0.007× |
| `mod` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 11.6 | 1456.7 | 0.008× |
| `mod` | x 0.5 to 20, y 0.5 to 2 | in | 9.7 | 48.4 | 0.20× |
| `mod` | x 0.5 to 20, y 0.5 to 2, random signs | in | 9.7 | 48.9 | 0.20× |
| `mod` | x 1e15 to 1e18, y 0.5 to 2 | out | 12.6 | 1285.2 | 0.010× |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 9.7 | 489.7 | 0.02× |
| `mod` | x 1e6 to 1e12, y 1e-3 to 1 | out | 9.8 | 1218.6 | 0.008× |
| `rem` | wide magnitudes, random signs | out | 17.4 | 1515.6 | 0.01× |
| `rem` | x 0.5 to 2, y 1e-20 to 1e-10 | out | 17.5 | 1466.9 | 0.01× |
| `rem` | x 0.5 to 20, y 0.5 to 2 | in | 17.0 | 47.1 | 0.36× |
| `rem` | x 0.5 to 20, y 0.5 to 2, random signs | in | 17.3 | 47.6 | 0.36× |
| `rem` | x 1e15 to 1e18, y 0.5 to 2 | out | 17.7 | 1280.8 | 0.01× |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | mixed | 17.0 | 490.6 | 0.03× |
| `rem` | x 1e6 to 1e12, y 1e-3 to 1 | out | 17.1 | 1213.2 | 0.01× |

## div, rem, fld, cld, mod: Double32

| Function | Domain | Fast path | 1.12.0 (ns) | 2.0 (ns) | Speedup |
|:--|:--|:--:|--:|--:|--:|
| `cld` | wide magnitudes, random signs | any | 3.7 | 141.2 | 0.03× |
| `cld` | x 0.5 to 20, y 0.5 to 2 | any | 2.9 | 60.8 | 0.05× |
| `cld` | x 1e3 to 1e6, y 0.5 to 2 | any | 3.2 | 143.8 | 0.02× |
| `div` | wide magnitudes, random signs | any | 4.9 | 140.6 | 0.03× |
| `div` | x 0.5 to 20, y 0.5 to 2 | any | 3.6 | 59.2 | 0.06× |
| `div` | x 1e3 to 1e6, y 0.5 to 2 | any | 4.3 | 137.7 | 0.03× |
| `fld` | wide magnitudes, random signs | any | 3.8 | 145.7 | 0.03× |
| `fld` | x 0.5 to 20, y 0.5 to 2 | any | 2.9 | 63.0 | 0.05× |
| `fld` | x 1e3 to 1e6, y 0.5 to 2 | any | 3.2 | 147.6 | 0.02× |
| `mod` | wide magnitudes, random signs | any | 9.9 | 146.3 | 0.07× |
| `mod` | x 0.5 to 20, y 0.5 to 2 | any | 8.3 | 63.7 | 0.13× |
| `mod` | x 1e3 to 1e6, y 0.5 to 2 | any | 8.8 | 147.1 | 0.06× |
| `rem` | wide magnitudes, random signs | any | 11.3 | 139.7 | 0.08× |
| `rem` | x 0.5 to 20, y 0.5 to 2 | any | 10.0 | 60.0 | 0.17× |
| `rem` | x 1e3 to 1e6, y 0.5 to 2 | any | 10.4 | 137.9 | 0.08× |

## Caveats

- One machine, one pinned core, three rounds. Differences below about 5% are within run-to-run noise.
- The inputs are normalized pairs with a low word of up to a quarter ulp of the head. Pairs with large or tiny low words, subnormal heads, or heads at range boundaries take slow paths in some functions and are not timed here.
- Domain boundaries come from the 2.0 source at this working tree. A change to a route range changes which rows are `in`.
- Only scalar calls are timed. The 2.0 batch functions (`simdmap!`) do not exist in 1.12.0.
- The speed comparison for `div`, `rem`, `fld`, `cld` and `mod` is between an exact method and an approximate one, so a slowdown there is the price of the exact result and is not a regression of the same algorithm. The exactness table covers `rem` and `div` only, not `fld`, `cld` or `mod`.
- Double64 `tan` -6.2 to 6.2 is labelled `in`, but some inputs there have |cos| below 0.1 and take the general route.
