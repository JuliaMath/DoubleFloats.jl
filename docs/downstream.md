# Downstream migration to DoubleFloats 2.0

This runbook covers all 28 packages in the
[release audit](reports/release-readiness.md#downstream-packages). The initial
runs used Julia 1.13.3 on Linux x86-64, DoubleFloats at `bbfe8988`, and General
registry tree `949236870304bddfdee8ca3f7410a457fd0ae2ac`. The follow-up
resolver and runtime probes used disposable copies and DoubleFloats at
`0f2e240b`. Each row describes the tested release of the downstream package.
A successful resolve verifies the dependency change. Release compatibility
requires the package's tests to pass with the intended DoubleFloats commit
in its test manifest.

## Already passing

All eight packages below passed on `58442f75` with Julia 1.13.3 after
widening their DoubleFloats compat. TextParse retained its two expected
broken checks. Use the
[shared verification procedure](#verifying-a-change) before publishing.
The setup column lists any extra test prerequisites.

| Package | Version | `[compat]` value for `DoubleFloats` | Test setup |
|:--|:--|:--|:--|
| CustomGaussQuadrature | 3.1.1 | `"1.4.2, 2"` | — |
| EclipsingBinaryStars | 0.5.0 | `"1.0, 2"` | Provision PythonPlot's CondaPkg environment. |
| FastSpecSoG | 0.1.0 | `"1.4.2, 2"` | Provision IntelOpenMP, oneTBB, and MKL artifacts. Passed 870 checks. |
| KrylovComplexity | 0.1.0 | `"1.9, 2"` | — |
| Moonshine | 0.4.6 | `"1.4.3, 2"` | Provision PythonCall's CondaPkg environment. |
| ProbabilisticEchoInversion | 0.4.0 | `"1, 2"` | Allow loopback sockets. |
| TextParse | 1.1.1 | `"0.9, 1, 2"` | — |
| TransitionMatrices | 0.6.0 | `"1, 2"` | — |

## Dependency and environment blockers

Apply the listed DoubleFloats compat value alongside the dependency or
code change. The results reflect the furthest step verified.

| Package | Version | `DoubleFloats` compat | Change and verification |
|:--|:--|:--|:--|
| BAT | 5.2.2 | Source already has `"1.1.25, 2"` | Publish the [registry compat fix](#bat-and-newtrinos) and qualify the [KernelAbstractions change](#kernelabstractions-0948). Test project resolved. Suite timed out. |
| CaratheodoryFejerApprox | 0.1.2 | `"1.3, 2"` | Use [integer-indexed phase samples](#caratheodoryfejerapprox). Passed all 262 Julia-only checks. MATLAB comparison pending. |
| CDLmotif | 0.1.0 | `"1.2.1, 2"` | Port its [cuFFT plan fields](#cuda-ports) to CUDA 6.5.1. Test project resolved. Package load failed. |
| ClimateMachine | 0.1.0 | `"1.1, 2"` | Port SpecialFunctions, KernelAbstractions, and CuArrays. [Resolution still blocked.](#older-tutorial-and-climate-environments) |
| DiffEqTutorials | 0.7.0 | `"0.9, 1.0, 2"` | Update Optim and replace CuArrays with CUDA.jl. [Resolution still blocked.](#older-tutorial-and-climate-environments) |
| GilaElectromagnetics | 1.1.1 | `"1.11.2, 2"` | Qualify the [KernelAbstractions change](#kernelabstractions-0948). Test project resolved. The `core` run timed out in `test/slvTest.jl:132`. |
| GreedyAlign | 0.1.1 | `"1.2.2, 2"` | Use CUDA 6.5.1 and add a GPU fixture for `obtain_PWMs`. [Package loaded. The suite has zero checks.](#cuda-ports) |
| Lehmann | 0.2.7 | `"1.2, 2"` | Change Quadmath compat from `"0.5"` to `"1"`. Full suite passed. |
| Maranatha | 1.2.5 | `"1.6.2, 2"` | Qualify the [KernelAbstractions change](#kernelabstractions-0948) and [fix the NewtonCotes reference](#maranatha). Focused call passed. Full suite pending. |
| MatrixMerge | 0.1.0 | `"1.2.2, 2"` | Update [CUDA and SimDNA together](#cuda-ports). SimDNA still blocks resolution. |
| Newtrinos | 0.1.1 | `"1.6.3, 2"` | Use a [BAT 5 release that admits DoubleFloats 2](#bat-and-newtrinos). Local stack resolved and loaded. Full suite pending. |
| UnfoldCDL | 0.1.0 | `"1.2.2, 2"` | Port [CUDA, Flux, and SimDNA together](#cuda-ports). Flux still blocks resolution. |

### KernelAbstractions 0.9.48

DoubleFloats compat `"0.9.48, 0.10 - 0.14"` selected 0.9.48 for BAT,
GilaElectromagnetics, and Maranatha. `devicecheck(KernelAbstractions.CPU())`
passed. Before publishing the wider bound, run the device probe and
transport and kernel tests on CUDA with 0.9.48.

- **BAT** uses JLArrays 0.2 or 0.3 in its standalone test project. Both
  require KernelAbstractions 0.9. A newer JLArrays version that admits 0.10
  is another option if BAT's array tests pass with it. The short run reached
  `test/transforms/test_distribution_transform.jl` before timing out.
- **GilaElectromagnetics** requires `0.9.34 - 0.9`. Porting to 0.10 or
  later would also resolve the conflict. The candidate's short `core` run
  and the 1.13.3 baseline both timed out. Give `core` more time and run
  `gpu`, `integrals`, and `bloch` as needed, or use `all`.
- **Maranatha** gets KernelAbstractions 0.9.38–0.9.48 through CUDA 5.11.
  Porting to a CUDA stack that admits KernelAbstractions 0.10 or later would
  also resolve the conflict.

### BAT and Newtrinos

BAT 5.2.2 already declares DoubleFloats `"1.1.25, 2"` in source. In the
audit snapshot, General's BAT 4–5 entry still capped DoubleFloats at
`1.1.25 - 1`. Publish a BAT 5 release with the wider bound and pin the
DoubleFloats candidate in BAT's standalone test project.

For Newtrinos, develop BAT 5.2.2 and DoubleFloats by path in the same
resolver transaction until the registered bound is widened. Keep both
pins in the test environment. Newtrinos passed with registered BAT 5 and
DoubleFloats 1.13.3.

### CaratheodoryFejerApprox

In `blaschke_laurent_coeffs` at `src/CaratheodoryFejerApprox.jl:487`,
the floating colon `T(0):T(N ÷ 2)` triggered `Integer(::Double64)`
during precompilation. The verified replacement is

```julia
scale = 2 * (M - d + 1) // N
θ = [scale * T(k) for k in 0:(N ÷ 2)]
```

For Julia-only tests, set `CI=true` and omit MATLAB.jl from the test
target. The stock target tries to build MATLAB.jl before the test code
checks `CI`. For the full comparison, install MATLAB, set `MATLAB_ROOT`,
build MATLAB.jl, and populate `test/chebfun`. Chebfun is absent from the
registered archive.

### CUDA ports

- **CDLmotif** pins CUDA `"3.9"` and thus GPUCompiler 0.14–0.17.3.
  Julia 1.13 required GPUCompiler 1.7.5 or later in the audit snapshot.
  CUDA `"6.5.1"` resolved. Loading failed on `CUDA.CUFFT.cCuFFTPlan`
  in `src/SETUP/CDL_setup.jl`. Parameterize the setup structs over the
  plan types returned by the current FFT APIs and test forward, inverse,
  and scaled plans on CUDA.
- **GreedyAlign** pins CUDA `"3.12.1"` and thus GPUCompiler at most
  0.17.3. The GPU fixture should check known expected motifs.
- **MatrixMerge** pins CUDA `"3.10.1"`. SimDNA 0.1.3–0.1.7 also
  restricts CUDA to 3.10.1–3.13.1. Port SimDNA to the same CUDA version
  and run both packages' GPU tests.
- **UnfoldCDL** pins CUDA `"3.12"`, Flux `"0.13.7"`, and SimDNA
  `"0.1.7"`. Flux 0.13.7–0.13.17 capped CUDA at 4.4.2 in the CUDA
  6.5.1 trial. Select compatible Flux and AD dependencies, update SimDNA,
  port allocation and FFT plan calls, and verify a GPU training step.

### Older tutorial and climate environments

- **ClimateMachine** needs SpecialFunctions 2 in place of 0.10.
  That change exposed its KernelAbstractions `0.2.2 - 0.2` bound.
  Port the kernels to a compatible release and replace CuArrays 1.7 with
  CUDA.jl, or isolate the legacy GPU workflow. Test SpecialFunctions
  and the device paths after resolution.
- **DiffEqTutorials** pins Optim `"0.19, 0.20"` and therefore FillArrays
  0.6.2–0.8.14. Julia 1.13 admitted FillArrays 0.13.8 or later. Trying
  Optim `"1, 2"` exposed CuArrays `"1.4, 2"`, which cannot resolve on
  Julia 1.13. Verify the affected optimization and GPU tutorials after
  updating the environment.

### Maranatha

In `src/Runner/internal/_sanitize_run_nsamples.jl:113`, replace
`Quadrature.NewtonCotes._parse_newton_p` with `NewtonCotes._parse_newton_p`.
`Runner.jl` already imports `NewtonCotes`. The original reference failed on
both DoubleFloats versions. With the fix, the focused Newton p2 call
returned `[12, 13, 14]` for `[12, 18, 24]`. Rerun the canonical 1D and
2D Newton suites.

## Runtime failures

| Package | Version | `DoubleFloats` compat | Change and verification |
|:--|:--|:--|:--|
| HighVoronoi | 1.5.0 | `"1.0, 2"` | Reproduce the [volume assertion and raycast error](#highvoronoi). Volume assertion failed on both versions. |
| Modia3D | 0.12.4 | `"1, 2"` | Run the pendulum test on Julia 1.12 and a corrected 1.13 build. [Julia 1.13.3 aborted on both versions.](#modia3d) |
| MutableConvexHulls | 0.4.0 | `"1.4, 2"` | Fix duplicate vertices in the [collinear fallback merge](#mutableconvexhulls). The same four tests failed on both versions. |
| PrecisionCarriers | 0.2.2 | `"1.4.3, 2"` | Add [Boolean multiplication dispatch](#precisioncarriers). The focused ForwardDiff and LsqFit file passed with a temporary method. |
| SphericalFunctions | 3.0.3 | `"1, 2"` | Fix [near-zero conversion and harmonic bit identity](#sphericalfunctions). Both failures reproduced on the candidate. |
| StochasticRounding | 0.8.3 | `"1, 2"` | Fix [BFloat16 backward stepping](#stochasticrounding). General tests passed with a temporary method. |

### HighVoronoi

Use a fixed RNG seed for the `sum(vd.volume) > 6.0` assertion in
`test/sphere.jl:24`. Verify the correct volume invariant. In a headless
graphics setup, isolate `test/jld.jl:42`. The candidate reached the
`walkray` guard at `src/raycast.jl:173` with Float64 inputs. Check whether
the same input fails with 1.13.3.

### Modia3D

Reproduce `test/Basic/Pendulum.jl:14`. The LLVM GC verifier reported
“Illegal load of gc relevant value” on Julia 1.13.3. A passing Julia build
would provide a test-job workaround. The source fix is unverified.

### MutableConvexHulls

In `test/test_funs.jl:130`, `ChanConvexHull` repeated `(7, 6)` in a
hull over `(6, 6), (7, 6), (8, 6)`. Verify the fix against all four
fallback cases while preserving orientation and collinear-vertex policy.

### PrecisionCarriers

The package's `*(::PrecisionCarrier, ::Integer)` conflicts with Base's
`*(::AbstractFloat, ::Bool)`. A temporary Boolean method using
`invoke(*, Tuple{PrecisionCarrier,Integer}, x, y)` passed
`test/forwarddiff.jl` for Float32 and Float64 carriers. Specify how
`false` handles signed zero and nonfinite inputs before shipping the method.

### StochasticRounding

At `src/general.jl:136`, `prevfloat(x::BFloat16, n::Int)` reaches Base's
unsupported `_nextfloat(::BFloat16, ::Bool, ::UInt64)` on both versions.
A temporary `prevfloat(::BFloat16, ::Integer)` delegating to BFloat16s'
existing `nextfloat` with a negated count passed `test/general_tests.jl`.
Clamp extreme counts before negating so `typemin(Int)` can step to positive
infinity. Rerun the complete suite after updating either package.

### SphericalFunctions

The Wigner reference calculation exposed this conversion failure.

```julia
using DoubleFloats
x = nextfloat(zero(Double64))
HILO(x)       # Candidate and 1.13.3 both store (0.0, nextfloat(0.0))
BigFloat(x)   # Candidate calls exponent(0.0) and throws. 1.13.3 succeeds.
```

Normalize the public one-step and integer-step `nextfloat` and `prevfloat`
paths in DoubleFloats where the shifted words cease to be a normalized pair.
Verify both directions at signed zero and the subnormal boundary, exact
BigFloat conversion, and any intentional golden corpus changes. For the
immediate downstream oracle, `BigFloat(Double64(HILO(x)...))` normalizes the
input before converting it. The focused harmonic comparison is independent
of this exception. It logged 52 bit-identity failures out of 3,292 checks.
All 3,292 passed with DoubleFloats 1.13.3. A focused trace first
differed for `θ = Double64(7)/10` and `s = ℓ = 1/2`, `m = -1/2`.
Both paths returned the high word `0.37475549221021354`. Their low words
were `5.454556515175358e-18` and `5.4545565151753564e-18`,
respectively. Use this case to trace the half-integer recurrence and
materialization. SphericalFunctions documents exact identity in
`src/calculators/harmonics.jl`. Align the two evaluation paths to preserve
that contract. If the contract changes, justify the new error bound against
a high-precision reference. Rerun `test/sYlm/real_harmonics.jl`,
`test/wigner/H_calculator.jl`, and the full suite.

## Timeouts

Reuse a depot with the MKL artifacts provisioned and allow more than
420 seconds. Compare against DoubleFloats 1.13.3 with the same threads and
inputs before attributing a slowdown.

| Package | Version | `DoubleFloats` compat | Stopping point and next check |
|:--|:--|:--|:--|
| SemiLagrangian | 0.1.2 | `"1, 2"` | `test/test_translation.jl:139`. Time this file and the full suite. |
| SpectralDistances | 0.1.19 | `"1.1, 2"` | LLVM compilation at `test/test_diff.jl:182`. Record cold compile time. |

## Verifying a change

Use a fresh Julia environment for each project. Develop the candidate and
the downstream checkout in the same resolver transaction. Include a local
transitive checkout, such as BAT for Newtrinos, in that transaction if the
registered version still excludes 2.0.

```sh
julia --startup-file=no -e '
    using Pkg
    Pkg.activate(; temp=true)
    Pkg.develop([Pkg.PackageSpec(path=p) for p in ARGS[2:end]])
    Pkg.test(ARGS[1])
' Downstream /absolute/path/to/DoubleFloats.jl /absolute/path/to/Downstream
```

Add any extra local dependency checkout paths after the downstream path.
For a package with a standalone test project, check that the test resolver
retains the candidate path. If necessary, add a local `[sources]` pin for
DoubleFloats in that disposable test project. Record the Julia version,
candidate SHA, test manifest, and backend. Run on targets with hardware FMA
enabled. After a passing test run, verify that the published upstream
compat and the registered compat both include the intended DoubleFloats
release. See the [upgrade guide](src/upgrade.md) for API changes.
