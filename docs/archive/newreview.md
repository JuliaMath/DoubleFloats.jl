# DoubleFloats 2.0 source review

This review records the findings before the corrections. See
[Correction results](#correction-results) for their disposition.

The review found two release-blocking compatibility defects in the older
Julia paths. A Julia 1.10 conversion can turn a finite value into infinity,
and concurrent exact conversions on Julia 1.10 and 1.11 can lose the low
word and leave the process-wide `BigFloat` precision changed. The review
also reproduced an existing error in `nextfloat` and found gaps in how the
new device method is tested and qualified.

## Plan and scope

1. Review the current working tree against commit `866c35b0` on `upstream`,
   using `git diff HEAD` and including the new
   [complex atan test fixture](../../test/gpu32/complex_atan.jl).
2. Review standards and intended behavior independently. Use
   [CONTRIBUTING.md](../../CONTRIBUTING.md), the
   [function contributor guide](../src/addingfunctions.md), the current user
   requirements for Julia 1.10 and 1.11 compatibility, and the
   [device contract](../src/device.md).
3. Reproduce numerical findings with small examples, compare them with
   baseline behavior, and spot-check surrounding source and release
   evidence. Report defects, missing checks, and improvement opportunities
   separately.

The detailed diff review covers the cumulative compatibility, device,
test, and documentation changes in the working tree. The broader source
review samples the numerical interfaces and release checks they depend on.
It does not treat the entire 397-file difference between the merge base
with `main` and `HEAD` as a line-by-line audit.

## Spec

### P1 · Julia 1.10 can round a finite negative input to infinity

The requirement to work properly on Julia 1.10 includes inputs created
at a different `BigFloat` precision from the one active during
conversion. The Julia 1.10 midpoint fallback calls `abs(x)` before
comparing the original input with a `Float16` rounding boundary. For
negative `BigFloat` values on that Julia version, the negation used by
`abs` can round at the current precision and erase the bit that
distinguishes the two sides. This affects the overflow boundary and the
boundary between zero and the first subnormal. It is introduced by the
working-tree compatibility path.
[Constructor](../../src/core/constructors.jl#L126-L147)

On Julia 1.10.14, the first conversion below was finite at 256 bits and
became `-Inf16` at 32 bits. The second changed from the first negative
`Float16` subnormal to negative zero.

```julia
using DoubleFloats

setprecision(BigFloat, 256) do
    a = -BigFloat(65520) + big"0x1p-80"
    b = -big"0x1p-25" - big"0x1p-90"
    @show HILO(Double16(a)) HILO(Double16(b))
    setprecision(BigFloat, 32) do
        @show HILO(Double16(a)) HILO(Double16(b))
    end
end
```

Compare the original signed value directly with the signed midpoint and
reverse the comparison for negative values. Add both cases to the
constructor tests with the input precision and the ambient precision
varied independently.
[Existing midpoint tests](../../test/unit/construct.jl#L38-L49)

### P1 · Exact conversion races on Julia 1.10 and 1.11

The conversion contract says that `BigFloat(x::DoubleFloat)` returns the
exact value without an explicit precision. `_exactbig` assumes that the
precision adjustment in `setprecision` is task-local. On Julia 1.10 and
1.11 it temporarily changes a process-wide setting. A second thread can
run an addition at the wrong precision or restore the first thread's
temporary precision as the new default. The implementation predates the
working-tree changes. Lowering the minimum Julia version exposes it on
the newly supported versions.
[Exact conversion](../../src/contract/convert.jl#L61-L91)

This probe, run with `julia --project=. --threads=2`, intermittently
returned exactly `1` for the nonzero-offset input on Julia 1.10.14 and
1.11.7 and left the default precision at 1128 instead of 256. One 1.11.7
run lost the low word in 50 of 200,000 calls. The 1.12.7 and 1.13.3
comparison probes did not reproduce the precision leak. Counts vary with
thread scheduling.

```julia
using DoubleFloats

setprecision(BigFloat, 256)
x = Double64(1.0, nextfloat(0.0))
lost = zeros(Int, 2)
Threads.@threads :static for i in 1:2
    for _ in 1:100_000
        lost[i] += BigFloat(x) == 1
    end
end
@show lost precision(BigFloat)
```

Allocate the result at the required precision and add the two words with
an explicit MPFR rounding mode. Test both that the low word survives
concurrent calls and that ambient precision stays unchanged. Audit the
complex `BigFloat` fallback separately because it also changes precision
around a computation.
[Complex fallback](../../src/elementary/complex.jl#L844-L850)

### P3 · The documented device contract lacks an automated device gate

The requested dedicated complex method is covered by host reference
checks, a CUDA hardware test, and an IR survey that checks for
`Float64`. The normal CI matrix runs `Pkg.test()`, which includes the
host checks but never invokes the compiler survey or hardware suite.
A device-only regression can therefore pass the normal matrix.
[Device contract](../src/device.md#support) ·
[CI workflow](../../.github/workflows/CI.yml#L23-L40) ·
[Host fixture wiring](../../test/runtests.jl#L41-L45) ·
[CUDA test](../../test/gpu32/elementary.jl#L5-L13)

Run the driverless carrier survey in CI. Keep the hardware comparison
as a named release check until there is a suitable GPU runner.

## Standards

1. **Medium · Add checks around the complex `atan` seams.** The contributor
   guide calls for random full-domain samples and dense probes on both
   sides of each branch boundary. The 51 fixed inputs in the current test
   fixture cover poles, signed zeros, and large values, but do not bracket
   the switches at `2^-26`, `2^-52`, and `2^60` or the tiny-angle lifting
   guard. Keep the fixed cases and add a seeded reference sweep, points on
   both sides of the seams, and separate expectations for gradual and
   flushed results.
   [Contributor guide](../src/addingfunctions.md#test-against-a-higher-precision-reference) ·
   [Fixture](../../test/gpu32/complex_atan.jl#L5-L20) ·
   [Implementation](../../src/elementary/gpu32_arctrig.jl#L128-L163)

2. **Low · Apply the documented formatter to the changed code.**
   JuliaFormatter 2.14.12 with the repository configuration reformats
   the new `public` expression, the long LLVM contraction test
   conditions, and the complex `atan` fixture. This was verified in
   a temporary copy. Keep any formatting changes to unrelated existing
   code separate.
   [Convention](../../CONTRIBUTING.md#L102-L105) ·
   [Public declaration](../../src/DoubleFloats.jl#L54-L57) ·
   [Contraction test](../../test/contraction.jl#L24-L39) ·
   [Fixture](../../test/gpu32/complex_atan.jl#L8-L19)

3. **Low · Make the near-pole scaling constants derive from one choice.**
   The literal `-49` is `100 - 149` for decoding subnormal bits and
   `101` is `100 + 1` for the logarithm correction. Name the shared
   scaling exponent or document those relationships beside each use,
   so changing the lift cannot silently change the result.
   [Scaling helper](../../src/elementary/gpu32_arctrig.jl#L113-L118) ·
   [Logarithm correction](../../src/elementary/gpu32_arctrig.jl#L147-L153)

## Existing source defect outside the recent diff

### P2 · Floating point stepping can jump across zero and disagree with repeated steps

`nextfloat(T(-Inf))` returns the **smallest positive normal** for
`Double16`, `Double32`, and `Double64`. The next representable value
should be `-floatmax(T)`. The two-argument overload instead stays at
infinity for every step count. For finite inputs, computing one spacing
and multiplying by the step count can also disagree with repeated
steps across a low-word binade boundary. The affected methods are
unchanged from `866c35b0`.
[Stepping implementation](../../src/core/reflection.jl#L127-L162) ·
[Existing monotonicity tests](../../test/unit/coverage.jl#L176-L192)

```julia
using DoubleFloats

@show nextfloat(Double64(-Inf))     # 2.2250738585072014e-308
@show nextfloat(Double64(-Inf), 1)  # -Inf
@show prevfloat(Double64(Inf), 1)   # Inf

x = Double64(1, prevfloat(0x1p-55))
@show HILO(nextfloat(x, 2))                 # low word 2.7755575615628914e-17
@show HILO(nextfloat(nextfloat(x)))         # low word 2.775557561562892e-17
```

Handle infinity transitions explicitly and add composition tests at
signed zeros, infinity, and binade boundaries. For finite values, keep
a fast path for steps that stay in a single spacing region.

## Verification and release follow-up

- Earlier host suites passed on Julia 1.10.14 and 1.13.3, and the RTX 5090
  run passed all 103 complex `atan` assertions and all 78 carrier
  compilation checks. The package source and relevant test fixtures in
  those runs match the reviewed code. This review ran targeted numerical
  probes and the wider CUDA survey rather than repeating the whole host
  matrix.
- The historical [release-readiness audit](../reports/release-readiness.md#release-rulings)
  reports a `BigFloat(nextfloat(zero(Double64)))` exception. That
  particular expression succeeded in this review. The concurrent
  precision issue above is distinct. Refresh the readiness record
  against the eventual release commit, including the accepted Julia
  1.10 minimum, the new device method, and the open downstream checks.

**Review totals** — Standards: 3 findings, highest Medium (branch-boundary test coverage). Spec: 3 findings, highest P1 (both older-Julia conversion defects). Broader source spot check: 1 P2 defect (floating point stepping).

## Correction plan

1. Compare signed `BigFloat` inputs directly with signed `Float16`
   midpoints. Test a negative input on each side of the overflow and
   subnormal boundaries with a smaller ambient precision.
2. Give exact pair conversion its own MPFR result and rounding mode.
   Test concurrent conversion and precision preservation. On Julia
   1.10 and 1.11, serialize the separate complex MPFR fallback within
   DoubleFloats and document the remaining interaction with external
   `BigFloat` code.
3. Make single-step and counted `nextfloat` and `prevfloat` agree at
   infinities, zeros, and binade transitions. Keep a fast path that
   jumps across low-word values while the high word and low-word sign
   stay fixed.
4. Derive the near-pole constants from one lift exponent. Add seeded
   reference checks and neighboring inputs around the route switches.
   Run the host approximation checks in both underflow modes where
   supported, plus the CUDA hardware check.
5. Format the changed Julia hunks with the repository configuration.
   Add a driverless CUDA carrier job to CI and name the hardware
   tests as a release check. Run the full compilation survey against
   the wider set of device signatures.
6. Run the host matrix, the driverless survey, the CUDA hardware suite,
   and the documentation build. Record the results here and update the
   historical readiness audit with a dated follow-up.

## Correction results

- The half-precision midpoint fallback compares the original signed
  input directly with the boundary. The finite negative overflow case
  and the first negative subnormal now survive a lower ambient precision.
- Exact pair conversion allocates an explicitly sized MPFR result
  without setting default precision. The threaded reproducer on Julia
  1.10.14 and 1.11.7 returned every low word and kept the default at
  256 bits. The separate host complex fallback still uses Base's global
  precision on these versions. It is serialized within the package,
  and the compatibility guide documents the interaction with external
  `BigFloat` computations.
- Stepping from negative infinity reaches the most negative finite pair.
  Counted steps agree with repeated steps across low-word binades and
  signed zero. The regression suite covers all three word widths, and
  12,000 additional seeded comparisons passed. The regenerated corpus
  changes only the three `nextfloat` entries, for inputs of negative
  infinity.
- Complex device `atan` uses a single lift exponent for the scaling
  constants. The new seam and seeded checks found an additional
  accuracy loss under flushing just outside the near-pole branch.
  That band now uses the logarithms of scaled distances. The host tests
  check both underflow modes when the processor supports them.
- A new driverless CUDA CI job invokes the carrier survey and checks
  the CUDA-only `Double32` overrides. All 78 carrier signatures compiled
  without `Float64`. The full compilation survey passed all 204 checks.
  The RTX 5090 suite checked the overrides and passed all 962 complex
  `atan` assertions with Julia 1.13.3 and CUDA.jl 6.5.1. The elementary
  CUDA tests also passed on the same GPU with Julia 1.10.14 and CUDA.jl
  5.11.3. The hardware run remains a named release check.
  [Device guide](../src/device.md#existing-double32-calls-on-cuda) ·
  [CUDA test guide](../../test/gpu32/README.md)
- The host suite passed on Julia 1.10.14, 1.11.7, 1.12.7, and 1.13.3.
  JuliaFormatter was applied to the changed hunks. The documentation
  build and doctests passed.
