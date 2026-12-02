# DoubleFloats changes for downstream compatibility

The downstream audit identified two DoubleFloats regressions to fix and a
dependency bound that can unblock three test environments. A separate
multiplication change could restore the SphericalFunctions bit-identity
contract from the DoubleFloats side. The [downstream runbook](downstream.md)
covers package releases, environment setup, and changes owned by each
dependent.

| Affected package | Change in DoubleFloats | Verification so far |
|:--|:--|:--|
| SphericalFunctions | Normalize results of `nextfloat` and `prevfloat` before returning them. | A disposable implementation passed exact near-zero stepping and conversion checks for all three host widths. |
| CaratheodoryFejerApprox | Restore exact `convert(Integer, x::DoubleFloat)` so Base can construct floating-point colon ranges. | The original downstream source passed all 262 Julia-only checks with a disposable `Integer(x::DoubleFloat)` method. |
| BAT, GilaElectromagnetics, Maranatha | Admit KernelAbstractions 0.9 in `[compat]`. | All three test environments resolved with 0.9.48 in the probe. CPU device checks passed on 0.9.0 and 0.9.48. The CUDA 5.11.3 suite passed on 0.9.48. |
| SphericalFunctions | If DoubleFloats owns the bit-identity fix, order finite Double64 multiplication by operand magnitude. | A temporary method passed all 3,292 real-harmonic checks. |

The follow-up probes used Julia 1.13.3 and temporary source copies or
process-local methods.

The `upstream` branch implements normalized stepping, abstract integer
conversion, and magnitude ordering for finite Double64 products. It also
widens KernelAbstractions compat to `"0.9 - 0.14"`. The prototype and
qualification notes below give the basis for these changes.

## Normalize floating-point steps

In [`src/core/reflection.jl`](../src/core/reflection.jl), the zero-low-word
branches of one-step and integer-step `nextfloat` and `prevfloat`
store the new low word with `unsafe_double`. Near zero that can produce
a zero high word and a nonzero low word.

```julia
using DoubleFloats
x = nextfloat(zero(Double64))
HILO(x)       # (0.0, nextfloat(0.0))
BigFloat(x)   # DomainError on the audited 2.0-DEV candidate.
```

The exact conversion in [`src/contract/convert.jl`](../src/contract/convert.jl)
computes the exponent span of the words and calls `exponent(0.0)` for
this pair. SphericalFunctions reaches it while building the Wigner
reference values near the pole. Correct the producer so comparisons
and conversion to the word type also receive a normalized pair. A
defensive conversion path for legacy raw pairs can use the low word
directly when the high word is zero if those inputs remain supported.

Replace raw packing with the normalizing pair constructor where the step
can leave the input binade or cross zero. A first prototype used the
constructor in all four affected branches. It passed exact single-step
and one-count checks from both signed zeros for Double16, Double32, and
Double64. The golden corpus changed only the six `nextfloat` and
`prevfloat` subjects, including blocks away from the first near-zero
block. Review each changed input before accepting corpus changes and
benchmark ordinary stepping. Preserve documented special-value behavior
and exercise signed zeros, subnormal and binade boundaries, and integer
counts including zero and negative values. Rerun the SphericalFunctions
Wigner calculator tests.

## Restore exact abstract-integer conversion

Julia 1.13 builds a floating colon range using
`convert(Integer, fld(stop - start, step))` for the length calculation.
`Double64(0):Double64(3)` worked on 1.13.3, whose package-level
`convert` method covered abstract `Integer`. The 2.0 method set covers
concrete integer targets. Base's fallback reaches `Integer(::Double64)`
and throws. CaratheodoryFejerApprox triggers this path in
`blaschke_laurent_coeffs` during precompilation.

Add a method scoped to `DoubleFloat` in
[`src/contract/convert.jl`](../src/contract/convert.jl). The prototype
defined `Integer(x::DoubleFloat)` and returned `Int(x)` inside the
`Int` range or `BigInt(x)` outside it. Both existing conversions
enforce exactness. Preserve that rule for fractional and nonfinite
inputs, which should throw `InexactError`. Keep existing concrete-target
conversion semantics. A conversion method scoped to abstract `Integer`
is sufficient for the range consumer if the constructor API is out of
scope.

Verify exact integers at the machine bounds, large integers with a
nonzero low word, and rejection of fractional and nonfinite values.
Test the two- and three-argument colon forms on Julia 1.12 and 1.13,
including ascending, descending, empty, and non-unit-step ranges.
Check the original CaratheodoryFejerApprox source as well as its
[integer-indexed workaround](downstream.md#caratheodoryfejerapprox).
The original source passed all 262 Julia-only checks with the
prototype and MATLAB removed from the test target. MATLAB and Chebfun
remain prerequisites for its full comparison suite.

## Widen KernelAbstractions compatibility

[`Project.toml`](../Project.toml) now declares

```toml
KernelAbstractions = "0.9 - 0.14"
```

KernelAbstractions 0.9.48 resolved BAT's JLArrays test stack,
GilaElectromagnetics' direct 0.9 dependency, and Maranatha's CUDA 5.11
stack. The [device extension](../ext/DoubleFloatsKernelAbstractionsExt.jl)
loaded and `devicecheck(KernelAbstractions.CPU())` passed on 0.9.48
and the new lower bound 0.9.0. The 0.9.0 environment reported that its
transitive LLVM extension library was unavailable for Julia 1.13.3.

On the RTX 5090, KernelAbstractions 0.9.48 and CUDA 5.11.3 passed the
device probe and all 195 GPU suite checks, including all 77 Float32-only
carrier signatures. The survey used a disposable harness copy adapted to
the older CUDA and GPUCompiler APIs. The standard suite also passed all
195 checks with KernelAbstractions 0.10.9 and CUDA 6.5.1. BAT still needs
updated General compat for Newtrinos, and Maranatha still needs its own
NewtonCotes fix.

## SphericalFunctions harmonic bit identity

The first mismatch at `θ = Double64(7)/10`, `s = ℓ = 1/2`, and
`m = -1/2` has identical half-angle and Wigner wedge inputs. The real
coefficient `c` equals the imaginary part of the complex coefficient.
The real path computes `c*h`. Base's `Complex * Real` method computes
the corresponding component as `h*c`. The current
[`mul_pair_core`](../src/arith/kernels.jl) rounds one cross-product
before fusing the other. Swapping the operands exchanges which product
rounds first. The observed low words are `5.454556515175358e-18` and
`5.4545565151753564e-18`. For this case both outputs were within
`9e-34` absolute error of the 256-bit analytic reference.

A temporary `*(z::Complex{Double64}, x::Double64)` method applying
`real(z)*x` and `imag(z)*x` passed all 3,292 real-harmonic checks.
It changes which operand order is used for complex-first calls and can
make `z*x` differ from `x*z`. For an upstream change with an explicit
bit-commutativity contract, a temporary method ordered finite Double64
operands by magnitude before calling the existing multiplication
wrapper and passed all 3,292 checks. Ordering by signed value still
left 26 failures because changing an operand's sign can change its
position in that order. A production fix can use a sign-invariant
ordering or a symmetric cross-product calculation. Test both
`x*y === y*x` and sign reversal. Keep the same schedule across scalar
and batch paths that promise word identity. Confirm the applicable
arithmetic bound, compare the golden corpus, and benchmark
multiplication and affected callers. If the shared word kernel changes,
rerun the device checks too.

SphericalFunctions can also align its own two expression orders and
retain bit identity without adding a DoubleFloats multiplication
contract. The focused test result establishes a way to restore its
identity check. The full suite still needs the stepping fix above.

## Work outside DoubleFloats

Keep package-specific compatibility updates and environment fixes in
the [downstream runbook](downstream.md). In particular, BAT's General
entry blocks Newtrinos even though the tested BAT source admits DoubleFloats
2. Lehmann passed after updating its own Quadmath bound to 1. The CUDA 3,
CuArrays, older Optim, and SimDNA constraints need coordinated changes in
the dependents. Existing failures reproduced on 1.13.3 and the two
unclassified timeouts provide no confirmed DoubleFloats change to apply.

## Corpus and performance

The update changed 34 golden subjects. The six stepping subjects
changed 120 input results. Each new pair is normalized and represents
the same exact value as the old pair. The other 28 subjects reflect
Double64 multiplication directly or through its callers. The changed
ordinary products checked against an exact rational oracle reached
0.341 working units, within the 1.25-unit bound.

In focused Julia 1.13.3 measurements, ordinary stepping stayed at a
12 ns median and scalar multiplication stayed at 14 ns. Stepping from
zero reached 14–15 ns, up from 12–13 ns. The loop over 1,024 Double64
products rose from 1.86 µs to 2.37 µs. Batch sine, tangent, and complex
exponential rose by 1–3%, and batch complex square rose by 12% in
focused 1,024-element measurements.
