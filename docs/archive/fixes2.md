# DoubleFloats 2.0 source review and fix plan

Reviewed `upstream` at `2b794eae`. The compatibility review uses its
parent `866c35b0` as the baseline. The broader source review follows the
public entry points for numeric conversion, reflection, random sampling,
text parsing, and hashing. Findings below distinguish regressions from
existing defects and gaps in verification.

The numerical probes used Julia 1.13.3 on x86-64. I repeated the sampling,
signed-zero, and subnormal-conversion probes with Julia 1.10.14. The
performance figures are warmed local measurements. The findings describe
the reviewed revision. The implementation and test coverage appear
at the end.

## Spec

### P2 · Counted stepping is linear while the low word stays zero

The previous correction plan calls for single-step and counted results
to agree while keeping a fast path. The new fast path only skips steps
when the low word is nonzero. In the subnormal high-word region every
low word is zero. Starting at `zero(Double64)`, a million steps take
about 25 ms, and ten million take about 250 ms. A count of `2^52` should
reach `Double64(floatmin(Float64))` directly. This is a regression in
`2b794eae`. [Counted stepping](../../src/core/reflection.jl#L149-L199) ·
[Previous correction plan](newreview.md#correction-plan)

**Fix.** Add a high-word jump for intervals where the pair advances by
one underlying word per step and the low word remains zero. Stop at a
signed-zero or binade boundary, take the appropriate single step, then
resume with the existing low-word jump where applicable. Keep the
saturation behavior at infinities. Test `2^52` steps from zero on a
64-bit host, the reverse direction, and small counts around both ends
of the fast interval against repeated steps. Keep the existing
million-step low-word case.

**Omissions on the same API.** Crossing from the smallest negative
subnormal toward zero produces positive zero, whereas Base returns
negative zero. The two-argument methods also accept only `Int`.
`nextfloat(Double64(1), Int16(2))` and
`prevfloat(Double64(1), UInt(2))` raise `MethodError`. Both issues
predate the current commit. Establish signed-zero behavior in the
single-step methods first. Accept `Integer` counts using bounded
chunks and sign-safe arithmetic. Test signed, unsigned, and `BigInt`
counts, including `typemin(Int)` and counts larger than `typemax(Int)`
on a path where saturation can be verified. Use `HILO` or `isequal`
to verify zero signs. [Single and counted methods](../../src/core/reflection.jl#L127-L163) ·
[Existing coverage](../../test/unit/coverage.jl#L198-L239)

### P2 · Exact BigFloat conversion drops stored subnormals when the CPU flushes

The correction plan calls for exact pair conversion. Current code uses
floating-point zero tests before decoding a stored word and passes
binary64 subnormals to MPFR as `Cdouble`. Construct
`Double32(1f0, nextfloat(0f0))` and `Double64(nextfloat(0.0))` in
gradual mode, then convert after enabling `Base.set_zero_subnormals(true)`.
On a host with flushing enabled, `BigFloat` returns 1 and 0 respectively.
Gradual mode retains both values. This is an existing gap in the exact
conversion contract. The earlier threaded precision reproducer still
passes on Julia 1.10.14 and 1.11.7 in gradual mode.
[Exact conversion](../../src/contract/convert.jl#L61-L105) ·
[Word decoding](../../src/core/constructors.jl#L170-L177)

**Fix.** Classify zero and subnormal words from their bits and derive
the required precision from those bits. For binary64 subnormals,
construct the exact MPFR term from the signed integer significand and
binary scale. Keep the existing fast path for normal words and allocate
precision on the result. Add gradual and flush tests for positive and
negative subnormal heads, low words paired with a normal head, and
explicit precision. Create the values and references before toggling
the mode, restore it in `finally`, and run the existing threaded
conversion test on Julia 1.10 and 1.11.

### P3 · The CUDA 5 verification path is missing from CI

The device guide documents the three `Double32` kernel methods for
CUDA.jl 5 and 6. CUDA 5.11.3 passed an earlier local hardware probe,
but the checked-in survey targets the CUDA 6 compiler layout and the
CI job resolves CUDA 6.5. Changes to the distinct CUDA 5 method-table
branch have no automated check. [Device guide](../src/device.md#existing-double32-calls-on-cuda) ·
[CUDA extension](../../ext/DoubleFloatsCUDAExt.jl#L7-L19) ·
[CI job](../../.github/workflows/CI.yml#L51-L61) ·
[Survey configuration](../../test/gpu32/survey.jl#L80-L85)

**Fix.** Add a small driverless CUDA 5 smoke check on Julia 1.10.
Use a compatible test environment and the CUDA 5 compiler parameters.
Verify that both package load orders activate the extension, the
three original signatures compile without `Float64`, and CPU domain
errors still occur with CUDA loaded. Keep the CUDA 6 carrier survey
and the existing on-device result checks.

## Standards

The contributor guide calls for CI evidence on configuration changes,
and its speed checks compare the same workload before and after a
change. The CUDA 5 branch needs repeatable evidence, and the stepping
checks should exercise the zero-low-word workload as well as the
existing low-word benchmark. Treat the fixes below as independent
changes so each has a focused regression test or benchmark. The
contributor guide specifies a golden corpus update only where the
affected public outputs change. [Contributor guide](../../CONTRIBUTING.md)

## Other correctness findings

### P1 · Validate the radix before parsing through MPFR

`tryparse(Double64, "0x10"; base = 0)` raises `InexactError` while
computing the precision. Base's MPFR parser uses radix 0 to detect the
prefix and returns 16. The wrapper also lacks a range check before
passing a radix through to MPFR, whose native interface only accepts
0 and 2 through 62. An out-of-range radix reaching that interface can
terminate the process. The same wrapper serves `GPUDouble32`.
[Parser](../../src/io/parse.jl#L14-L23) ·
[Device parser](../../src/io/parse.jl#L82-L87) ·
[Current parse coverage](../../test/conformance/parse.jl#L61-L66)

**Fix.** Validate the radix in Julia before computing a logarithm
or calling MPFR. Handle 0 separately and budget enough precision for
the auto-detected radix. Keep 10 as the default. Throw `ArgumentError`
for an unsupported radix and keep `tryparse` returning `nothing` for
malformed numeric text. Add tests
for prefix detection, radices 2 and 62, invalid radix rejection at
the Julia boundary, and unchanged decimal parsing. Exercise both the
real and device pair parsers.

### P2 · Double16 normal sampling can return infinity

The polar sampler computes `sqrt(-log(s)/s)` before multiplying by
the sum of the two centered coordinates. For `u = v = 2^-10`,
the accepted radius squared is `2^-19`. The quotient overflows the
underlying Float16 range even though the final sample is about
5.132211303256903. The ordinary sampler returns `Inf` for these draws
on Julia 1.10.14 and 1.13.3. A 1.13.3 run with `Xoshiro(47)` first
encountered a nonfinite sample on draw 2,554.
[Polar sampler](../../src/random/rand.jl#L71-L85) ·
[Current sampling test](../../test/conformance/misc.jl#L61-L63)

**Fix.** Form the normalized direction before multiplying by
`sqrt(-log(s))`. For Double16, compute the radius from the original
centered coordinates in Double32 or use a scaled radius so a valid
small draw survives even when its squared radius would round to zero.
Keep the result type Double16. Test a deterministic stream that gives
both uncentered draws as `0.50048828125`, and use a still smaller
accepted radius to check the rejection boundary. Compare with a
high-precision reference and check that ordinary seeded samples remain
finite. Benchmark Double32 and Double64 if changing the shared kernel.

### P2 · Widening to a machine float loses the sign of zero

`Float64(-zero(Double32))` and `Float32(-zero(Double16))` return
positive zero on both tested Julia versions. The widening path adds a
positive zero low word to a negative zero high word. Narrowing and
conversion to the word type preserve the sign in these cases.
[Machine conversion](../../src/contract/convert.jl#L7-L15) ·
[Current conversion coverage](../../test/conformance/convert.jl#L86-L94)

**Fix.** Return the widened high word directly when the low word is
encoded zero. Keep the rounded sum for a nonzero low word. Test both
zero signs with `signbit` or `isequal` across the three supported word
types, and include a subnormal low word so the fast path does not
discard it through a floating-point zero test.

### P2 · Significand omits zero and nonfinite handling

`significand(Double64(-0.0))`, `significand(Double64(Inf))`, and
`significand(Double64(NaN))` raise `DomainError` via `exponent`.
Base's corresponding machine-float calls return the special values.
The pair method handles only finite nonzero inputs.
[Reflection](../../src/core/reflection.jl#L73-L89)

**Fix.** Return special values before computing the exponent. Leave
`exponent`'s domain behavior intact. Verify both zeros, both infinities
and NaN for every pair width. Also verify a finite value with an
opposing low word at a binade boundary. Review and regenerate the
affected `significand` golden entries after checking the changed cases.

## Other performance findings

### P3 · Hashing common Double32 pairs allocates exact integers unnecessarily

Every finite pair with a nonzero low word currently takes the generic
exact-decomposition path. Many ordinary Double32 pairs are exactly
representable as one Float64. In a warmed local loop over 100,000
Double32 values with a nonzero low word, the current path allocated
about 51 MB and took about 44 ms. A scratch guard that recognized exact
widening produced the same accumulated hash with no allocation in
about 0.25 ms. This benchmark covers the admitted case.
[Hash implementation](../../src/contract/hash.jl#L1-L14) ·
[Existing equality and hash tests](../../test/conformance/order.jl#L100-L116)

**Fix.** For Double16 and Double32, use Float64 when the sum is exact.
Prove exactness from the residual before using the machine word's
hash. Keep the exact-decomposition fallback for a sparse low
word and retain the signed-zero and nonfinite paths. Check equal hashes
for Float64, other pair widths, BigFloat, and rationals, including
mixed-type dictionary lookups. Benchmark ordinary and sparse pairs
separately.

### P3 · An explicit BigFloat precision can allocate a redundant result

`BigFloat(x; precision = p)` currently constructs an exact value at
ambient precision or higher and then converts it to `p`. If `p`
already holds the exact pair, that second allocation is avoidable.
For 10,000 ordinary Double32 values at requested precision 128, the
current code allocated about 1.84 MB. Constructing directly at the
requested precision in a scratch probe produced equal values and
allocated about 1.20 MB. The probe did not show a meaningful timing
difference. [Explicit precision conversion](../../src/contract/convert.jl#L96-L106)

**Fix.** After correcting subnormal decoding, use the requested
precision directly when it holds the exact pair. Otherwise construct
an exact intermediate sized to the pair and round once to the
requested precision. Test below, at, and above the required precision,
directed rounding when precision is insufficient, signed zero, and
nonfinite results. Benchmark allocations at a large ambient precision
and a smaller requested precision.

## Implementation order

1. Validate parser radices and repair the Double16 polar calculation.
   Give each an independent regression test.
2. Correct exact subnormal conversion, widening of signed zeros, and
   special-value reflection. Verify the conversion results in both
   available underflow modes.
3. Fix stepping across signed zero, then add the counted high-word jump
   and integer-count coverage. Compare small counts with single steps
   and use a large subnormal count as a scalability check.
4. Add the exact-widening hash path and reduce explicit-precision
   allocation in BigFloat conversion. Compare exact results before
   accepting allocation or timing improvements.
5. Add CUDA 5 CI coverage. Run the Julia 1.10 through 1.13 host suites,
   the driverless CUDA checks, and the existing hardware release check
   for applicable changes. Regenerate only golden entries with reviewed
   output changes and rebuild the documentation if contracts change.

## Test coverage changes

- Add valid and unsupported radices to the parser tests. Keep the
  existing decimal, invalid-text, and macro cases.
- Use two scripted polar draws for Double16. They cover an overflowing
  quotient and a squared radius that previously rounded to zero. The
  tests compare directly with one high-precision value per draw.
- Exercise stored subnormals with both signs and all three word widths.
  Compare exact values under gradual arithmetic and, where the host
  supports it, in flush mode. Reuse the existing threaded test for
  ambient precision.
- Extend the existing stepping table with signed-zero and normal-word
  transitions. Test bounded public jumps in the host suite and check the
  full `2^52` step interval in a separate performance probe, so a
  future slowdown cannot stall every host job. In flush mode, check
  that counted stepping follows the single-step rule for a stored
  subnormal low word. The jump also covers the first normal binade,
  which has the same spacing as the subnormal interval.
- Check machine, rational, and BigFloat hashes and mixed-key dictionary
  lookups with a small fixture. Measure allocation separately from the
  correctness tests.
- Run only the three override compilations and the reverse load-order
  check in the CUDA 5 job. The CUDA 6 job and hardware suite keep their
  existing coverage.

## Implementation measurements

The Julia 1.13.3 measurements below compare the implementation with
`2b794eae` on the same machine. The hash workload uses exactly
representable Float64 sums and produces the same accumulated hash.

| Workload | Before | After |
|:--|--:|--:|
| One million steps from `zero(Double64)` | 26.7 ms | Under 1 µs |
| Hash 100,000 Double32 values with nonzero low words | 51.2 MB allocated | 0 bytes allocated |
| Convert 10,000 Double32 values to BigFloat at 128 bits | 1.84 MB allocated | 0.88 MB allocated |
| Draw 100,000 Double16 normal samples | 51 ms | 23 ms |

A separate probe reached the first normal Double64 value from zero
in `2^52` steps and the next binade in `2^53` steps, then checked the
reverse direction. Normal sampling times for 100,000 Double32 and
Double64 draws were within 2% of the baseline. The corpus comparison
found only signed-zero widening and special-value `significand`
changes, covering six entries.

The local Julia 1.13.3 full-suite runs took about 285 seconds on the
baseline and 289 seconds with the fixes. The final focused run passed
1,677 assertions in 23.3 seconds. The same group took 17.1 seconds on
the baseline. The CUDA 5 checks run independently of the host suite.

## Final verification

- The full host suites passed on Julia 1.10.14, 1.11.7, 1.12.7, and
  1.13.3. They report the existing expected-broken check for low-range
  division in flush mode.
- CUDA.jl 5.11.3 passed all six override checks and the four reverse
  load-order checks. The CUDA.jl 6.5.1 compilation survey passed all 204
  checks, and the hardware suite passed on an RTX 5090.
- The documentation build and doctests passed on Julia 1.10 and 1.12.
