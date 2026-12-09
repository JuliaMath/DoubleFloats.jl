# DoubleFloats changes for downstream compatibility

The [downstream runbook](downstream.md) covers package releases, environment
setup, and changes owned by each dependent. DoubleFloats commit
`58442f75` addresses the following package-side issues.

| Affected package | DoubleFloats change | Verified result |
|:--|:--|:--|
| SphericalFunctions | Normalize `nextfloat` and `prevfloat` results and make finite Double64 multiplication independent of operand order (first by ordering operands by magnitude; since replaced by the symmetric kernel described below). | All 9,466 targeted harmonic and Wigner checks passed. |
| CaratheodoryFejerApprox | Restore exact conversion to abstract `Integer`. | The original downstream source passed all 262 Julia-only checks. |
| BAT, GilaElectromagnetics, Maranatha | Admit KernelAbstractions 0.9 in compat. | All three test environments resolved with 0.9.48 in a resolver probe. The CUDA 5.11.3 suite passed on 0.9.48. |

## Normalize floating-point steps

In [`src/core/reflection.jl`](../src/core/reflection.jl), the one-step
and integer-step methods normalize a new pair when the rounded high word
changes. A zero count returns the value it received.

```julia
using DoubleFloats
x = nextfloat(zero(Double64))
@assert HILO(x) == (nextfloat(0.0), 0.0)
@assert BigFloat(x) == BigFloat(nextfloat(0.0))
```

SphericalFunctions uses this conversion while building Wigner reference
values near a pole. The stepping checks cover both directions from signed
zero and the subnormal boundary for all three host pair types.

## Restore exact abstract-integer conversion

Julia 1.13 computes the length of a floating colon range using
`convert(Integer, fld(stop - start, step))`. In
[`src/contract/convert.jl`](../src/contract/convert.jl),
`Integer(x::DoubleFloat)` returns `Int(x)` when it fits and `BigInt(x)`
otherwise. Both conversions require an exact integer and throw
`InexactError` for fractional and nonfinite inputs.

`Double64(0):Double64(3)` uses this conversion, as does the floating
range in CaratheodoryFejerApprox's `blaschke_laurent_coeffs`. Its full
comparison suite also needs MATLAB and Chebfun.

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

In the downstream audit, the first mismatch at `θ = Double64(7)/10`, `s = ℓ = 1/2`, and
`m = -1/2` has identical half-angle and Wigner wedge inputs. The real
coefficient `c` equals the imaginary part of the complex coefficient.
The real path computes `c*h`. Base's `Complex * Real` method computes
the corresponding component as `h*c`. The
[`mul_pair_core`](../src/arith/kernels.jl) of that time rounded one
cross-product before fusing the other. Swapping the operands exchanges which product
rounds first. The observed low words are `5.454556515175358e-18` and
`5.4545565151753564e-18`. For this case both outputs were within
`9e-34` absolute error of the 256-bit analytic reference.

DoubleFloats now computes the cross term in both operand orders and
takes the mean, so the product is the same if callers swap or negate
operands, for every word type and with no ordering step. Batch kernels
that need to match scalar products call the same kernel.
The hypotenuse batch keeps the fixed product order of its scalar
word kernel.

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
