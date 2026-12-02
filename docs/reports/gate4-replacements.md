# Gate 4 host replacements

Measurements on x86-64 with Julia 1.13.3. Run the gate with
`julia --project=ENV test/gate.jl 1000000` and the candidates with
`julia --project=ENV test/gate_candidates.jl 1000000 [flush]`.
Each class uses one million inputs. Angles near endpoints and roots are
biased in the accuracy and timing samples. Times are medians of warmed,
preallocated sweeps.

## N-30

The gate harness passed fourteen self-checks, including both input
classes, constructed endpoint failures, signed zero, and scalar and
paired seams. Calibration reproduced the Float128 input-loss mechanism.
The wide-argument sine maximum was `6.53e12` units with the biased
sample around multiples of π. The raw Float128 `acos` endpoint lost
`2.03e31` units. The binary arctangent calibration took about 396 ns.

## N-31

The π-scaled host operations use exact half-integer reduction and a
three-word π. All 884 reduction and special-value assertions passed.
The four classes each used 50,000 inputs in both underflow modes.

| Input class | Sine maximum | Cosine maximum |
|:--|--:|--:|
| Dense | 0.8551 | 0.8099 |
| Wide low word | 0.8561 | 0.7903 |
| Integer and half-integer offsets | 0.0451 | 0.0451 |
| Large heads | 0.4973 | 0.6509 |

| Operation | Prior ns/input | Native ns/input |
|:--|--:|--:|
| `sinpi` | 340 | 85 |
| `cospi` | 339 | 86 |
| `tanpi` | 690 | 87 |
| `sincospi` | 672 | 85 |
| `cispi` | 700 | 88 |

All sweeps used zero allocations. Seven corpus subjects changed.

## N-32

The error columns take the larger value from gradual and flushed runs.
The timing columns use the gradual run. A finite-input replacement must
meet 1 unit in the representable class and 2.225 units in the wide class,
agree at seams, and match or improve baseline time.

| Candidate | Error ≤113 bits | Wide error | Candidate ns | Float128 ns | Result |
|:--|--:|--:|--:|--:|:--|
| `sinh`, `cosh` shoulder | 2.57 | 2.28 | 21–25 | 543 | Retain by accuracy |
| `asin` | 1.75 | 1.39 | 96 | 641 | Retain by accuracy |
| `acos` | 1.19 | 1.40 | 97 | 679 | Retain by accuracy |
| `acsc` | 1.17 | 1.01 | 91 | 542 | Retain by accuracy |
| `asec` | 0.776 | 0.790 | 89 | 586 | Use native Double64 |
| `acot` | 0.882 | 0.697 | 58 | 381 | Use native Double64 |
| Binary `atan` | 1.41 | 1.26 | 67 | 412 | Retain by accuracy |
| Wide `sin` | 0.925 | 0.960 | 1195 | 437 | Retain by speed |
| Wide `cos` | 0.960 | 0.918 | 953 | 440 | Retain by speed |
| Wide `tan` | 1.60 | 1.53 | 1198 | 511 | Retain by accuracy and speed |
| Complex square root | 1.05 | 0.973 | 130 | 824 | Retain by accuracy |

The wide circular routes retain their MPFR fallback for pairs that
cannot be converted exactly to Float128. The host inverse endpoint
routes still form the offset before widening, so a call such as
`acos(Double64(1.0, -0x1p-120))` keeps its nonzero result.

## N-33

The fixed-point reducer retained the quadrant on all cases. Each band
used one million accepted inputs per mode. The tests also checked both
signs of every Float32 power-of-two input and the nearest point on the
certified Cody–Waite lattice to each of 1,303 multiples of π/2.

| Band | Remainder | `sin` | `cos` | `tan` |
|:--|--:|--:|--:|--:|
| Cody–Waite | 0.125 | 0.906 | 0.900 | 1.594 |
| Payne–Hanek | 0.125 | 0.913 | 0.939 | 1.580 |

The error columns show maxima in working units across both modes.
Median host time was 149–153 ns/input in the Cody–Waite band and
70–95 ns/input in the Payne–Hanek band, against 440–902 ns/input for
conversion through the `Double32` host methods on the corresponding
inputs. The preallocated sweeps had zero allocations. The offline
CUDA survey compiled all four signatures without Float64.

## N-34

The runs used MPFR references with gradual and flushed underflow.
The CUDA survey compiled all 26 additional signatures without Float64.
The CUDA execution tests require a working driver and device. A local
POCL smoke test matched host words for six representative kernels,
including both circular reducers.

| Family | Samples per class and mode | Largest observed error | Native host ns/input | Converted Double32 ns/input |
|:--|--:|--:|--:|--:|
| π-scaled | 1,000,000 | 1.477 | 43–49 | 100–103 |
| Inverse circular, including binary `atan` in the accuracy sweep | 250,000 | 1.466 | 52–98 | 70–701 |
| Hyperbolic and inverse hyperbolic | 250,000 | 2.188 | 55–131 | 50–93 |
| Circular and hyperbolic reciprocals | 250,000 | 1.639 | 62–120 | 61–131 |

The errors use the working-unit metric and the absolute lattice below
the corresponding full-precision floor. The π-scaled time uses
ordinary inputs. Binary `atan` took 52 ns per input pair against 375 ns
through `Double32`.
All preallocated sweeps ran without allocations.

Regression checks cover `acoth` for raw subnormal offsets from ±1
and sign-preserving negation in both modes. The gradual-mode benchmark
measured Double64 near-pole `acoth` at 53 ns/input before and after
the negation fix, with zero allocations.

## N-35

Run `test/gate.jl --device-power-baseline` in the test environment
to reproduce this comparison.

A two-word `exp2(y * log2(x))` baseline took 89–112 ns/input with zero
allocations. On 2,048 bases near [1, 2] per band and mode, with exponents
picked to place the product near the stated value, it gave these
maximum errors in working units.

| Target product | Gradual | Flushed |
|:--|--:|--:|
| −102 | 65.19 | 8.81 |
| −100 | 60.41 | 8.54 |
| 1 | 0.74 | 0.74 |
| 120 | 84.89 | 84.89 |
| 126 | 74.76 | 74.76 |

The bounded three-word kernel meets the same 2.225-unit ceiling.
The full comparison used one million inputs in each of seven classes
in each underflow mode. Its maximum was 0.125 working units, with the
subnormal lattice and the prior bounded-class threshold ruling applied.
The native sweep took 3.2–3.4 μs/input on the CPU with zero allocations.
[Proof and test results](device-power.md)

## N-36 through N-39

Core-only loading left `GenericLinearAlgebra`, `GenericSchur`, and
`SpecialFunctions` unloaded. Matrix product and LU worked, and the
Schur-dependent `eigen`, matrix `log`, matrix `sqrt`, `sylvester`,
and `lyap` printed the dependency hint. Both extensions loaded on demand. The warmed
benchmarks used the same allocation count before and after the split.

| Operation | Before (ns) | After (ns) |
|:--|--:|--:|
| 4×4 matrix product | 321 | 325 |
| 4×4 LU | 173 | 177 |
| 4×4 eigen | 19,058 | 20,041 |
| 4×4 matrix exp | 7,398 | 7,261 |
| 4×4 matrix log | 134,852 | 135,060 |
| gamma | 965 | 948 |

N-37 is inapplicable under R3 because N-32 retained core Float128
routes. Quadmath stays a dependency.

N-38 uses Julia's built-in precompile declarations. After warming the
package caches, fresh-process first calls for the declared workloads
were below 0.5 seconds. Matrix `eigen` and `exp` took about 6 and
10 ms after the change. Formatting via `show` took about 3 ms.

N-39 verified 24 assertions with `--depwarn=yes`. Unicode addition
and the two legacy conversion macros ran at the same median time and
allocation count. The warning wrappers increased the median for
`normalize` from 34 to 61 ns and for `isposinf` from 1.4 to 25 ns
with warnings disabled in the timed runs. The deprecated `nan` wrapper
took 71 ns and one allocation, up from 41 ns and zero allocations.

At N-29 the 12 audited names were removed from the public surface.
The nine unused definitions were removed. Round-away, matrix log,
and matrix inverse sine took 4.58 ns, 0.86 μs, and 2.86 μs after the
change, with unchanged allocation counts.

## N-40

Ordinary broadcast and explicit `simdmap!` produced identical words
for the eleven candidate Double64 functions on the local x86-64
machine in both underflow modes. Each sweep used 4,096 inputs.
Ordinary broadcast took 16–53 ns/input and explicit `simdmap!` took
5–11 ns/input across the functions. D8 keeps the explicit API in
this candidate. The optional transparent path would need all-platform
bit identity and an invalidation comparison.

The carrier-only CUDA compilation survey passed all 77 checked
signatures. The physical CUDA run and throughput ratios still require
the control device. The runtime suite and ratio runner record those
checks on the same candidate. [Closure checks](gate4-closure.md)

The full offline CUDA survey passed 199 checks and exposed three
legacy failures on `Double32` and `Complex{Double32}`. The same
`acosh`, `asech`, and complex `atan` methods also failed to compile
from the pre-Gate-4 snapshot. The new `GPUDouble32` signatures passed.

The host comparison uses the same decimal strings on both revisions.
Formatting remains a separate benchmark. The common parse path
now subtracts the Float64 head directly into an MPFR residual at the
input's explicit precision. The batch `abs` path uses conditional
selection and `sqrt` checks the ordinary range first.

The roughly 1.5× Double32 16×16 matrix product cost is tracked by
the existing correctness-exception mechanism with a 1.65× limit.
The generic inner loop keeps its range-safe pair fused multiply-add.
On the same machine, 1.13.3 returned infinity for
`fma(x, Double32(2), -x)` at `x = Double32(floatmax(Float32))`.
The candidate returns `x`. A faster matrix trial that bypassed
cancellation refinement changed golden corpus results.


The final local two-round comparison against 1.13.3 had 179 shared
subjects and zero limit failures. The matrix product measured 1.51×
against its named 1.65× limit. On identical parse inputs the Double64
ratio was 1.01×. The batch ratios for Double32 and Double64 `abs` were
0.57× and 0.95×. Double32 batch `sqrt` measured 1.29×.

The first two hosted benchmark runs on Julia 1.13.4 measured mixed
`Double32 * Float64` at 1.76–1.79× and the 8×8 Double32 matrix
exponential at 1.29–1.35×. The mixed multiplication now returns a
Double64 under the promotion ruling. The matrix exponential uses the
range-safe pair FMA in its matrix products. The named limits are 2×
and 1.50× respectively, with the default limit still at 1.3×.

Hosted Julia 1.12.0 on macOS reported different low words for complex
Double64 `asin` and `acos`. The wide routes now use the existing
BigFloat kernel, and the two affected corpus subjects were regenerated.
On the local Core i9-14900K, the wide-route corpus inputs cost about
2.17× for `asin` and 2.14× for `acos` compared with the Float128 route.
