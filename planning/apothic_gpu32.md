# Apothic GPU32

`Double32` for devices that compute only in 32-bit floats. This document
gives the design and the implementation plan for making
`DoubleFloat{Float32}` complete, correct, and fast using `Float32` words
and 32-bit integers alone, so the same code runs on a CPU and on a GPU
that has no `Float64`.

> **Superseded for planning by `gpu32_meld.md`** (2026-11-27). The
> measurements of §1, the defects G-1 to G-8, and the device contract of
> §2 stand and are cited from there. The rulings of §3 were made in the
> form `gpu32_meld.md` §7 gives: D21 is withdrawn, since the device has
> its own carrier, `GPUDouble32`; so §4's "no new type", §10's deletion
> of the `Double32` overrides in G5, and the floor of `2^-102` for a
> flushing device (C7, G-8) no longer hold. Steps G1 to G13 are replaced
> by M0 to M14.

It adds to `apothecary.md` (what 2.0 promises) and `apothic.md` (how the
source is transformed). Where it changes a ruling of those documents, §3
says so and asks for the ruling. The steps of §10 slot into the sequence of
`apoth_completing.md`; §10.1 gives the mapping.

## 0. Reading this document

**Evidence labels.** *Verified*: run on 2026-11-26 on branch `stage1` at
`1e569231`, Julia 1.13.3, CUDA.jl 6.5.1, GPUCompiler 2.24.0, on an NVIDIA
RTX 5090 and an Intel i9-14900K. *Sketch*: written to the design, not run.
*Confirm*: rests on recollection, or on a device not available here. No
Apple, Intel, or AMD GPU was available; every statement about Metal,
oneAPI, AMDGPU, or WebGPU is *confirm*.

**Notation.** `p = 24`, `u = 2^-24`, `ε_D = 4u² = 2^-46` (the working unit
of `Double32`). Errors below are maximum relative errors in units of
`ε_D` against `BigFloat`, on 20,000 points unless stated. "Device IR" is
the LLVM module GPUCompiler produces for a kernel, with every callee in
it.

## 1. What the source does today

### 1.1 On the device (*verified*, CUDA)

Each operation was broadcast over a `CuArray{Double32}`, and its device IR
searched for the type `double`. CUDA has `Float64`, so "uses `Float64`"
still runs there; on a 32-bit-float device it does not compile.

| Outcome | Operations |
|:--|:--|
| Runs, `Float32` only | `+ − * /`, `abs`, `inv`, `sqrt`, `square`, `cube`, `floor`, `ceil`, `trunc`, `==`, `<`, `<=`, `isless`, `isequal`, `min`, `max`, predicates, `exponent`, `significand`, `eps`, `nextfloat`, `hypot`, `rem`, `mod`, `div`, `fld`, `copysign`, `sign`, `clamp`, `abs2`, `ldexp`, `fma`, `muladd`, `modf`, `evalpoly`, `^` with an integer, arithmetic with `Float32`, `Int32`, and integer or float *literals*, `Complex` `*`, `/`, `abs`; `sum`, `prod`, `maximum`, `cumsum`, `sort`, matrix product |
| Runs, uses `Float64` | `cbrt`, `round`, `log`, `log2`, `log10`, `log1p`, `atan`, `asinh` |
| Does not compile | `exp`, `exp2`, `exp10`, `expm1`, `^` with a pair exponent (dynamic call into the MPFR refinement); `sin`, `cos`, `sincos`, `sinpi`, `cospi`, `asin`, `acos`, `atan(y, x)`, `sinh`, `cosh` (`Float128`); `tan`, `cot` (MPFR and `Float128`); `tanh` (dynamic call); `acosh`, `atanh` (an interpolated error message allocates); `csc`, `sec`; `round(Int32, x)`, `trunc(Int32, x)`, `Int32(x)` (`BigFloat`); `Double32(π)`, `π * x` (`BigFloat` at run time); `exp`, `log`, `sqrt` of a complex value |

So arithmetic is usable on a 32-bit device now, and **no elementary
function is**: each one, and every conversion to an integer, reaches
`Float64`, `Float128`, `BigFloat`, or MPFR.

### 1.2 Native `Float32` kernels that already exist

The source holds word-generic kernels that never touch `Float64`, used
today only by `simdmap!` or in a narrow band. Called directly
(*verified*):

| Kernel | Range tested | Device IR | Error, CPU | Error, GPU |
|:--|:--|:--|--:|--:|
| `_mf_mul3` + `_exp2_normal` as `exp` | [−60, 80] | `Float32` only | 1.01 | 1.01 |
| `_exp2_clamped` as `exp2` | [−100, 100] | `Float32` only | 0.95 | does not compile (MPFR refinement) |
| `_unsafe_log2` | [10⁻³, 10³] | `Float32` only | 0.48 | 0.48 |
| `_unsafe_log2` | [0.95, 1.05] | `Float32` only | **1.97** | 1.78 |
| `_double32_batch(sinh)` | \|x\| ≤ 1 | `Float32` only | 0.30 | 0.30 |
| `_double32_batch(tan)` | \|x\| ≤ 0.5 | `Float32` only | 0.25 | 0.28 |
| `_double32_batch(tanh)` | \|x\| ≤ 0.5 | `Float32` only | 0.22 | 0.22 |
| `_double32_batch(atan)` | \|x\| ≤ 1 | `Float32` only | 0.56 | 0.69 |
| `_double32_batch(log1p)` | \|x\| ≤ 1/16 | `Float32` only | 1.14 | 1.14 |
| `sqrt` | [0.01, 100] | `Float32` only | 0.62 | 0.62 |

For comparison, the present scalar functions, which compute in `Float64`
and split the result, measure 0.13: the rounding of a correctly rounded
pair. **The native kernels are within the 2.2 `ε_D` ceiling but are two
to fifteen times less accurate than the `Float64` route.** `log2` near 1
is at the edge of the ceiling and needs work (§6.2).

A sine and cosine kernel written for this document from the package's
own tuple arithmetic (Taylor in `x²`, four double-word and four
single-word coefficients, |x| ≤ π/4) measures 0.35 and 0.37, `Float32`
only, and runs on the device.

### 1.3 Defects found on the way (*verified*)

| # | Defect | Evidence |
|:--|:--|:--|
| G-1 | The operators are 13 to 21 times slower on the device than their own branch-free kernels | §1.4. `+`, `*`, `/` compute with the branch-free kernel, then branch to a guarded kernel if the result is not finite. The branch costs nothing on a CPU and most of the time on the GPU |
| G-2 | CPU and GPU results differ in the last bit | `*` differs on 17% of inputs, `inv` on 29%, `hypot`, `cube`, `^`, complex `/` likewise. The device back end fuses `a*b + c` into one operation where the source wrote two. A product kernel rewritten so that every product feeding a sum is an explicit `fma` gives identical bits on 20,000 of 20,000 |
| G-3 | `trunc`, `floor`, `ceil` are wrong when the high word is an integer of magnitude at least `2^p` and the low word has a fraction | `trunc(Double32(6.18011264f8, -0.863f0))` returns `6.18011264f8`; the value is `618011263.137` and truncates to `618011263`. 1,006 of 20,000 such inputs. The code is generic; `Double64` was right in the one case tried below `2^53` and was not tried above |
| G-4 | `*` returns NaN where the product overflows | `Double32(floatmax(Float32), -5.07f30) * Double32(floatmax(Float32))` is `NaN`; it should be `Inf` |
| G-5 | `+` returns NaN for a finite sum in the top binade | `Double32(-6.634221f37, 2.9f-11) + Double32(floatmax(Float32))` is `NaN`; the sum is about `2.74f38` |
| G-6 | `round` and `cbrt` pull in `Float64` through literals | `copysign(0.5, x)` in `arith/rounding.jl:58`; `_cbrt_rescaled(::Float64, ::Float64)` |
| G-7 | Error messages built by interpolation (`DomainError("$x")`) allocate and do not compile for a device | `acosh`, `atanh`; 17 sites, the same ones as N6 of `apoth_completing.md` |
| G-8 | The `Float32` exponent range leaves little room | Full precision needs a result of at least `floatmin(Float32)·2^24 = 2^-102 ≈ 2.0e-31`. `exp(x)` is below that for `x < −70.7`; the measured error of `exp` on [−80, −64] is 2,498 `ε_D`, from the representation and not the kernel |

### 1.4 Throughput (*verified*, RTX 5090, 2²² elements, 10⁹ elements per second)

| Kernel per element | `Float32` | `Float64` | `Double32`, operators | `Double32`, branch-free kernels |
|:--|--:|--:|--:|--:|
| 64 additions | 272 | 12.1 | 3.1 | **40.2** |
| 64 multiplications | 270 | 12.1 | 3.2 | **67.9** |
| 64 × (`y*x + 1`) | 271 | 12.4 | 1.7 | **28.2** |
| 16 × (divide, add) | 177 | 6.0 | 6.4 | |
| `sqrt` | 336 | 83.9 | 157 | |
| `exp` | 350 | 48.6 | | 75.5 (native) |

The `Float32` column is probably bound by memory and launch time, not
arithmetic; read it as an upper limit. The comparison that matters is the
last three columns. On this device, where `Float64` runs at a small
fraction of `Float32` speed, **branch-free `Double32` arithmetic is two to
six times faster than `Float64`**, and native `exp` and `sqrt` are 1.5 to
1.9 times faster, for 48 bits against 53. On a device with no `Float64`
the comparison is with nothing.

On one CPU thread the picture is the reverse: `exp` through `Float64` runs
254 million per second and the native kernel 67 million.

## 2. The device contract

Code reachable from a public `Double32` method must satisfy all of these.
§9 gives the test for each.

| # | Rule | Why |
|:--|:--|:--|
| C1 | No value, constant, or literal of type `Float64`, `Float128`, or `BigFloat` | The device has none. A bare `0.5` in generic code is a `Float64` |
| C2 | Integers are `Int32` and `UInt32`; `UInt64` only as the product of two `UInt32` | Portable to every device; no 128-bit arithmetic exists on any |
| C3 | No allocation, no dynamic dispatch, no `ccall`, no global that is not a `const` of bits type | GPUCompiler rejects each |
| C4 | Tables are `const` tuples of `Float32` or of pairs, indexed with `@inbounds` | *Verified* on CUDA (`_log2_table`); *confirm* on Metal |
| C5 | A thrown error has a constant message and carries the value as a field | *Verified*: `log` of a negative pair compiles and runs with `DomainError(x[1], "constant text")`; interpolation does not compile |
| C6 | Every product that feeds a sum or difference is written `fma` or `muladd`, or is deliberately a separate rounding and protected (§5.2) | Otherwise the device fuses it and the bits differ from the CPU (G-2) |
| C7 | No reliance on subnormal words | A device may flush them to zero (*confirm* per device). Guarantees are stated at or above `floatmin_full(Double32) = 2^-102` |
| C8 | Rounding is to nearest and no fast-math flag is set on any instruction | Error-free transformations are removed by reassociation. *Confirm* that Metal.jl compiles Julia IR without enabling fast math; §9.4 tests it on the device |
| C9 | Control flow in arithmetic is by `ifelse`; branches are for route selection in elementary functions only | G-1 |

A client's own code must follow one rule that the package cannot enforce:
**literals are written `0.5f0`, not `0.5`.** Today `x * 0.5` on a
`Double32` folds to a `Float32` constant and runs on the device
(*verified*). Under the promotion ruling of apothecary §4.4 (C10 of the
ledger), `Double32 * Float64` becomes `Double64`, and that expression
stops compiling on a 32-bit device. This is the same discipline `Float32`
already demands on a GPU, and the upgrade guide must say it.

## 3. Rulings needed

| # | Question | Recommended | Alternative |
|:--|:--|:--|:--|
| D21 | Which route does scalar `f(::Double32)` take | The native `Float32` route everywhere, CPU included. One definition; CPU and device agree bit for bit (given C6); the device contract is testable on a CPU runner | Keep the `Float64` route on the CPU and install the native one through each device package's method table, in one extension per back end (`DoubleFloatsCUDAExt`, `…MetalExt`, …). Faster and more accurate on the CPU; two definitions; results differ by platform; a new extension for every back end |
| D22 | What the CPU does with the `Float64` route | Keep it as a batch route: `simdmap!(f, y, x)` on a CPU `Vector{Double32}` may take it, flagged `identical = false`. It is four times faster for `exp` and reaches 0.13 `ε_D` | Remove it |
| D23 | Support level of `Double32` (changes D10 and apothecary §9's table) | "Native: `Float32` words only, on every route" | Present: "native on listed routes, otherwise computed in `Double64`" |
| D24 | Domain errors on the device | Kernels are total and return NaN; the `Base` method checks the domain and throws with a constant message (C5). A client who wants NaN on the device calls the public kernel form, `DoubleFloats.nothrow(f)(x)` | Throw only |
| D25 | Results below `floatmin_full` | Tier `sampled`, metric `lattice`, with no claim on a device that flushes subnormals | Emulate gradual underflow in integer arithmetic |

D21 is the decision the rest depends on. The recommended option costs the
CPU a factor of about four in `exp` and `log` and raises their error from
0.13 to about 1; D22 gives that back to a client who asks for it. The
alternative keeps those numbers and gives up reproducibility across
platforms, which apothecary §6.4 promises.

`Double16` is not part of this design. It stays "computed in `Double64`".

## 4. Type and structure

`Double32` stays `DoubleFloat{Float32}`, a subtype of `MultipartFloat` and
so of `AbstractFloat`. It is `isbits`, eight bytes, and stored in a device
array as it is in a `Vector`; `reinterpret(Float32, a)` exposes the words
on the device as on the host. No new type is introduced: a second type
would split every generic method and every client array for no gain that
dispatch on `F` does not already give.

What changes is where the kernels come from.

**Kernels are generic in the word type.** A kernel is written once over
tuples of `F`, and takes its constants from functions of `F`:

```julia
@inline _sin_kernel(r::Tuple{F,F}) where {F} = _sin_poly(r, _sin_coeffs(F), _sin_split(F))
```

`_sin_coeffs(Float32)` and `_sin_coeffs(Float64)` return `const` tuples
built at load time in `BigFloat`, as the package does now; `_sin_split(F)`
returns a `Val` giving how many leading coefficients are pairs. The
degree, the table size, and the split differ per `F`; the algorithm and
its proof do not. `explog.jl` already works this way for `exp2` and
`log2` (`_exp2_poly`, `_exp2_sixteenths(T)`, `_log2_centers(T)`); this
design extends the pattern to every family.

**No `Float32` method names `Float64`.** `elementary/double32.jl`
(`_double32_exact`, `_double32_split`) and the `Double32` half of
`widened.jl` leave the scalar path. Under D22 they become batch routes in
`batch/double32.jl`.

**Routes.** In the terms of apothic §4.4, `routes(f, Double32)` lists
native routes only, and `routes(f, Double32, Batch())` may add the
`Float64` route. The support table of apothecary §9 is generated from
these, so D23 is a consequence and not a sentence in the manual.

**Files.** No new directory. Each family file of apothic §3.1 holds the
kernel once and the constants for both word types. `batch/double32.jl`
keeps the six bounded kernels until each is subsumed by its family's
scalar kernel (they are the same arithmetic over a narrower range).

## 5. Arithmetic

### 5.1 Branch-free operators (G-1, G-4, G-5)

The operator is the branch-free kernel followed by a selection. *Sketch*,
with the measured gain of §1.4 behind it:

```julia
@inline function Base.:*(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F}
    xh, yh = HI(x), HI(y)
    zh, zl = mul_dddd_dd_(HILO(x), HILO(y))
    h0 = xh * yh                                    # what IEEE says for the heads
    ok = isfinite(zh)
    special = !isfinite(xh) | !isfinite(yh) | !isfinite(h0)
    hi = ifelse(ok, zh, ifelse(special, h0, copysign(F(Inf), h0)))
    return unsafe_double(F, hi, ifelse(ok, zl, zero(F)))
end
```

Checked against the present operators on a 422 × 422 grid of special,
extreme, and random values: `*` differs on 203 pairs and `+` on 3, and in
the cases examined **the present operator is the one that is wrong**
(G-4). The selection is not yet right either: for G-5 it returns `Inf`
where the sum is finite, because the kernel overflows internally in the
top binade. Two ways to close that, to be chosen by measurement:

1. Scale by a power of two when a head is above `floatmax/4`:
   `s = ifelse(big, F(0.5), one(F))`, run the kernel on `s·x`, `s·y`,
   multiply the result by `1/s`. Exact, branch-free, four multiplications.
2. Reorder the kernel's error-free sums so that no intermediate exceeds
   the result.

The acceptance test is the grid: every finite true result is returned to
within the kernel's bound, every overflow is a signed infinity, NaN
appears only where IEEE arithmetic on the exact values gives NaN.

This is a `fix`, for all three pair types, and it changes `Double64` too
(G-4 and G-5 are in generic code). Benchmark the CPU: the selection must
not cost more than the branch it replaces.

### 5.2 Contraction (G-2)

The device back end may fuse `a*b + c`. The source must leave it nothing
to decide.

- A product whose rounding error is wanted is `p = a*b; e = fma(a, b, -p)`.
  Fusion cannot touch it: `p` has two uses.
- A product that is only added is written `fma(a, b, c)` or `muladd`.
- Two cross terms are `fma(xl, yh, xh*yl)`: the bare product is an
  operand of an `fma`, where nothing more can be fused.
- A sum of two products that must **not** be fused (none is known in the
  kernels; if one is found) is protected by giving the product a second
  use, or by an opaque identity.

`mul_dddd_dd` at `arith/kernels.jl:298` has `t1 = xhi*ylo; t2 = xlo*yhi;
t = t1 + t2`, which is the pattern that differs on the device. Rewritten
as above it agreed on all 20,000 inputs, with error 0.78 against 0.65
(both far inside the bound; the difference is one sample).

This changes CPU bits for every kernel that is rewritten, so each is a
`fix` with a corpus change for `Double32`, and for `Double64` too where
the kernel is shared. The alternative for `Double64` is to leave its
kernels alone and give `Float32` its own; that doubles the arithmetic
source and is not recommended. Property P-CONTRACT of §9 finds the sites.

### 5.3 Rounding and integers (G-3, G-6)

- `trunc`, `floor`, `ceil`: when the high word is an integer, the result
  is the high word plus the same function of the low word, renormalized.
  The present code handles that case only below `2^p`. Add structured
  points at and above `2^p` to the conformance suite first.
- `round`: the tie-to-even body of `apoth_completing.md` step 8 has no
  `Float64` in it; adopting it removes G-6 for `round`.
- Integer conversion, replacing the `BigFloat` path (*sketch*; an earlier
  form of this was *verified* correct wherever `trunc` is):

  ```julia
  function Base.trunc(::Type{Int32}, x::Double32)
      t = trunc(x)                       # a pair with integer value
      abs(HI(t)) < 2.1474836f9 || throw(InexactError(:trunc, Int32, x))
      return unsafe_trunc(Int32, HI(t)) + unsafe_trunc(Int32, LO(t))
  end
  ```

  The range test must be exact at `±2^31`; write it on the pair, and test
  both sides. `Int64` from `Float32` words is the same with `Int64`.
- `cbrt`: Newton on the pair from a `Float32` starting value, with the
  rescaling done by `_uldexp` on `Float32`; no `Float64` method.

### 5.4 Constants

`Double32(π)` and `π * x` reach `BigFloat` at run time. Make the
conversion a compile-time constant (*verified*: device IR is `Float32`
only, value error 0.08):

```julia
@generated function DoubleFloat{F}(::Irrational{S}) where {F<:IEEEFloat,S}
    b = BigFloat(Irrational{S}(); precision = 4 * precision(F) + 64)
    hi = F(b); lo = F(b - hi)
    :(unsafe_double($F, $hi, $lo))
end
```

This is the one generated function in the design. Step 2 of
`apoth_completing.md` gives the same conversion as an ordinary method;
use this body there. The words must pass the normalization check of that
step (the half-unit case).

## 6. Elementary functions

For each family: the kernel, the constants it needs for `Float32`, what
exists, and the target. Every target is the 2.2 `ε_D` ceiling; the aim
column is what the prototype or the existing kernel suggests is reachable.

### 6.1 Exponentials

| Function | Design | Exists | Aim |
|:--|:--|:--|--:|
| `exp2` | `k = round(16·hi)`, reduced argument by an exact subtraction, degree-8 polynomial with five double-word coefficients, table of sixteen `2^(i/16)` pairs, scale by `2^(k÷16)` | `_exp2_normal`, complete | 1.0 |
| `exp`, `exp10` | Multiply by a three-word `log2(e)` or `log2(10)`, then `exp2` | `_mf_mul3`, `_log2_e3(Float32)`, complete; 1.01 measured | 1.0 |
| `expm1` | \|x\| ≤ 0.5: `2t/(1 − t)` with `t = tanh(x/2)` from the `tanh` kernel. Otherwise `exp(x) − 1` in pair arithmetic | `tanh` kernel for \|x\| ≤ 0.5 | 1.5 |
| Edges | Results below `2^-102`: scale the argument split so the polynomial result is normal, then apply the power of two in two exact steps; tier `sampled`, metric `lattice` (D25). Overflow above `ln(floatmax)`: `Inf` | `_exp2_reduced`, `_exp2_scale` exist; they call `_exp_subnormal_refine`, which is MPFR and must not be reachable for `Float32` | |

The MPFR refinement exists to make subnormal results correctly rounded.
For `Double32` that is given up (D25): the lattice step is `2^-149` and
the result is within a stated number of steps.

### 6.2 Logarithms

| Function | Design | Exists | Aim |
|:--|:--|:--|--:|
| `log2` | Exponent split, table of centres, `t = (m − c)/(m + c)`, odd polynomial in `t`; a direct path near 1 | `_unsafe_log2`, complete; 0.48, but **1.97 near 1** | 1.0 |
| `log`, `log10` | `log2(x)` times a three-word `ln 2` or `log10(2)` | Constants `_ln_2(Float32)`, `_log10_2(Float32)` are two-word; add the third | 1.0 |
| `log1p` | \|x\| ≤ 1/16: `2·atanh(x/(2 + x))` series. Otherwise `log` of the pair `1 + x` formed by `two_sum` | Batch kernel, 1.14 | 1.2 |

The direct path of `log2` near 1 (`_log2_direct`) divides, squares, and
runs `_log2_poly_wide` with two double-word coefficients. At 1.97 it is
the weakest kernel measured. First find which step loses: evaluate the
division, the polynomial, and the final product each against `BigFloat`.
Likely remedies are one more double-word coefficient or computing
`log1p(x − 1)` there with the `log1p` kernel.

### 6.3 Sine, cosine, tangent

**Kernel** on `|r| ≤ π/4` (*verified* at 0.35 and 0.37):

```julia
@inline function _sin_kernel(r::Tuple{F,F}) where {F}
    z = square_dd_dd_(r)
    t = _tail(z[1], _sin_coeffs(F))          # single-word Horner, terms z⁵ … z⁸
    p = _horner_step_dd(c4, t, z); p = _horner_step_dd(c3, p, z)
    p = _horner_step_dd(c2, p, z); p = _horner_step_dd(c1, p, z)
    return add_dddd_dd_(r, mul_dddd_dd_(mul_dddd_dd_(r, z), p))
end
```

with `c_k = (−1)^k/(2k+1)!` as pairs. Cosine is the same shape,
`1 + z·p`. A coefficient is a pair when its term's weight relative to the
result exceeds `2^-24`; for `Float32` on this interval that is the first
four. A table of sine and cosine at multiples of `π/32` would shorten the
polynomial at the cost of two pair products; measure before adopting.

**Reduction** `x = k·(π/2) + r`, `|r| ≤ π/4`. Three bands, by the head.

| Band | Method | Needs |
|:--|:--|:--|
| \|x\| ≤ π/4 | None | |
| \|x\| < 2¹⁵ | `k = round(hi · 2/π)`, exact in `Float32`. `r = x − k·P` with `P = π/2` in six `Float32` words. Each `k·Pᵢ` is formed exactly by `two_prod`; the terms are summed into three words with the generic `add333` and `three_sum` of `constants/triple.jl`, then rounded to a pair | Six-word `π/2`; `2/π` to one word |
| \|x\| ≥ 2¹⁵ | Payne–Hanek on each word separately. For a `Float32` word `m·2^e`, select from a table of `2/π` as `UInt32` limbs the 128 bits that matter for `e`, multiply by the 24-bit `m` with `UInt32 × UInt32 → UInt64`, take two integer bits as `k` and 96 fraction bits as three `Float32` words. Add the two words' results, reduce once more if the sum leaves \[−1/2, 1/2\], multiply by a three-word `π/2` | `2/π` to `128 + 149 + 128` bits: thirteen `UInt32` limbs |

*Sketch*, all of it. How many bits of `π/2` the middle band needs is
`48` for the result, plus `15` for `k`, plus the worst cancellation. For
pairs whose low word is within 48 bits of the high word the worst
cancellation should be near 50 bits, by the argument that gives 62 for
`Float64`; **find the actual worst case by continued fractions of `π/2`
over the 48-bit lattice** before fixing the word count. A pair with a far
low word is a longer number and can cancel further; such inputs take the
Payne–Hanek band whatever their magnitude, or the route states the
precondition "low word within 48 bits".

`tan`: the existing kernel for `|x| ≤ 0.5`; otherwise `sin/cos` from one
reduction, with `cot` for `r` near `±π/4` so the divisor is the larger.

`sinpi`, `cospi`: the exact reduction of apothic §4.6, which is `rem` by 2
on the head and a rounding, all exact in `Float32`; then `π·r` with a
three-word `π` and the kernels. No Payne–Hanek. This is the route to
recommend to device clients whose angles are in turns.

### 6.4 Inverse trigonometric

| Function | Design | Exists |
|:--|:--|:--|
| `atan(x)` | \|x\| ≤ 1: table of `atan(i/16)`, argument `(x − c)/(1 + x·c)`, short odd polynomial. \|x\| > 1: `±π/2 − atan(1/x)` with two-word `π/2` | Batch kernel for \|x\| ≤ 1, 0.56 to 0.69 |
| `asin(x)` | `atan(x / sqrt((1 − x)(1 + x)))`, the two factors formed exactly; \|x\| ≤ 1/2 may use a direct series | `sqrt` and `atan` kernels |
| `acos(x)` | `π/2 − asin(x)` for \|x\| ≤ 1/2; `2·atan(sqrt((1 − x)/(1 + x)))` otherwise | Same |
| `atan(y, x)` | Quotient of the smaller by the larger, `atan`, quadrant correction; the sixteen special cases by `ifelse` | Same |

These are the candidates of W4.3 and W4.4 with `Float32` words. They need
no `Float128` and pass or fail the same gate.

### 6.5 Hyperbolic and inverse hyperbolic

| Function | Design | Exists |
|:--|:--|:--|
| `sinh` | \|x\| ≤ 1: odd Taylor kernel. Otherwise `(e − 1/e)/2` with `e = exp(x)`; above 89 form `exp(x − ln 2)` | Batch kernel, 0.30 |
| `cosh` | `(e + 1/e)/2`; near 0 it needs no special path | |
| `tanh` | \|x\| ≤ 0.5: the tangent-style kernel. Otherwise `1 − 2/(exp(2x) + 1)`; ±1 beyond 17 | Batch kernel, 0.22 |
| `asinh`, `acosh`, `atanh` | The `log` and `log1p` forms in pair arithmetic, each with its small-argument series | `log`, `log1p` |

### 6.6 Powers and complex

`x^y` with a pair exponent is `exp2(y · log2(x))`. The product must be
accurate to `2^-46` *absolutely* in the exponent, which for results near
`2^127` means `log2(x)` to about 56 bits. `_unsafe_log2` must therefore
return a third word for this caller (the error term it already discards
in its last sum). *Sketch*; this is the one family where a pair is not
enough, and the reason `^` is last.

Complex functions are compositions of the above. The methods that go
through `ComplexF128` (`sqrt`) or fail (`exp`, `log`) become the generic
compositions; they need nothing new.

## 7. Performance

| Lever | Expected gain | Basis |
|:--|:--|:--|
| Branch-free operators (§5.1) | 13× to 21× on the device for arithmetic chains | *Verified* by calling the kernels directly |
| Native elementary routes | From "does not compile" to faster than `Float64` on a device that has it | `exp` 75.5 against 48.6 |
| Single-word tails in polynomials | Roughly halves polynomial cost | Already used in `_exp2_poly_tail` |
| `ifelse` for the two-way choices inside a route; a real branch only between routes | Avoids divergence within a warp | Design rule C9 |
| Structure-of-arrays storage | Unknown | Not measured; `StructArrays` works with any `isbits` struct. Measure before recommending |

Targets, to be held by a device benchmark job:

1. `+`, `*`, `/` on the device within 10% of the branch-free kernels.
2. No `Double32` elementary function slower than three times its
   `Float64` counterpart on a device that has `Float64`.
3. On the CPU, scalar `Double32` arithmetic not slower than before; the
   elementary functions' CPU cost under D21 stated per function in the
   upgrade guide.

The CPU number that stands out is the Horner step at about 10 ns. It is
not a device matter, but it suggests the CPU operators also pay for their
guard; measure after §5.1.

## 8. Edge behaviour

| Case | Rule |
|:--|:--|
| NaN, ±Inf, ±0 in | As `Base` for `Float32`, selected by `ifelse` at the end of the kernel (as `_log_special` does) |
| Result below `2^-102` | D25 |
| Result subnormal on a flushing device | Not specified; the backend acceptance kernel (§9.4) reports whether the device flushes |
| Domain error | D24 |
| Overflow | Signed infinity, never NaN (§5.1) |

## 9. Tests

### 9.1 P-F32: nothing wider than a `Float32` (C1 to C3)

For every method `f(::Double32, …)` in the public surface: compile it
with GPUCompiler and assert that the module contains no `double`,
`fp128`, or `x86_fp80` type and that validation passes (no dynamic call,
no allocation, no foreign call). The subjects come from `methods` on the
public names, as the route suite's do.

Text search of CPU IR does not work: it gave false positives on every
function (*verified*; the wrapper mentions `i64` and the collector).
Whether GPUCompiler can compile for a GPU target on a runner with no GPU
is *confirm*; if not, the fallback is a walk over `code_typed` that
rejects any statement of type `Float64` or `BigFloat`, any `:foreigncall`,
and any unresolved call, descending into every callee.

### 9.2 P-CONTRACT: nothing left to fuse (C6)

On the optimized CPU IR of each tuple kernel, with LLVM.jl: no `fmul`
whose only use is an `fadd` or `fsub`. *Sketch.* It is a lint; its
confirmation is P-DEVICE.

### 9.3 P-DEVICE: the device returns the CPU's bits

On each available back end, for every route and the corpus inputs of the
golden suite: `Array(f.(device(x))) === f.(x)`, compared as words. On a
device that flushes subnormals, restricted to results at or above
`floatmin_full`.

### 9.4 Backend acceptance kernel

A dozen lines a client can run on a new device, shipped as
`DoubleFloats.devicecheck(ArrayType)`:

1. `two_sum` and `two_prod` are exact on a thousand pairs (catches fast
   math and a non-fused `fma`).
2. `fma(a, b, -a*b)` equals the rounding error of the product.
3. Subnormals: kept or flushed.
4. A table lookup and a constant-message throw compile.

It returns a named tuple; P-DEVICE reads item 3.

### 9.5 Accuracy

The route properties of apothecary §7.3 at the sample sizes of D13, with
the reference `exactbig` and the unit `2^-46`. Structured points: both
sides of every route boundary; the neighbours of `k·π/2` found for §6.3;
the top binade; results on both sides of `2^-102`.

### 9.6 Continuous integration

| Job | Runs | Where |
|:--|:--|:--|
| P-F32, P-CONTRACT, accuracy | Every pull request | Hosted CPU runners |
| P-DEVICE, CUDA | Scheduled and on release candidates | A runner with an NVIDIA GPU (*confirm* which: JuliaGPU's Buildkite, or self-hosted) |
| P-DEVICE, Metal | Same | Apple silicon (*confirm* that hosted macOS runners expose Metal to Metal.jl) |

CUDA, Metal, and GPUCompiler are test dependencies only, in a separate
`test/gpu/Project.toml`, so the package and its ordinary tests never load
them.

## 10. Implementation plan

Steps follow the loop of `apoth_completing.md` §1. Each `fix` changes
`Double32` corpus subjects; where the kernel is shared, `Double64` too,
and the step says so.

### 10.1 Where the steps go

| Step | Subject | With `apoth_completing.md` |
|:--|:--|:--|
| G1 | Harness: P-F32, device suite, acceptance kernel | Before its step 8; needs no source change |
| G2 | Arithmetic hygiene: literals, `trunc`/`floor`/`ceil`, integer conversion, `cbrt`, constant messages, constants | With steps 8, 9, 14 and the `Irrational` method of step 2 |
| G3 | Branch-free operators | After step 4 (comparison), before Gate 1 |
| G4 | Contraction closure of `arith/kernels.jl` | With step 22 (the arithmetic audit) |
| G5–G11 | Native families | They are the `double32` sub-step of step 24, done family by family alongside the `Double64` conversion |
| G12 | The `Float64` route as a batch route | Step 25 |
| G13 | Device CI, manual page, generated support table | Step 27 and the docs work |

### G1 — Harness

- **Commits:** `add`.
- **Work.** `test/gpu/`: the survey of §1.1 as a test that records, per
  public method, one of *native*, *uses Float64*, *does not compile*, in
  a file `test/gpu/status.txt` kept like `broken.txt`: a method may only
  move toward *native*. `DoubleFloats.devicecheck`.
- **Done.** The file reproduces the table of §1.1.

### G2 — Arithmetic hygiene

- **Resolves:** G-3, G-6, G-7; the `BigFloat` integer conversions; §5.4.
- **Commits:** `add` (properties), `fix` per item.
- **Test first.** `trunc`, `floor`, `ceil` at high words in
  `[2^p, 2^(2p)]` with fractional low words of both signs, for the three
  types, against `BigFloat`. `trunc(Int32, x)` on both sides of `±2^31`.
  `Double32(π)` equal to the nearest pair.
- **Corpus.** `trunc`, `floor`, `ceil` on large arguments (all types);
  `cbrt` for `Double32`.
- **Review.** Search for bare float literals in every file a `Double32`
  method can reach: `grep -nE '[^0-9a-zA-Z_.][0-9]+\.[0-9]*(e-?[0-9]+)?[^0-9f]' src`
  finds candidates; P-F32 is the judge.
- **Done.** `status.txt`: `round`, `cbrt`, `trunc(Int32, ·)`,
  `round(Int32, ·)`, `Double32(π)` are *native*.

### G3 — Branch-free operators

- **Resolves:** G-1, G-4, G-5.
- **Commits:** `add` (the grid test, with present failures keyed broken),
  `fix`.
- **Design.** §5.1, for `+`, `−`, `*`, `/`, `inv`, `square`, and the mixed
  forms with a single word.
- **Corpus.** Changes only where the old result was NaN and the new is
  finite or infinite, on all three types.
- **Review.** `@code_llvm` of `+` on `Double32` has no `br`. CPU
  benchmark ratio at most 1.05 for arithmetic subjects. Device
  throughput reaches target 1 of §7.
- **Done.** The grid passes; the device benchmark shows the gain.

### G4 — Contraction closure

- **Resolves:** G-2.
- **Commits:** `add` (P-CONTRACT, failing kernels listed), `fix` per
  kernel.
- **Work.** Rewrite each tuple kernel by the rules of §5.2, starting with
  `mul_dddd_dd`, `mul_dddd_dd_`, `unsafe_inv_dd_dd_`, `cube_dd_dd`,
  `_horner_step_dd`, `hypot`. Each rewritten kernel is re-audited against
  its cited algorithm (step 22): an `fma` in place of a product and a sum
  changes the error analysis, usually in the kernel's favour, but the
  citation must say what is implemented.
- **Corpus.** Every arithmetic subject that uses a rewritten kernel, all
  types. This is the widest corpus change in the plan after text; do it
  in one pull request per kernel so each diff is attributable.
- **Done.** P-CONTRACT lists nothing; P-DEVICE passes for arithmetic on
  CUDA.

### G5 — Exponentials

- **Design.** §6.1. `exp`, `exp2`, `exp10` for `Double32` call the
  generic methods already at `explog.jl:472–520`; delete the `Double32`
  override at line 496 and the `_double32_exact` branch at line 477. Give
  `Float32` an edge route with no MPFR.
- **Test first.** Accuracy on [−70, 88] at the ceiling; `exp(0) === 1`;
  monotone across each route boundary; P-F32.
- **Corpus.** Every `Double32` exponential subject.
- **NEWS.** "`Double32` exponentials are computed in `Float32` words.
  Results differ from 1.x in the last bits; the error bound is 2.2
  units, where 1.x reached 0.13 by using `Float64`."
- **Done.** *native* in `status.txt`; error at most 1.5.

### G6 — Logarithms

- **Design.** §6.2. Diagnose the near-1 path first; do not ship `log2` at
  1.97.
- **Test first.** `log2(2^k) === k` exactly; arguments within `2^-20` of
  1 on both sides; subnormal heads; P-SEAM at 15/16 and 17/16.
- **Done.** Error at most 1.2 on every route.

### G7 — Sine, cosine, tangent

- **Design.** §6.3. Order: kernel (prototype exists); the six-word
  `π/2` and the worst-case search; the middle band; Payne–Hanek; `tan`.
- **Test first.** The worst cases from the search as named tests;
  10⁶ random points per band; arguments at `2^k` for every `k` to 127;
  `sin(-x) === -sin(x)`.
- **Review.** The reduction is the largest piece of new numerical code
  in the plan. A second implementation in `BigFloat`, kept in the test
  suite, is the reference for `k` and `r` separately, so a wrong
  quadrant and an inaccurate remainder are told apart.
- **Done.** Error at most 1.0 for `|x| < 2^15` and at most 2.2 above.

### G8 — `sinpi`, `cospi`

- **Design.** Apothic §4.6 with `Float32` words. Shares W4.2.
- **Done.** Exact zeros and signs; error at most 1.0 for every argument.

### G9 — Inverse trigonometric

- **Design.** §6.4. Shares W4.3 and W4.4 and their gate.
- **Test first.** `asin` and `acos` within `2^-40` of ±1; the sixteen
  special cases of `atan(y, x)`.

### G10 — Hyperbolic and inverse hyperbolic

- **Design.** §6.5.
- **Test first.** P-SEAM where the series meets the `exp` form;
  `tanh` saturating to ±1 exactly.

### G11 — Powers and complex

- **Design.** §6.6. Needs the three-word `log2`.
- **Test first.** `x^y` with the result near `floatmax` and near
  `2^-102`; integer `y` agreeing with repeated multiplication to the
  bound.

### G12 — The `Float64` route as a batch route (D22)

- **Commits:** `move`.
- **Work.** `_double32_exact` and `_double32_split` become the kernel of
  a batch route with `identical = false`, admitted on the ranges of
  `_double32_range`. `simdmap!` on a CPU vector takes it; nothing on a
  device does, since `simdmap!` is CPU machinery.
- **Done.** `simdmap!(exp, y, x)` for `Double32` returns what scalar
  `exp` returned in 1.13, proved by the batch corpus subjects.

### G13 — Device CI and documentation

- The jobs of §9.6. A manual page "`Double32` on a GPU": the literal
  rule; `sinpi` over `sin` for angles in turns; the `2^-102` threshold;
  what `devicecheck` reports; throughput on the tested devices with
  provenance. The support table of apothecary §9 regenerated.

## 11. Risks

| Risk | Step | Answer |
|:--|:--|:--|
| A device compiles with fast math or without a fused `fma` | G1 | `devicecheck` fails loudly; the manual lists tested devices |
| P-F32 cannot run without a GPU | G1 | The `code_typed` walk |
| Contraction closure changes `Double64` bits across the corpus | G4 | One kernel per pull request; or the stated alternative of separate `Float32` kernels |
| Trig reduction needs more words than estimated | G7 | The worst-case search comes before the implementation |
| Native routes are slower on the CPU than 1.x | G5, G6 | D22; per-function cost in the upgrade guide |
| `log2` near 1 cannot be brought under 1.2 with pairs | G6 | Route it through the `log1p` kernel; if that fails, state 2.2 as its bound |
| Promotion makes `x * 0.5` a `Double64` on the device | apoth step 12 | The upgrade guide and the GPU page; P-F32 cannot see client code |
| No Metal device was tested | all | Every Metal statement here is *confirm*; G13 is not done until one is |

## 12. What was run for this document

| Claim | Result |
|:--|:--|
| Survey of about 100 operations on CUDA | §1.1 |
| Native kernels called directly | §1.2 |
| Prototype sine and cosine kernels, `Float32` only | 0.35 and 0.37; run on the device |
| Contraction as the cause of CPU/GPU differences | Explicit-`fma` product: 20,000 of 20,000 identical; package product: 16,642 |
| Compile-time `Irrational` constant | `Float32` only in device IR; value error 0.08 |
| Branch-free kernels against operators, device throughput | §1.4 |
| Branch-free selection against present operators | 422² grid: `+` differs on 3, `*` on 203, `/` on 483 (the last by the sign of a zero low word in the cases examined). The present operators return NaN on overflow |
| `trunc` on large pairs | Wrong on 1,006 of 20,000 `Double32` inputs |
| `Float64` literal in device code | `x * 0.5` folds to `Float32`; no `double` in the IR |
| Reductions and linear algebra on `CuArray{Double32}` | `sum`, `prod`, `maximum`, `cumsum`, `sort`, 64×64 product all run |

Not run: any device but one NVIDIA GPU; the top-binade scaling of §5.1;
the reduction of §6.3 and its worst-case search; every kernel of §6.4 to
§6.6 beyond the bounded batch kernels; P-CONTRACT; whether GPUCompiler
compiles for a GPU target without a GPU; structure-of-arrays storage;
`Double64` under the branch-free operators and the contraction rewrite.
