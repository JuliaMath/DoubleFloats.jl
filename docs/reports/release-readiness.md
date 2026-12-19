# 2.0 release candidate readiness

The 2026-12-02 audit used candidate
`bbfe898886adcd8173d1ca79a4a969eed57da6d3` on Julia 1.13.3, x86-64 Linux.
It records the downstream results at that revision. For subsequent
compatibility fixes and device testing, see the
[2026-12-07 follow-up](#2026-12-07-compatibility-and-device-follow-up).
The [Gate 4 qualification](gate4-closure.md) records `2.0.0-beta.2`.

## Release rulings

The focused runtime audit passed all 47 checks. The checks exercised
constructors, comparison, promotion, text round trips, optional imports,
and shared arithmetic on the actual candidate implementation. The host
test suite passed, including the checked-in golden corpus. Documenter built
the [upgrade guide](../src/upgrade.md) and [device manual](../src/device.md)
with doctests enabled. Representative 1.13.3 calls also reproduced the
old promotion, pair and integer construction, `isapprox`, scalar
`repr`, and `modf` behaviour described in the guide.

| Rulings | Evidence and disposition |
|:--|:--|
| R1, R4–R6, D11, D14–D15 | The candidate declares Julia 1.12 and uses `public`. The maintenance branch `release-1.13` exists. The move-only corpus checks are recorded in the [checkpoint](../../planning/checkpoint.md). The default branch transition remains open. |
| R2, R7, D1–D5, D16 | The pair constructor normalizes finite inputs and stores a zero low word for nonfinite results. A nonfinite value compares by its high word under the applicable IEEE rule. Mixed promotion preserves the wider representation. Scalar `repr` uses the string macro, typed container entries use bare digits, and compact display uses six significant digits. |
| R3, D6 | The native `string`, `sinpi` and `cospi` paths ship with the gates already recorded for the other replacements. Quadmath is still a core dependency for retained `Float128` routes. |
| D7–D10, D12 | Linear algebra and special function integrations load through extensions. Explicit `simdmap!` remains the batch API and Base handles implicit broadcast. Qualified Unicode operators and deprecated aliases work. `Double16` uses the documented widened elementary paths. |
| D13 | **Open.** The CI route tests include 10,000-point samples with operation-specific exceptions. The representative report defaults to 250 samples and the scheduled million-sample job per scalar route is absent. The existing million-point family qualification runs retain their own scope. |
| R12, D17–D20 | The `normalize` alias still works. Tuple conversion and comparison and the two-integer constructor are gone. Default `isapprox` follows Base. The upgrade guide gives the supported replacements. |
| D21–D22 | **Partial.** `Double32` retains its scalar widening routes. The sampled widening paths for `exp`, `log`, and `sin` return a scalar route record and an empty batch route list. A scalar fallback can still run on batched inputs. D22 calls for a declared batch route too. |
| R9, D23–D29 | `GPUDouble32` has two `Float32` words. The tested device-domain case returns NaN and the host `Double32` case throws. The precision floors differ by underflow mode. Exact below-floor packing is deferred, with host oracle coverage. `KernelAbstractions` is weak. Shared results and overflow-rescue FMA checks passed for the relevant carriers. |
| R10, D30 | **Open.** Final qualification on the release-candidate commit is [N-41](../../planning/nextpoints.md#n-41-device-qualification-without-using-float64-m10). The RTX 5090 is eligible when the qualified device code clears the Float32-only checks. |
| R11, D31 | `gpu32"…"` parses and round-trips through scalar `repr`. |

The downstream run also found a mismatch with the normalized-value and
exact-conversion contracts. `nextfloat(zero(Double64))` stores
`(0.0, nextfloat(0.0))` on both 1.13.3 and the candidate. On that value,
`BigFloat(x)` succeeds on 1.13.3 and throws a `DomainError` on the
candidate because exact precision calculation calls `exponent(0.0)`.
`BigFloat(Double64(HILO(x)...))` works on the candidate after normalizing
the words. The public stepping and conversion path needs correction
before release.

## Confirmations

| Item | Status and evidence |
|:--|:--|
| `5u²` multiplication bound | **Confirmed.** Theorem 2.7 of Muller and Rideau matches Algorithm 11 as implemented by `mul_pair_core`. The bound applies under the stated round-to-nearest and range assumptions. [Arithmetic audit](arithmetic.md) |
| Quadmath on the supported matrix | **Confirmed.** The hosted test matrix includes ARM macOS, Linux, and Windows. The Gate 4 matrix passed with Quadmath loaded, and the ARM result is also recorded in the [checkpoint](../../planning/checkpoint.md). [Gate 4 results](gate4-closure.md#final-gate-4-qualification) |

Release corpus and performance checks use targets with hardware FMA
enabled.

The Metal and other backend probes in [the planning notes](../../planning/gpu32_meld.md)
remain platform-specific research items. The release qualification uses
the CUDA criteria and hardware recorded under N-41.

### Earlier FMA comparison

This comparison is historical. Its results are outside the release
qualification criteria.

QEMU 10.2.2 Ivy Bridge with FMA disabled differed from the checked-in corpus
on 12 subjects, all `Double32`. They are `batchcosh`, `batchexp2`,
`batchsinh`, `complexcos`, `complexcosh`, `complexsin`, `complexsinh`,
`complextan`, `complextanh`, `cosh`, `sinh`, and `tanh`. Native Julia with `-C
haswell,-fma` reproduced the same changed blocks. Both native and emulated
FMA-enabled Haswell passed. The 200,000-dependent-operation `Double64` FMA
probe returned identical words in the QEMU Haswell models with CPUID FMA set
and clear. The best of eight emulator times was 60.8 ms with FMA and 158.8 ms
with software FMA (2.61×). These times measure the emulator. Physical no-FMA
hardware was unavailable.

## Conformance suite decision

Keep the conformance suite in this repository through 2.0. Some tests are
generic numerical laws, but the fixtures currently use internal word
packing and exact-value oracles, route declarations, the seeded golden
corpus, and backend and underflow probes. An extraction now would either
expose those internals or duplicate the fixtures across repositories. Revisit
extraction when a second number type can exercise the generic comparison,
rounding, and conversion laws through a small adapter. Keep the carrier,
route, corpus, and backend tests with DoubleFloats.

## Downstream packages

The General registry snapshot was
`949236870304bddfdee8ca3f7410a457fd0ae2ac`. The scan selected the latest
non-yanked version of each registered package listing DoubleFloats as a
direct or weak dependency. This yielded 28 test targets. Each test
environment pinned the candidate by path and verified the path before
running the package's test entry point. Where needed, disposable copies
of the dependent's compat entry admitted major version 2 so the test app
could resolve. Released package bounds and repositories were untouched.
Selected failures were retested with DoubleFloats 1.13.3.

Of the 28 targets, eight passed, twelve were blocked during dependency
resolution or setup, six showed test failures or a runtime crash, and
two timed out without a reported test failure. SphericalFunctions is
counted in the failure group because its targeted tests reproduced
the errors seen before the full-run timeout.

| Package | Version | Outcome |
|:--|:--|:--|
| BAT | 5.2.2 | Resolution blocked. Its standalone test project requires a JLArrays stack using KernelAbstractions 0.9. The candidate admits KernelAbstractions 0.10–0.14. |
| CaratheodoryFejerApprox | 0.1.2 | Setup blocked by the MATLAB installation requirement. |
| CDLmotif | 0.1.0 | Legacy CUDA/GPUCompiler stack could not resolve on Julia 1.13.3. |
| ClimateMachine | 0.1.0 | SpecialFunctions resolution blocked. |
| CustomGaussQuadrature | 3.1.1 | Passed. |
| DiffEqTutorials | 0.7.0 | FillArrays resolution blocked. |
| EclipsingBinaryStars | 0.5.0 | Passed after fetching its Conda environment. |
| FastSpecSoG | 0.1.0 | Passed all 870 checks after artifact provisioning. |
| GilaElectromagnetics | 1.1.1 | Requires KernelAbstractions 0.9 and cannot resolve on the candidate. It resolved with 1.13.3 and then timed out. |
| GreedyAlign | 0.1.1 | Legacy CUDA/GPUCompiler stack could not resolve on Julia 1.13.3. |
| HighVoronoi | 1.5.0 | Sphere volume assertion failed on both versions. The candidate also logged a JLD raycast error in Float64 code. |
| KrylovComplexity | 0.1.0 | Passed. |
| Lehmann | 0.2.7 | Quadmath resolution blocked on both the candidate and 1.13.3. |
| Maranatha | 1.2.5 | Its CUDA 5 dependency requires KernelAbstractions 0.9. It resolved with 1.13.3, then encountered an undefined `Quadrature` in its own runner. |
| MatrixMerge | 0.1.0 | Legacy CUDA/GPUCompiler stack could not resolve on Julia 1.13.3. |
| Modia3D | 0.12.4 | Julia's LLVM GC invariant verifier aborted during the pendulum test on both the candidate and 1.13.3. |
| Moonshine | 0.4.6 | Passed after fetching its Conda environment. |
| MutableConvexHulls | 0.4.0 | Same four integer-coordinate fallback test failures on the candidate and 1.13.3. |
| Newtrinos | 0.1.1 | Registered BAT 5 excludes DoubleFloats 2 from its compat range. The test suite passed with 1.13.3. |
| PrecisionCarriers | 0.2.2 | Same two ambiguous `PrecisionCarrier * Bool` calls on the candidate and 1.13.3. |
| ProbabilisticEchoInversion | 0.4.0 | Passed with loopback sockets available. |
| SemiLagrangian | 0.1.2 | Test timeout. |
| SpectralDistances | 0.1.19 | Timed out during compilation in the differentiation tests. |
| SphericalFunctions | 3.0.3 | The Wigner reference calculation hits the confirmed `BigFloat` conversion regression near zero. The focused real harmonics file had 52 Double64 bit-identity failures out of 3,292 checks, with all 3,292 passing on 1.13.3. The full suite hit the time limit. |
| StochasticRounding | 0.8.3 | Julia's `_nextfloat(::BFloat16, ::Bool, ::UInt64)` dispatch failed on both the candidate and 1.13.3. |
| TextParse | 1.1.1 | Passed. |
| TransitionMatrices | 0.6.0 | Passed. |
| UnfoldCDL | 0.1.0 | Legacy CUDA/GPUCompiler stack could not resolve on Julia 1.13.3. |

A clean downstream run remains open. Address the conversion regression,
investigate the real-harmonic word differences, and resolve the
KernelAbstractions and BAT compat constraints before retrying the
affected 2.0 tests. Upstream issue filing remains open.

## 2026-12-07 compatibility and device follow-up

The working candidate now declares Julia 1.10 as its minimum and
supports Julia 1.11. Exact pair conversion no longer changes the
ambient `BigFloat` precision. Test runs on Julia 1.10 and 1.11
preserved the low word under concurrent conversions. Those versions
still use Base's process-wide precision inside some complex fallbacks.
DoubleFloats serializes its calls to those fallbacks, and the
[compatibility guide](../src/index.md#compatibility-with-julia-110-and-111)
explains the remaining restriction on concurrent external
`BigFloat` calculations.

The driverless CUDA carrier check passed all 78 signatures and is now
part of CI. CI also verifies that the CUDA-only `Double32` overrides
compile without `Float64` and preserve CPU domain errors. The full
compilation survey passed all 204 checks. The RTX 5090 suite passed the
`Double32` override checks and all 962 assertions for complex
`GPUDouble32` `atan` with Julia 1.13.3 and CUDA.jl 6.5.1. The elementary
CUDA tests also passed with Julia 1.10.14 and CUDA.jl 5.11.3 on the same
GPU. [CUDA test guide](../../test/gpu32/README.md)

The checks above used the working candidate. Run the named hardware
release check again on the release commit. The downstream table is
historical and its unresolved cases have not been rerun in this
follow-up. See the [source review corrections](../archive/newreview.md#correction-results)
for the conversion, stepping, and device-test changes.
