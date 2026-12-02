# GPU32 meld

Two-word `Float32` arithmetic for devices that compute only in 32-bit
floats: one development, drawn from four documents.

| Source | What it is | Kept from it |
|:--|:--|:--|
| `apothic.md` | The method of the 2.0 transformation | Commit kinds, the golden corpus, test first, layers and the layering lint, `Route` records, the definition of done |
| `apothic_gpu32.md` | Audit on a CUDA device, design on the existing type | The measurements, defects G-1 to G-8, the device contract C1 to C9, word-generic kernels, the contraction rules, `devicecheck`, the survey kept as a ratchet file |
| `gpu32.md` | Design on a new type | `GPUDouble32`, the value set and its canonical form, total IEEE-style results, the packing rule, offline-generated constants, the 576-bit reduction and its certificate, the endpoint-safe inverse and hyperbolic forms |
| `gpu32_gpt.md` | Review of both | Three tiers of arithmetic path, guards derived per schedule, the class certificate for trigonometry, exact oracles on the host first, two performance baselines, the cold-code and divergence budgets |

Where the sources disagree, §1.2 gives the resolution and the reason. This
document supersedes the three GPU documents for planning; they remain the
record of their evidence.

**Standing.** Rulings D21 to D29 were made on 2026-11-27, each at the
option this document recommended, and D30 and D31 the same day: the
device carrier gates 2.0, and it has a string macro (§7). They are recorded in apothecary §2 (R9, R10).
What is described below is the design, not a proposal.

## 0. Reading this document

**Order.** §1 is the synthesis in brief. §2 is the abstraction: seven
levels, each with an interface and an invariant, none of them naming a
device. §3 is the concretion: for each level, the definitions, constants,
schedules, and numbers. §4 is verification, §5 performance, §6 the plan.

**Evidence labels.** *Verified*: run on 2026-11-26, Julia 1.13.3, on an
Intel i9-14900K and an NVIDIA RTX 5090 with CUDA.jl 6.5.1. *Carried*:
measured for an earlier document and not rerun. *Derived*: follows by
argument from stated facts; not run. *Sketch*: design, not run.
*Confirm*: rests on a device or a document not checked here. No Metal,
oneAPI, or AMD device was available. Every statement about them is
*confirm*.

**Notation.** `p = 24`. `u = 2^-24`. `U = 2^-46`, the working unit
(`ε_D` in the earlier documents). `δ = 2^-149`, the least positive
`Float32`. `B = 2^128 − 2^103`, the overflow midpoint. `M = B − 2^79`,
the largest finite pair, `(floatmax(Float32), prevfloat(2f0^103))`.
Errors are relative, in units of `U`, against `BigFloat`.

## 1. The synthesis in brief

### 1.1 The ladder

```
L6  Arrays and back ends   typed transfer, devicecheck, optional extension
L5  Carriers               Double32 (host)      GPUDouble32 (device)
L4  Semantics              specials table, domain policy, ranges, Route records
L3  Reduced kernels        one evaluator and one reducer per family, on words
L2  Pair algebra           value set, core schedules, total operations, packing
L1  Word algebra           error-free transformations on Float32
L0  Machine model          what a device must do, observed by a probe
```

A level uses only the levels below it. Levels 0 to 3 name no carrier
type and no device. Level 4 is data. Level 5 is one line per method.
Level 6 is the only place a back end is named.

The single most consequential fact, *verified* in §5: **the same
operation has two schedules with identical bits, and each is right for
one target.** A select-only schedule is steady on the device and about
40% slower than today on the CPU. A guarded schedule is 10 to 50% faster
than today on the CPU and collapses on the device when lanes diverge. The carrier
chooses the schedule. The numbers do not change.

### 1.2 Disagreements and their resolution

| Question | `apothic_gpu32` | `gpu32`, `gpu32_gpt` | Meld | Reason |
|:--|:--|:--|:--|:--|
| Type | Keep `Double32` only | New `GPUDouble32 <: MultipartFloat` | **Both carriers over one word layer.** `GPUDouble32` is the device carrier | The contracts cannot share a type: one throws and promotes to `Double64`, the other is total and never widens. And the schedules differ by target (§5). The objection to a second type, duplicated methods, is met by level 3: kernels are written once on words |
| Scalar route of `Double32` (D21) | Native everywhere; CPU loses 4× and goes from 0.13 to about 1 unit | Leave `Double32` alone | **`Double32` keeps its routes.** Its arithmetic takes the shared word layer; its elementary functions keep the `Float64` route on the host | D21's cost was the price of one type. With two carriers nobody pays it |
| Arithmetic control flow | `ifelse` only (C9) | Fast path, scaled path, exact path, by guard | **Per carrier.** Device: select-only, with the scaled form folded in. Host: guarded. Same bits | §5: guarded is 2.3 to 22 on the device depending on data; select-only is 11 to 38 |
| Subnormals | No claim below `2^-102` (C7) | Guards, scaled mantissas, integer packing on the device | **A floor that depends on the device, measured.** `2^-102` with gradual underflow, `2^-78` when the device flushes. Below it a lattice bound. Exact packing below the floor is a host oracle now and a device option later (ruling D27) | §3.0: flush emulation shows the `2^-102` floor is wrong for a flushing device. The exact integer paths are cold code, and cold code is what costs on the device |
| Class at the extremes | Overflow gives a signed infinity | Exact plateau `[M, B)`, exact zero rounding | **Exact class for operations declared exact; either neighbour admitted within `8U` of a threshold for bounded ones** | A bounded operation cannot decide a threshold more finely than its bound without the exact path |
| Constants | Built at load in `BigFloat`; one `@generated` method | Generated offline, bit patterns checked in | **Offline for tables, coefficients, thresholds. `@generated` kept for `Irrational`** | Certificates run in the generator; diffs are reviewable; nothing wide exists at load. The `Irrational` method is compile-time on the host and covers client irrationals |
| Integers in kernels | `Int32`, `UInt32`, `UInt64` as a product | 16-bit partial products, 32-bit carries | **`UInt32` with 16-bit partial products is the baseline.** A 64-bit product is admitted where the probe reports it and a benchmark justifies it | Portability first; *confirm* 64-bit integers on Metal |
| Cody–Waite band | `|x| < 2^15`, six words of `π/2` | `|x| < 2^12`, admitted by certificate | **The bound is an output of the worst-case search**, not an input | Both numbers are estimates |
| `asin`, `acos` | `atan(x / sqrt((1−x)(1+x)))`, `π/2 − asin` | `atan(y, sqrt((1−y)(1+y)))` and its reverse | **The two-argument form** | No division by a vanishing root; accurate at both endpoints |
| First device | CUDA measured | Metal first, CUDA as control | **Metal qualifies the release; CUDA is the control and the development device** | Only a device without `Float64` proves the contract |
| Performance target | Within 10% of the branch-free kernels | Two baselines; cold-code, divergence, and workload gates | **The gates of `gpu32_gpt`, with the measured numbers of §5 as the first baseline** | 10% over the same algorithm measures only the wrapper |
| GPU packages | Test dependencies only | Optional; extension only if lowering needs it | **No hard dependency.** `KernelAbstractions` moves from `[deps]` to `[weakdeps]` | The scalar implementation must load anywhere. See §3.6 |

### 1.3 What is new in this document

*Verified* here and in none of the sources:

1. Total `+`, `*`, `/` on words, select-only: 0 NaN and 0 wrong class in
   4,000,000 trials including the top binade and overflow; 0 of 507
   special pairs wrong; errors 0.57, 0.90, 1.27. This closes G-4 and G-5,
   which `apothic_gpu32` left as a sketch that returned `Inf` for a
   finite sum.
2. `floor`, `ceil`, `trunc`, `round` (ties to even) on the exact pair,
   select-only: 0 wrong of 400,000 each, signed zeros kept. Closes G-3.
3. All of the above return the CPU's bits on the device, on more than a
   million pairs per operation. The only differences were the encodings
   of NaN results (at most 29 of 1,048,697).
4. Select-only and guarded schedules agree bit for bit (1,048,697 of
   1,048,697 per operation).
5. The floor for full precision on a flushing device is `2^-78`, not
   `2^-102` (§3.0).
6. Julia has no hexadecimal `Float32` literal. `0x1p-32f0` does not
   parse. `Float32(0x1p-32)` folds to a `Float32` constant; device code
   built from it contains no `double`.

## 2. Abstraction

Each level states what it provides, what it may assume, and its
invariant. Nothing here mentions CUDA, Metal, or an array.

### L0 — Machine model

*Provides* the arithmetic the rest is proved over. A conforming device
gives, on `Float32`:

| # | Requirement | Consequence if absent |
|:--|:--|:--|
| M1 | `+ − * /` and `sqrt` correctly rounded, to nearest, ties to even | Error-free transformations are not error-free. No support |
| M2 | `fma` is one rounding | `two_prod` is wrong. No support |
| M3 | No reassociation, no fast-math flag, no contraction the source did not write | Results differ from the host, or are wrong |
| M4 | Words load and store with their bits, including the sign of zero and subnormals | Transfer corrupts values |
| M5 | Comparison, `abs`, `copysign`, `trunc`, `floor`, `ceil`, `round`, select, 32-bit integers, bit casts | |

One property is *observed*, not required: **underflow mode**, gradual or
flushing. It sets the floor `φ` of level 2. A second is observed for
level 3: whether 64-bit integers exist.

*Invariant.* The model is established by a probe run on the device
(§3.0), never by the device's documentation.

### L1 — Word algebra

*Provides* exact identities on words: `two_sum`, `fast_two_sum`,
`two_sum_ord`, `two_prod`. Each returns `(s, e)` with `a ∘ b = s + e`
exactly.

*Assumes* M1, M2, and for each function a stated range in which no
intermediate overflows and every result is at or above the device's
least exact magnitude.

*Invariant.* Exact or not applicable. Tier `exact`.

### L2 — Pair algebra

*Provides* arithmetic on pairs `(hi, lo)`, as functions of tuples
returning tuples.

**Value set.** A finite pair denotes `hi + lo` exactly, with
`hi = RN(hi + lo)`. Sparse tails are values: `(1f0, δ)` is legitimate.

**Canonical form.** A zero has `lo = +0` and keeps its sign in `hi`.
Infinities are `(±Inf, +0)`. NaN is `(NaN, +0)`. No function reads the
low word of a non-finite value (D1 of apothecary), and every function
writes zero there (D16).

**Three kinds of function**, kept apart:

| Kind | Contract | Example |
|:--|:--|:--|
| Core | Bounded error, given a precondition on range. No selection, no test | `add_core`, `mul_core`, `div_core` |
| Total | Defined on every input including NaN, infinities, zeros, the top binade. Built from a core and selection | `add_w`, `mul_w`, `div_w`, `floor_w` |
| Pack | Turns a value held in scaled form into a canonical pair, deciding class | `pack_w` |

A reduced kernel at level 3 that has certified its interval calls cores
directly. A carrier calls totals. This is `gpu32_gpt`'s rule that no
all-purpose range check sits inside a polynomial, and `apothic`'s rule
that a kernel states a precondition and does not decide admission.

**Ranges.** With `φ` the device floor of §3.0:

| Range of the exact result `r` | Claim |
|:--|:--|
| `φ ≤ |r| < B(1 − 8U)` | Core: the operation's bound, `C·U` relative |
| `|r| ≥ B(1 + 8U)` | Signed infinity |
| Within `8U` of `B` | The maximum finite pair or infinity, for a bounded operation. Exact for an operation declared exact |
| `|r| < φ` | Taper: `|err| ≤ C·U·|r| + k·λ`, with `λ` the device's least magnitude (`δ`, or `2^-126` when flushing) and `k` stated per operation |
| Any | Never NaN unless IEEE arithmetic on the exact operands gives NaN. Zero results carry the IEEE sign |

*Invariant.* A total function is total, and its result is canonical.

### L3 — Reduced kernels

*Provides*, for each family, three parts kept separate:

1. **Reducer.** Maps a pair to `(index, r)` with `r` in a certified
   interval and a bound on its error. Exact where it can be (`sinpi`),
   certified where it cannot (`sin`).
2. **Evaluator.** A polynomial or table step on the reduced interval,
   built from L2 cores. States its interval and its bound.
3. **Reconstruction.** Combines index and value. Carries a scale
   separately until the last step, so an intermediate cannot overflow or
   underflow when the result is representable.

*Assumes* constants as bit patterns with a certificate (§3.3).

*Invariant.* Every kernel is a function of words to words, total over its
stated interval, with no branch on data except route selection. Each
kernel is written once, generic in the word type where the algorithm is
(`apothic_gpu32` §4); the constants are per word type.

### L4 — Semantics

*Provides* what a result means: the special-value table per function,
the domain policy, and the guarantee. All of it is data.

- **Special values** are a fixture table, captured before the code that
  must satisfy it.
- **Domain policy** is one of two: *total* (NaN for a domain error) or
  *checked* (throw with a constant message). A kernel is always total.
  A carrier picks the policy.
- **Guarantee** is a `Route` record (`apothic` §4.4): range admitted,
  tier, metric, bound, precondition, source. `guarantee(f, T)` and the
  manual's support table are generated from the records.

*Invariant.* One source per fact: a bound appears in a `Route` and
nowhere else.

### L5 — Carriers

*Provides* the types a client holds. A carrier is a struct of two words
and three choices:

| Choice | `Double32` | `GPUDouble32` |
|:--|:--|:--|
| Schedule of total operations | Guarded | Select-only |
| Domain policy | Checked: throws | Total: NaN |
| Mixing | Promotes with `Float64` to `Double64` (ruling C10) | Closed: `Float32`, `Bool`, fixed-width integers. Anything else is a `MethodError` |
| Elementary routes | May include the `Float64` route | Native only |
| `widen` | `Double64` | Itself |

*Invariant.* A carrier method is one line: unpack, call a word function,
pack. No arithmetic lives at this level. Two carriers given the same
words by the same word function return the same words.

### L6 — Arrays and back ends

*Provides* transfer and qualification, and nothing numerical: the typed
upload and download, the probe as a device kernel, the support table per
back end. Lives in a package extension and in the test environment.

*Invariant.* The package loads and passes its tests with no GPU package
installed.

## 3. Concretion

### 3.0 L0: the probe and the floor

`DoubleFloats.devicecheck(ArrayType)` runs these on the device with
inputs loaded at run time and compares words with the host. It returns a
named tuple.

| Field | Test |
|:--|:--|
| `rounding` | Half-way cases of `+` and `*` in both directions; sums of opposite zeros |
| `fma` | `fma(a, b, -(a*b))` equals the exact rounding error on a thousand pairs, including products that round away |
| `contraction` | A witness whose bits change if `a*b + c` is fused: a product kernel written with separate operations, against the host |
| `eft` | `two_sum` and `two_prod` exact on a thousand pairs |
| `sqrt`, `div` | Correctly rounded on a sample, or the measured seed bound |
| `underflow` | `:gradual` or `:flush`, tested separately for a subnormal operand and a subnormal result |
| `transport` | Bits round-trip, including `-0f0`, a subnormal, NaN |
| `int64` | Whether 64-bit integers compile and run |
| `tables` | A `const` tuple lookup compiles |

*Verified* on the RTX 5090: subnormal operands and results are kept.

**The floor.** `apothic_gpu32` put full precision at
`floatmin_full = 2^-102`. That holds only with gradual underflow: at a
head of `2^-102` the low word spans `2^-126` down to `2^-149`, all
subnormal. On a flushing device the whole low word must be normal, so
the head must be at least `2^-126 · 2^48 = 2^-78`.

*Verified* by emulation on the CPU with `set_zero_subnormals(true)`,
200,000 products per band, error in units of `U`:

| Result exponent | Gradual | Flushing |
|:--|--:|--:|
| −60 to −40 | 0.91 | 0.78 |
| −76 to −62 | 0.80 | 0.85 |
| −100 to −80 | 0.89 | 1,900,000 |
| −125 to −104 | 4,100,000 | 10,000,000 |

Addition shows the same step: 0.48 down to head exponent −77 when
flushing, 4,100,000 for −100 to −80.

So `φ = 2^-102` when `devicecheck` reports `:gradual` and `φ = 2^-78`
when it reports `:flush`. `set_zero_subnormals` is also the means to test
the flushing contract on an ordinary CI runner (§4).

**Literals.** There is no `Float32` hexadecimal literal. Powers of two
are written `Float32(0x1p-32)`, which folds; other constants are
`reinterpret(Float32, 0x........)` from the generator.

### 3.1 L1: the transformations

```julia
@inline two_sum(a, b)      = (s = a + b; t = s - a; (s, (a - (s - t)) + (b - t)))
@inline fast_two_sum(a, b) = (s = a + b; (s, b - (s - a)))          # |a| >= |b|, or a == 0
@inline two_prod(a, b)     = (p = a * b; (p, fma(a, b, -p)))
@inline function two_sum_ord(a, b)                                  # no intermediate exceeds max(|a + b|, |smaller|)
    sw = abs(b) > abs(a); g = ifelse(sw, b, a); m = ifelse(sw, a, b)
    s = g + m; (s, m - (s - g))
end
```

`two_sum_ord` is new. `two_sum` computes `s − a`, which overflows for a
finite `s` in the top binade; that is the cause of G-5. Ordering the
operands by magnitude bounds every intermediate by the result.

Preconditions, to be stated in each docstring:

| Function | Exact when |
|:--|:--|
| `two_sum`, `two_sum_ord`, `fast_two_sum` | `s` finite; on a flushing device, both operands zero or at least `2^-102` in magnitude (*derived*: the error is a multiple of the smaller operand's last place) |
| `two_prod` | `p` finite; the sum of the operands' exponents at least `−103` with gradual underflow, `−80` when flushing (*derived*; consistent with the table of §3.0) |

The existing `two_sum_`, `two_hilo_sum_`, `two_prod_` in
`eft/errorfree.jl` are these functions; the work is the docstrings, the
ordered form, and the `F<:IEEEFloat` signature.

### 3.2 L2: schedules, totals, packing

**Cores.** Contraction-closed by the rules of `apothic_gpu32` §5.2: a
product whose error is wanted is a `two_prod`; a product that is only
added is an operand of `fma`.

```julia
@inline function add_core(xh, xl, yh, yl)
    h, l = two_sum_ord(xh, yh); th, tl = two_sum(xl, yl)
    h, l = fast_two_sum(h, l + th)
    fast_two_sum(h, tl + l)
end
@inline function mul_core(xh, xl, yh, yl)
    p, e = two_prod(xh, yh)
    fast_two_sum(p, e + fma(xl, yh, xh * yl))
end
@inline function div_core(xh, xl, yh, yl)
    q = xh / yh
    p, e = two_prod(q, yh)
    r = ((xh - p) - e) + xl
    fast_two_sum(q, fma(-q, yl, r) / yh)
end
```

`mul_core` is the rewrite that gave 20,000 of 20,000 identical bits
between CPU and device in `apothic_gpu32`. Here it agrees on every
finite result of 1,048,697.

Each core cites its algorithm and bound in its docstring (step 22 of
`apoth_completing.md`). The `fma` forms are not the cited algorithms
verbatim; the audit must say what is implemented. Measured: `+` 0.50,
`−` 0.57, `*` 0.90, `/` 1.27, against the contract's `C = 4`.

**Totals, select-only.** *Verified*: device IR has no `br` and no
`double`.

```julia
const BIG = Float32(0x1p125)            # floatmax/8: at or above this the scaled form is used

@inline function add_w(x::NTuple{2,Float32}, y::NTuple{2,Float32})
    xh, xl = x; yh, yl = y
    h0  = xh + yh                                   # IEEE answer for specials and for the sign of zero
    big = !(abs(h0) < BIG)                          # true also for Inf and NaN
    s = ifelse(big, 0.25f0, 1f0); u = ifelse(big, 4f0, 1f0)
    zh, zl = add_core(xh * s, xl * s, yh * s, yl * s)
    rh = zh * u; rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh)
    hi = ifelse(ok, ifelse(rh == 0, h0, rh), ifelse(special, h0, copysign(Inf32, zh)))
    (hi, ifelse(ok, rl, 0f0))
end

@inline function mul_w(x::NTuple{2,Float32}, y::NTuple{2,Float32})
    xh, xl = x; yh, yl = y
    h0  = xh * yh
    big = abs(h0) >= BIG                            # false for NaN
    xg  = abs(xh) >= abs(yh)                        # scale the larger operand; the other is left exact
    sx = ifelse(big & xg, Float32(0x1p-32), 1f0); sy = ifelse(big & !xg, Float32(0x1p-32), 1f0)
    u  = ifelse(big, Float32(0x1p32), 1f0)
    zh, zl = mul_core(xh * sx, xl * sx, yh * sy, yl * sy)
    rh = zh * u; rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh) | isnan(h0)
    (ifelse(ok, ifelse(rh == 0, h0, rh), ifelse(special, h0, copysign(Inf32, h0))), ifelse(ok, rl, 0f0))
end

@inline function div_w(x::NTuple{2,Float32}, y::NTuple{2,Float32})
    xh, xl = x; yh, yl = y
    h0 = xh / yh
    zh, zl = div_core(xh, xl, yh, yl)
    ok = isfinite(zh) & isfinite(yh)
    (ifelse(ok & (zh != 0), zh, h0), ifelse(ok, zl, 0f0))
end
```

Why each piece is there:

- **Scaling in the top binade.** Multiplying both operands by a power of
  two is exact (the tails of operands this large are far above `δ`,
  except a sparse tail, which is below the bound). The core then cannot
  overflow internally. Multiplying the result back overflows exactly when
  the result does, so a finite sum is finite and an overflow is an
  infinity. Because `add_core` orders the head sum, exact cancellation of
  huge heads leaves `h0 = 0`, takes the unscaled form, and keeps sparse
  tails exactly: `(floatmax, δ) + (−floatmax, δ) = 2δ`, *verified*.
- **`rh == 0` takes `h0`.** A zero result has the sign IEEE arithmetic
  gives the heads. `fast_two_sum(−0, +0)` returns `+0`; without this
  selection `0 * −1`, `−0 + −0`, and `−0 / 1` lose their sign. Found by
  the special-pair test.
- **`special`** separates an operand that was not finite (the heads'
  IEEE result is right) from an overflow of finite operands (signed
  infinity).
- **`mul_w` scales one operand,** the larger, so the smaller keeps full
  precision. Scaling by operand position and not by a swap keeps the
  schedule identical to the guarded form's.

**Totals, guarded.** The host schedule. Same bits, *verified*:

```julia
@inline ordinary(z) = (abs(z[1]) > 0f0) & (abs(z[1]) < Inf32)
@inline add_g(x, y) = (z = add_core(x..., y...); ordinary(z) ? z : add_w(x, y))
```

and likewise `mul_g`, `div_g`. One test covers zero, infinity, and NaN.
The slow path is the select-only total, so there is one specification.

**Rounding to an integer.** On the exact pair, select-only, *verified*
0 wrong of 400,000 each against `BigFloat`:

```julia
@inline _isint(h)  = trunc(h) == h
@inline _iseven(h) = (abs(h) >= Float32(0x1p24)) | (trunc(h * 0.5f0) == h * 0.5f0)

@inline function floor_w(x)
    h, l = x; int = _isint(h); fin = isfinite(h)
    a, b = fast_two_sum(h, floor(l)); a = ifelse(l == 0, h, a)
    (ifelse(fin & int, a, ifelse(fin, floor(h), h)), ifelse(fin & int, b, 0f0))
end
# ceil_w: the same with ceil.  trunc_w: floor_w for a positive head, ceil_w for a negative one.

@inline function round_w(x)                          # to nearest, ties to even
    h, l = x; int = _isint(h); fin = isfinite(h)
    rl  = ifelse(abs(l) == 0.5f0, ifelse(_iseven(h), 0f0, copysign(1f0, l)), round(l))
    a, b = fast_two_sum(h, rl); a = ifelse(rl == 0, h, a)
    rh  = round(h); tie = abs(h - trunc(h)) == 0.5f0
    rh  = ifelse(tie & (l > 0), ceil(h), ifelse(tie & (l < 0), floor(h), rh))
    (ifelse(fin & int, a, ifelse(fin, rh, h)), ifelse(fin & int, b, 0f0))
end
```

The principle is `gpu32`'s: when the head is an integer the fraction is
the low word alone; when it is not, the low word can only break a tie.
`trunc_w((6.18011264f8, -0.863f0))` is `(6.1801126f8, -1f0)`. These are
tier `exact`.

**Integers.** To an integer, no `BigFloat`:
`unsafe_trunc(Int32, hi) + unsafe_trunc(Int32, lo)` of `trunc_w(x)`,
after an exact range test on the pair. On `GPUDouble32` the method
saturates or returns a status and does not throw; the checked form is
the host's. From an integer: split the magnitude into exact chunks of at
most 16 bits, scale, and accumulate with `two_sum`; take the magnitude
unsigned so `typemin` needs no negation. Mixed comparison with an
integer compares exactly, even where conversion would round.

**Other totals**, each a core plus the same selection pattern:

| Operation | Core | Notes |
|:--|:--|:--|
| `sqrt` | `s = sqrt(hi)`; `r = x − s²` by `two_prod`; `s + r/(2s)` | Scale by an even power of two near either end of the range (*sketch*; the limits come from the core's proof). `sqrt(−0) = −0`. Negative gives NaN |
| `cbrt` | Reduce to `[1, 8)` by a multiple of three; Newton on `Float32`; one pair correction with `3s²` | Replaces the method with a `Float64` constant (G-6). Six Newton steps from `2f0` is the portable reference; a polynomial seed is the fast form |
| `hypot` | Scale by the larger; `larger · sqrt(1 + ratio²)` | `hypot(Inf, NaN) = Inf`, decided first |
| `fma`, `muladd` | Product and addend compressed together | Finite result when the product alone overflows: scale as `mul_w` does. Deep cancellation is the case for the exact oracle (below) |
| `ldexp`, `frexp` | Exponent from the pair's magnitude; both words scaled | Exact round trip while both words stay representable |
| Integer `^` | Squaring with a separate exponent accumulator | Unsigned exponent magnitude. Near `±1` with a large exponent: the `log1p`, `exp` path |
| `inv`, `square`, `cube` | `div_core` with numerator one; `mul_core` specializations | |

**Packing.** A scaled kernel hands over a pair `(zh, zl)` and an integer
exponent `e`, and `pack_w` returns `ldexp` of both words with the class
decided. Three levels of strictness, in order of cost:

1. **Bounded** (first release). Scale in two exact steps so no
   intermediate leaves the range. Overflow of the head gives infinity.
   Below `φ` the result meets the taper bound.
2. **Class-exact** for operations that declare it: compare the exact
   input against a generated threshold on the input grid, by bits
   (`exp2` at dyadic points, the trigonometric cuts of §3.3).
3. **Exact packing** by `gpu32_gpt`'s rule: round the head with guard,
   round, and sticky from an exact remainder; subtract; round the
   residual at its own exponent; renormalize if it reaches a midpoint;
   clamp to `M` below `B`; emit subnormals by integer bits. It needs
   fixed-width limbs (9 `UInt32` for an input, 18 for a product, 27 for a
   cube). **This is built first as the host oracle of §4** and becomes a
   device path only on a later ruling; D27 keeps it out of the first
   release.

### 3.3 L3: families

**Constants.** One generator, `gen/constants32.jl`, outside the module.
It uses directed `BigFloat` rounding, emits
`elementary/constants32_generated.jl` as bit patterns, and writes beside
each table its certificate: interval, truncation or minimax bound,
quantization, schedule. A test regenerates and compares. The certificate
assertions of the reduction (below) run in the generator.

**Evaluation.** Compensated Horner in `z = r²` with pair coefficients
while a term's weight exceeds `2^-24` of the result and single words
after (`_exp2_poly_tail` already does this). Start fully compensated;
taper only after the bound is met.

| Family | Reducer | Evaluator | Reconstruction and edges | State |
|:--|:--|:--|:--|:--|
| `exp2`, `exp`, `exp10` | `z = x·c` with a three-word `c` (`1`, `log2 e`, `log2 10`); `n = round(16z)`; `r = z − n/16`, `|r| ≤ 1/32`, exact | Degree 8 in `r·ln 2`, five pair coefficients | Table of sixteen `2^(j/16)` pairs, `j = mod(n, 16)`; scale by `2^fld(n, 16)` at packing only. Overflow and zero by generated input thresholds on the `δ` grid. `exp2` of an integer is exact | `_exp2_normal`, `_mf_mul3`, `_log2_e3(Float32)` exist; 1.01 *carried*. The MPFR refinement must be unreachable |
| `expm1` | As `exp` | Same polynomial, without adding the leading one | Zero index: the polynomial alone. Otherwise a compensated table-minus-one. Negative tail: keep the positive exponential as the low word until the head is `−1` | New |
| `log2`, `log`, `log10` | Exponent and mantissa from both words, by bits; anchor `c = 1 + j/16`, `j` in 0 to 16; `t = (m − c)/(m + c)` | `2 atanh t` to `t¹¹` | Pair `log c` from the table plus exponent times a three-word constant. `log2(2^k) = k` exactly. Within `1/8` of 1: the `log1p` evaluator on the exact `x − 1`, no table | `_unsafe_log2` 0.48, but **1.97 near 1** (*carried*). The `log1p` route is the remedy to try first |
| `log1p` | `|x| ≤ 1/8`: `t = x/(2 + x)`. Otherwise `1 + x` by `two_sum`, residual carried into `log` | Odd series to `t¹⁵` | `log1p(−1) = −Inf` | Batch kernel on `|x| ≤ 1/16`, 1.14 *carried* |
| `sin`, `cos`, `sincos`, `tan` | Three bands, below | Odd to degree 17, even to degree 18, four pair coefficients each; shared `z` | Quadrant swap and sign. `tan`: `s/c` in even quadrants, `−c/s` in odd, from a scaled remainder near a pole | Kernel 0.35 and 0.37 on the device (*carried*). Reducer is a sketch |
| `sinpi`, `cospi`, `tanpi` | `n = round(2x)`, `r = x − n/2`, exact by bits; integer and half-integer inputs decided first | Same as `sin` on `π·r` with a three-word `π` | Exact zeros and signs | `apothic` §4.6 prototype on `Double64` |
| `atan`, `atan(y, x)` | Symmetry and reciprocal to `[0, 1]`; anchor `a = k/16`; `(x − a)/(1 + x·a)` | Odd series to degree 13 | Pair `atan a` from the table. Two arguments: smaller over larger, then the axis and quadrant table with a split `π` | Batch kernel on `|x| ≤ 1`, 0.56 to 0.69 *carried* |
| `asin`, `acos` | `asin y = atan(y, sqrt((1 − y)(1 + y)))`; `acos` with the arguments reversed; `1 ± y` formed exactly before the product | | | New |
| `sinh`, `cosh`, `tanh` | Small `|x|`: the existing odd kernels. Moderate: `t = expm1 |x|` | | `sinh = (t + t/(1 + t))/2`, `cosh = 1 + (t/(1 + t))·t/2`, `tanh = t(2 + t)/(2 + 2t + t²)`. Large: scaled `exp/2`; `tanh = ±1` past a stated threshold | Batch kernels 0.30, 0.22 *carried* |
| `asinh`, `acosh`, `atanh` | | | `log1p(a + a²/(1 + hypot(1, a)))`; `log1p((x − 1) + sqrt((x − 1)(x + 1)))`; `log1p(2a/(1 − a))/2`. Large arguments: `log + ln 2` when the omitted term fits the budget | New |
| `x^y` | `y · log2 x` with a third word from `log2` | | `exp2` with the exponent's integer part held apart. Zero exponent and unit base before NaN; parity of `y` by bits for a negative base | Last. Needs its own error budget; a pair logarithm is not enough near the range limits |

**The trigonometric reducer.**

| Band | Method | Certificate |
|:--|:--|:--|
| `|x| ≤ π/4` | None | |
| Up to a bound `K` | Cody–Waite: `k = round(hi · 2/π)`; `r = x − k·P`, `P = π/2` in several words, the leading ones truncated so `k·Pᵢ` is exact; summed in three words | `K` and the word count come from the worst-case search: continued fractions of `π/2` over the 48-bit lattice. Both sources guessed (`2^12`, `2^15`). A pair with a remote low word fails the band's precondition and takes the next |
| Above | Payne–Hanek: for each word `m·2^s`, multiply the 24-bit significand by a window of `2/π` held as `UInt32` limbs; add the two contributions; two integer bits are the quadrant, the fraction becomes three words; multiply by a three-word `π/2` | Table of 576 bits. Quadrant: every nonzero input is more than `2^-428` (in quotient units) from a quadrant boundary and truncation costs less than `2^-448` (`gpu32`). Class: no representable input lies within the zero, pole, or plateau cuts of sine, cosine, tangent; separation above `2^-349` (`gpu32_gpt`, by an Euclidean floor-sum over all centres). Both *confirm*: rerun as assertions in the generator |

The quadrant certificate decides the quadrant. It does not bound the
remainder's relative error near a zero of the function; the fraction
must keep enough bits for the *smaller* output, and the test checks the
quadrant and the remainder separately against a second implementation
in `BigFloat` (`apothic_gpu32` G7).

### 3.4 L4: tables, policy, guarantees

- **Special values.** `test/gpu32/specials.toml`: one row per function
  and operand class. It includes signed zeros in cancellation,
  multiplication, division, and roots; `fma` with an invalid product
  first, then opposed infinities, then finite; the sixteen cases of
  `atan(y, x)`; `0^0 = 1`; `hypot(Inf, NaN) = Inf`; `log(±0) = −Inf`.
  Written before the wrappers.
- **Policy.** Kernels return NaN. `Double32` wraps with a domain check
  and `throw(DomainError(x, "constant text"))`; an interpolated message
  does not compile for a device (G-7).
- **Guarantees.** Ceilings: `C = 4` for arithmetic, roots, `fma`,
  integer powers; `C = 2.225` for elementary families; real powers set
  after their bound is derived. The acceptance inequality is
  `|computed − ref| ≤ C·U·|ref| + λ/2`, with `ref` packed to `M` on the
  plateau. `routes(f, GPUDouble32)` lists native routes;
  `routes(f, Double32)` may add the `Float64` route, flagged
  `identical = false`.

### 3.5 L5: the carriers

```julia
struct GPUDouble32 <: MultipartFloat
    hi::Float32
    lo::Float32
    global unsafe_gpudouble(hi::Float32, lo::Float32) = new(hi, lo)
end
```

Eight bytes, `isbits`, fields at offsets 0 and 4, the same layout as
`Double32`. The inner constructor seals it, as W0.8 did for
`DoubleFloat`.

- **Construction.** From `Float32`; from two `Float32` (normalizes;
  canonical words pass unchanged; a non-finite high word wins); from
  `Bool` and fixed-width integers; from `Double32` and back, by moving
  the words and canonicalizing; from a decimal literal by `gpu32"…"`
  (D31), on the host at parse time. From `Irrational` by the `@generated`
  method (*carried*: `Float32` only in device IR).
- **Reflection.** `precision` 48. `eps(GPUDouble32) = 2^-46`.
  `floatmin` is `floatmin(Float32)`; `floatmax` is `M`; `typemin`,
  `typemax` are infinities. `floatmin_full` is `φ`, a function of the
  underflow mode. `nextfloat` and `eps(x)` are not defined in the first
  release: the value set is not a uniform grid.
- **Conversion out.** `Float32(x)` and `convert(Float32, x)` are both the
  head. To `Float64`, `BigFloat`, text, and checked integers: host only.
- **Comparison.** Lexicographic on canonical pairs after NaN and zero
  handling. `hash` on the host, agreeing with `isequal` across numeric
  types.
- **Methods.** Generated over the list of functions, one line each:

  ```julia
  Base.:+(x::GPUDouble32, y::GPUDouble32) = pack(GPUDouble32, add_w(words(x), words(y)))
  Base.:+(x::Double32,    y::Double32)    = pack(Double32,    add_g(words(x), words(y)))
  Base.exp(x::GPUDouble32)                = pack(GPUDouble32, exp_w(words(x)))
  ```

**What happens to `Double32`.** Its arithmetic moves onto the word
layer: it gains the fixes for G-3, G-4, G-5, the contraction closure,
and bit agreement with `GPUDouble32`. Its elementary functions keep
their present routes. On a device it remains what §1.1 of
`apothic_gpu32` found: arithmetic works, elementary functions do not,
and the manual says to convert. `Double64` shares the generic cores, so
the same fixes reach it, with their corpus changes.

### 3.6 L6: back ends

- **Transfer.** `MtlArray{GPUDouble32}(host)`,
  `CuArray{GPUDouble32}(host)`: always the typed constructor. A
  convenience upload that narrows `AbstractFloat` element types would
  collapse a pair (*confirm* for `mtl`). The test compares element type,
  size, offsets, and raw words both ways.
- **`KernelAbstractions`** (D28). A weak dependency. No level from 0 to
  5 needs it. It earns a place at this level only: `devicecheck` and the
  device test kernels are written once against it and run on every back
  end. It was moved from `[deps]` to `[weakdeps]` and its import removed
  from the module when D28 was ruled. Step M1 adds the extension
  `DoubleFloatsKernelAbstractionsExt`, which defines
  `devicecheck(::Backend)`; until then the entry declares the tested
  range and loads nothing.
- **No overlays.** No method table of a device package is touched. The
  carrier is the dispatch point.

Client code after qualification:

```julia
using DoubleFloats, Metal
host   = GPUDouble32.([Double32(1f0, ldexp(1f0, -60)), Double32(2f0)])
device = MtlArray{GPUDouble32}(host)
result = Double32.(Array(log.(device)))       # the first element is not log(1)
```

Literals in client kernels are `0.5f0`. With the closed carrier `x * 0.5`
is a `MethodError` when the kernel is compiled, not a silent `Double64`.

## 4. Verification

Each level has its own proof, and a failure is found at the lowest level
that can show it.

| Level | Suite | Oracle | Asserts |
|:--|:--|:--|:--|
| L0 | `devicecheck` | The host | The machine model, per device |
| L1 | `test/eft32.jl` | Exact dyadic sums in `BigFloat` | Identities exact inside the stated ranges; ranges tested at their edges |
| L2 cores | `test/pair32.jl` | Exact rational | Bound per operation by exponent band, both tail signs, sparse tails, near-ties |
| L2 totals | Same | Exact rational and the specials table | No NaN for a finite result; class; sign of zero; canonical result; guarded `===` select-only |
| L2 packing | `test/support/exact32.jl` | The integer oracle (level 3 of §3.2), on the host in `BigInt` first | Head and residual rounding, the plateau, the subnormal tie |
| L3 | Per family | Directed MPFR at 512 bits, raised when a decision is ambiguous | Reducer and evaluator separately; both sides of every seam; the generated thresholds as fixtures |
| L4 | `test/routes.jl` | The records | The six route properties of apothecary §7.3; the support table regenerates |
| L5 | Conformance, carriers, P-F32 | The host; device IR | On the host: P-ORD, conversion, P-TXT, `hash` with `isequal`, as for the other types; equal words from both carriers wherever they share a word function. Layout; one-line methods; no `double`, `fp128`, allocation, dynamic call, or throw in any `GPUDouble32` method |
| L6 | P-DEVICE | The host's words | Bits equal for exact operations and class fixtures; within bounds for the rest; bits equal throughout where `devicecheck` reports the same model |

Further rules.

- **Flushing is tested on the CPU.** Every L1 to L3 suite runs a second
  time under `set_zero_subnormals(true)` with `φ = 2^-78`. The mode is a
  property of the thread, so the flushed run is its own process (or one
  task inside `try … finally` that restores the mode), and its oracle
  builds exact values from the words' bits, never by floating-point
  arithmetic that the mode would also alter. This is the
  only way an ordinary runner sees the flushing contract.
- **Contraction has a lint and a witness.** P-CONTRACT: no `fmul` whose
  only use is an `fadd` or `fsub` in a kernel's optimized IR. The witness
  is in `devicecheck`.
- **The survey is a ratchet.** `test/gpu32/status.txt` records each
  public method as *native*, *uses Float64*, or *does not compile*, and
  may only move toward *native* (`apothic_gpu32` G1).
- **Adversarial inputs**: the list of `gpu32_gpt` §"Adversarial cases",
  entire. Additions from this work: the top binade for every binary
  operation; zero results of every sign combination; one cold lane per
  group.
- **The golden corpus** gains `GPUDouble32` subjects once its arithmetic
  is stable. The `Double32` and `Double64` subjects change only as each
  `fix` predicts.

CI: P-F32 (as the walk over `code_typed` where no device compiler
loads), P-CONTRACT, and accuracy on hosted runners for every pull
request; P-F32 on device IR and P-DEVICE on CUDA and on Metal scheduled,
at Gates 3 and 4, and on release candidates (*confirm* which runners). GPU packages live in
`test/gpu32/Project.toml`. A skipped hardware job is an untested
configuration: the support table says so, and since D30 it fails the
gate that needed it. Where no runner exists the suite is run by hand and
its record committed (§6).

## 5. Performance

### 5.1 Measured

RTX 5090, 2²² elements, 10⁹ elements per second. "Today" is `Double32`
at `stage1`.

| Kernel per element | `Float64` | Today | Select-only total | Guarded total | Bare core |
|:--|--:|--:|--:|--:|--:|
| 64 × (`y*x + 1`) | 12.4 | 1.6 | **11.1 to 12.8** | 17.6 | 27.8 |
| 64 multiplications | 12.4 | 3.1 | **25.7** | 2.8 to 4.4 | 72.1 |
| 64 additions | 12.4 | 3.2 | **22.0** | 5.9 to 6.2 | 39.8 |
| 16 × (divide, add) | 5.9 | 6.4 | **38.2** | 22.2 | |

The multiplication chain underflows to zero for small inputs, so many
lanes of the guarded form take the slow path; it measures divergence as
much as multiplication. With exactly one zero lane in 32 the guarded
form runs at 2.3 to 3.8 against 26.0 for select-only.

One CPU thread, 10⁶ elements per second, same kernels:

| Kernel | Today | Select-only | Guarded |
|:--|--:|--:|--:|
| 64 × (`y*x + 1`) | 1.6 | 0.91 | **2.24** |
| 64 multiplications | 1.3 | 0.77 to 0.83 | **1.39 to 1.48** |
| 64 additions | 2.4 | 1.31 to 1.45 | **3.1 to 3.8** |
| 16 × (divide, add) | 4.7 | 2.95 to 3.15 | **5.2 to 5.6** |

Reading:

- On the device the select-only total is 6 to 8 times today's operators,
  near or above `Float64` on every chain, and steady. It reaches 36 to
  55% of the bare core's throughput; the rest is the price of totality.
- On the CPU the guarded total is 7 to 58% faster than today, and the
  select-only total is 33 to 45% slower than today.
- The ranges in the select-only column are two forms of `add_w` and
  `mul_w` tried; §3.2 gives the faster addition and the multiplication
  that matches the guarded form.
- So the schedule belongs to the carrier, and `Double32` on the CPU
  gains rather than pays.

Carried from `apothic_gpu32`: native `exp` 75.5 against 48.6 for
`Float64` on the device; on the CPU 67 million per second against 254
through `Float64`.

### 5.2 Budgets

`gpu32_gpt`'s gates, with these baselines. To be measured on the first
qualifying device; the numbers above are the CUDA control.

Two kinds, since the carrier gates 2.0 (D30). A *gating* floor rests on
a number already measured and must hold for release. A *reported* budget
is `gpu32_gpt`'s target, measured on the qualifying device and published;
a miss is a stated exception that needs the maintainer's ruling, never a
silent pass. A reported budget becomes gating once it has been met on
two back ends.

| Gate | Kind | Criterion |
|:--|:--|:--|
| Host | Gating | `Double32` and `Double64` arithmetic no slower than `release-1.13` beyond noise (release criterion 7) |
| Device arithmetic | Gating | On the CUDA control, `GPUDouble32` chained add, multiply, and multiply-add at least 4 times the throughput of the 1.13 `Double32` operators on the same inputs (measured: 6 to 8). The factor 4 was ruled by the maintainer on 2026-11-27, with 3 considered: 4 fails the slowest chains after the loss of a third of their speed, 3 only after a half |
| Steadiness | Gating | With one zero lane per group of 32, `GPUDouble32` arithmetic keeps at least 90% of its all-ordinary throughput (measured: 26.0 against 25.7; the select-only form has no branch to diverge) |
| Carrier overhead | Gating | A carrier method within 10% of the word function it wraps (measured: within 4% on the device, within 1% on the CPU) |
| Common path | Reported | Total operations at least 35% of the bare core on chained add, multiply, `fma` (the level measured); at least 70% for division, `sqrt`, and each elementary family against a lean word schedule |
| Cold code | Reported | No spill in the ordinary path from linking a slow path; compare the path compiled in and never taken with it removed |
| Divergence | Reported | For elementary routes, one cold lane per group costs at most half of all-ordinary throughput |
| Workload | Reported | A fused kernel (multiply-add, `exp` or `log`, a typed reduction): cost against `Float32` and error of the final result |
| No `Float64` device | Reported | Every row above on the qualifying device. Nothing has been measured there, so no number for it gates the first release; the correctness criteria do |

Rules for the measurements: resident preallocated buffers, synchronized
timings after warm-up, compilation and transfer reported separately,
device and compiler versions recorded, work counts checked against the
emitted loop.

Levers still to measure: single-word polynomial tails; a table against a
longer polynomial where lanes index differently; structure-of-arrays
storage; a cheaper selection for `add_w` (the scaling costs six
multiplications on every call to serve the top binade).

## 6. Plan

Steps follow the loop of `apoth_completing.md` §1 and the commit kinds
of `apothic.md` §1.1. Each names its level, what it resolves, and its
exit.

| Step | Gate | Level | Kind | Work | Exit |
|:--|:--|:--|:--|:--|:--|
| M0 | 1 | — | `config` | `KernelAbstractions` to `[weakdeps]` (done with the ruling); `test/gpu32/` environment | Package loads with no GPU package; Aqua passes |
| M1 | 1 | L0, L6 | `add` | `devicecheck`; the survey as `status.txt`; P-F32 harness; flush-mode test switch | The table of `apothic_gpu32` §1.1 is reproduced; the probe reports the RTX 5090 as gradual |
| M2 | 1 | L1 | `add`, `fix` | `two_sum_ord`; docstrings with ranges; `F<:IEEEFloat` signatures; `eft32` suite under both underflow modes | Identities exact inside their ranges at 10⁶ points |
| M3 | 1 | L2 | `add` | Exact host oracle in `BigInt`; the specials table; the grid and band tests, present failures keyed broken | G-3, G-4, G-5 on record as broken keys for all three types |
| M4a | 1 | L2 | `fix` | `two_sum_ord` in the head sum; `add_w`, `mul_w`, `div_w` over the present cores; `floor_w`, `ceil_w`, `trunc_w`, `round_w`; guarded forms; operators and rounding of all three types moved onto them | Keys of M3 hold: G-3, G-4, G-5 closed. Corpus changes only where predicted: NaN to finite or infinite at the top of the range; the `trunc` family above `2^p`; `round` at ties. Host benchmark no slower |
| M5a | 1 | L2 | `fix` | Conversion to an integer from the pair, no `BigFloat`; checked on the host carrier | With step 9 of `apoth_completing.md`. `status.txt`: integer conversion *native* |
| M4b | 3 | L2 | `fix`, one per kernel | Contraction-closed cores by the rules of §3.2, each re-audited against its citation | G-2 closed: P-CONTRACT empty; host words equal device words on the CUDA control. Corpus: rewritten products in the last bit, all three types |
| M5b | 3 | L2 | `fix`, `add` | `sqrt`, `cbrt`, `hypot`, `fma`, `ldexp`, `frexp`, integer `^` as total word functions; bounded `pack_w` | G-6 closed. `status.txt`: all arithmetic *native* |
| M6 | 3 | L5 | `add` | `GPUDouble32`: struct, construction, conversion, comparison, promotion, reflection; arithmetic methods; conformance subset | P-F32 for every arithmetic method. Layout and round trip. Device broadcast and typed reduction run. Bits equal `Double32`'s |
| M7 | 3 | L3 | `add` | Generator and generated constants, with certificates; regeneration test. The worst-case search for the Cody–Waite band and both certificates of the 576-bit table run here, a stage before the reducer they size | Regeneration is byte-identical. The band limit, the word count of `π/2`, and the table length are fixed numbers with their assertions passing |
| M8 | 3 | L3, L4 | `add` | Exponentials, then logarithms, on words; routes; `GPUDouble32` methods | Ceiling 2.225 on every route, `log2` near 1 included. No MPFR reachable. P-DEVICE on CUDA |
| M13 | 3 | L4, L5 | `move` | `Double32`'s `Float64` route becomes a declared route; the shared families replace the six bounded batch kernels where the scalar kernel subsumes them | Corpus unchanged |
| M9 | 4 | L3 | `add` | Cody–Waite band and Payne–Hanek reducer to the sizes M7 fixed; `sin`, `cos`, `sincos`, `tan` | Quadrant and remainder each agree with the `BigFloat` reducer on the search's worst cases and 10⁶ points per band; arguments at every `2^k` |
| M10 | 5 | L6 | — | **Qualification on a device without `Float64`** (Metal is the first) of every family, M6, M8, M9, M11, M12: `devicecheck`, P-DEVICE, the accuracy suite, the budgets, on the release-candidate commit | Release criterion 9 (d) and (e). The record is committed and the support table has a row for the device with measured values |
| M14 | 5 | L6 | `add` | Manual page: the carrier, typed transfer, the literal rule, `sinpi` for angles in turns, the floor per underflow mode, the support table with provenance | Docs build with the generated table |
| M11 | 4 | L3 | `add` | `sinpi`, `cospi`, `tanpi`; inverse trigonometric; hyperbolic and inverse hyperbolic; the reciprocal forms. One pull request per family, each with its specials rows written first | Per family: the ceiling of 2.225 on every route under both underflow modes; P-F32; P-DEVICE on the CUDA control |
| M12 | 4 | L3 | `add` | Powers with a real exponent: the three-word `log2`, the product held to an absolute bound in the exponent, `exp2` with the integer part apart. The bound is derived and written into the route before the code is merged | The derived bound is met over the range, near `floatmax`, and near the floor; integer exponents agree with repeated multiplication to the bound; the special-value table for `^` holds |

**Gates.** By D30 the device carrier gates 2.0, so each step belongs to
a stage of `apothic.md` §5 and its exit is part of that stage's gate. The
*Gate* column gives the stage. M4 and M5 are each split: the part that
corrects a wrong result is Stage 1 work; the part that changes last bits
for the sake of agreement with a device is Stage 3 work, done with the
arithmetic audit, so that every corpus difference has one cause.

| Gate | Device steps | What the gate adds for the carrier |
|:--|:--|:--|
| 1, correctness | M0–M3, M4a, M5a | The grid and special-value keys hold for all three types. The word suites pass with gradual underflow and with subnormals flushed. The survey file exists and is enforced |
| 3, contract | M4b, M5b, M6, M7, M8, M13 | Release criterion 9 (a) to (c) for arithmetic, exponentials, and logarithms. **`devicecheck` has run on a device without `Float64` and its report is committed.** This is placed here and not at the release candidate: if that device fuses, flushes, or rounds otherwise than the model, the cores and the floor are what change, and they are settled in this stage |
| 4, structure | M9, M11, M12 | Criterion 9 (a) to (c) for the whole device set. The gating performance floors of §5.2 on the CUDA control |
| 5, release candidate | M10, M14 | Criterion 9 (d) and (e): qualification on hardware without `Float64`, on the candidate commit, with its record committed |
| None | — | Every step gates. No family is deferred |

**The device set** (D30): every real function `Double32` has: arithmetic, comparison, conversion, rounding, `sqrt`, `cbrt`, `hypot`, `fma`, powers with integer and with real exponents, the exponential and logarithm families, the trigonometric functions and their π forms, the inverse trigonometric functions, the hyperbolic functions and their inverses, and the reciprocal forms of each. Complex functions, special functions, random numbers and linear algebra on the device, and `Double16` are outside it: no route is declared for them, `guarantee` reports none, and where one of `Base`'s generic methods happens to run it is unqualified. Each is a separate design.

**Order against `apoth_completing.md`.** Its §4.1 places each step. M1 to
M3 change no result and can start now; M3's keys must be in before its
step 8. M4a goes with steps 8 and 4; M5a with step 9; M4b and M5b with
step 22; M6 after step 22; M7 and M8 with step 24; M13 is step 25; M9
beside steps 29 to 33; M11 after step 29, which gives the π reduction,
and after M9; M12 last, after M8 and M11; M10 and M14 in step 40.

**Qualification record.** M10 produces one file per device under
`docs/reports/device/`: device and driver, Julia, package commit, back-end
and compiler versions, the `devicecheck` tuple, P-DEVICE counts per
operation, the largest error per route with its input words, and the
throughput table. It may come from a CI runner or from a maintainer's
machine; either way it is rerun on the release-candidate commit, and a
record from an earlier commit does not satisfy the criterion.

**Not in the plan**, each a separate design and none a gate: device
complex functions, special functions, random numbers, BLAS, atomics,
`rem2pi` and
`mod2pi`, `Double16`.

## 7. Rulings

Made on 2026-11-27: D21 to D29 as recommended, D30 by the maintainer
against the default this document first recorded. The list of
`apothic_gpu32` §3 is replaced by this one.

| # | Question | Ruled | Rejected | Earlier form |
|:--|:--|:--|:--|:--|
| D26 | One carrier or two | Two: `Double32` on the host, `GPUDouble32` on the device, over one word layer | One type with one route everywhere; one type with a method table per back end | New. Replaces D21 |
| D21 | Scalar route of `Double32` | Its routes stay; the `Float64` route remains on the host | Native `Float32` route on the CPU | Withdrawn as posed |
| D22 | The `Float64` route | A declared route of `Double32`, scalar and batch, `identical = false` where it differs from the native kernel | Remove it | Simplified |
| D23 | Support wording | `GPUDouble32`: "native, `Float32` words only". `Double32`: as apothecary §9 | One wording for both | Narrowed |
| D24 | Domain errors | `GPUDouble32` total, NaN; `Double32` checked, throws with a constant message | Throw on the device; a `nothrow` wrapper | Settled by the carriers |
| D25 | Below the floor | Taper bound; the floor is `2^-102` with gradual underflow and `2^-78` when the device flushes, read from `devicecheck` | One floor of `2^-102`; emulated gradual underflow | Kept; floor corrected |
| D27 | Exact packing on the device | Not in the first release. The exact oracle is host test code. A device path needs a later ruling, a client who needs exact results below the floor, and the cold-code budget of §5.2 | Exact integer paths on the device from the start | New |
| D28 | `KernelAbstractions` | Weak dependency, for `devicecheck` and the device test kernels only | Hard dependency; no dependency | New |
| D29 | Do the arithmetic fixes reach `Double64` in 2.0 | Yes, through the shared cores, one kernel per pull request | Separate `Float32` kernels, `Double64` left alone | New; it widens the corpus change |
| D30 | Does the device carrier gate 2.0 | Yes, for the device set of §6: every family, none deferred. Release criterion 9 of apothecary §13 | Ships when its exits pass, in 2.0 or a later 2.x; or gates for a first-release subset | New |

**D31, the text form of `GPUDouble32`: a string macro** (ruled
2026-11-27, against this document's recommendation of
`GPUDouble32(df32"…")`). Found in review: release criterion 9 (f)
requires P-TXT on the host, and apothecary D4 gives every scalar a `repr`
that parses back.

- `@gpu32_str` is exported. `gpu32"1.5"` is the `GPUDouble32` nearest
  that decimal: the parser of `df32"…"`, then the words moved to the
  carrier. It expands at parse time on the host, so in a kernel it is two
  `Float32` constants.
- `print` and `show` give the digits `Double32` gives for the same
  words. `repr` of a scalar is `gpu32"…"`, and bare digits inside a typed
  container, as D4 rules for the other types.
- With it D4 has no exception, and every exported scalar type has its
  macro.
- It lands with the type, at M6, with a docstring and a doctest. P-TXT
  for the carrier is `parse(GPUDouble32, string(x)) === x` and
  `eval(Meta.parse(repr(x))) === x` on the words, zeros and non-finite
  values included.

### 7.1 What the rulings set in motion

| Ruling | Consequence | Where it is recorded |
|:--|:--|:--|
| D26 | A second concrete subtype of `MultipartFloat`; a word layer both carriers call; a test that the carriers return equal words | apothecary §3.5, §9; `apothic.md` §3.1, §4.8 |
| D30 | The device carrier gates 2.0. Every step from M0 to M14 belongs to a stage gate; every family gates; `GPUDouble32` is exported; qualification on hardware without `Float64` is a release criterion; performance budgets are split into gating floors and reported targets | apothecary R10, §9, §11, §13; `apothic.md` §5; `apoth_completing.md` §4.1 and its gate steps; §5.2 and §6 here |
| D21, D22 | No `Double32` elementary result changes because of the device work. The override at `explog.jl:496` and `elementary/double32.jl` stay, and become declared routes at step 24 | `apoth_completing.md` steps 24, 25 |
| D23 | A fourth row in the support table; `Double32`'s row is untouched | apothecary §9 |
| D24 | Word kernels never throw. Step 14's constant-message `DomainError` is the host carrier's check, placed in the carrier method | `apoth_completing.md` step 14 |
| D25 | `floatmin_full` has a second value for a flushing device; every suite of levels 1 to 3 runs under both underflow modes | apothecary §3.4; `apoth_completing.md` step 23; §4 here |
| D27 | `test/support/exact32.jl` is written before the totals it judges (M3) | §4, §6 here |
| D28 | `Project.toml` and the module file changed with the ruling; the extension arrives at M1 | apothecary §8.2 |
| D31 | One more exported name, `@gpu32_str`, with docstring and doctest; P-TXT for the carrier at Gate 3 | apothecary §3.5, §5.1, §9; `apoth_completing.md` step 27 |
| D29 | G-3, G-4, G-5 (M4a, Stage 1) and the contraction closure (M4b, Stage 3) are ledger rows for all three types, each a `fix` with its upgrade-guide line and predicted corpus change | apothecary §12; `apoth_completing.md` §4.1, steps 8, 22 |

D30 reverses what this section first recorded, that the carrier would
not gate. Its cost is stated here so it is not discovered later: 2.0 now
depends on hardware that is not in the test matrix; on the largest piece
of new numerical code in the plan, the trigonometric reduction of M9;
and on real powers (M12), the one family whose bound is not yet derived
and for which a pair logarithm is known to be insufficient. §8 gives the
answers to each.

## 8. Risks

| Risk | Step | Answer |
|:--|:--|:--|
| Metal fuses or flushes differently from the model | M1, M10 | `devicecheck` first, before any Metal-specific work; the flushing contract is already tested on the CPU |
| The select-only total is slower on another device than on CUDA | M10 | The budget is measured there; the guarded form is available with identical bits |
| The worst-case search finds deeper cancellation than estimated | M9 | The search precedes the band's design; the Payne–Hanek band covers any input |
| The certificates of the 576-bit table do not reproduce | M7, M9 | They are assertions in the generator; the table length is a parameter |
| `log2` near 1 stays above the ceiling | M8 | The `log1p` route; failing that, the ceiling is its stated bound and the route says so |
| Two carriers drift apart | M6 on | Level 5 holds no arithmetic; a test asserts equal words from both carriers for every shared method |
| Contraction closure moves `Double64` bits | M4b | D29; one kernel per pull request, each diff attributable |
| A client broadcasts `Double32` on a device | M14 | Arithmetic works and agrees; elementary functions fail to compile, and the manual and the error point to `GPUDouble32` |
| No device without `Float64` is available, so criterion 9 (d) cannot be evaluated and 2.0 cannot be released | M1, Gate 3, M10 | Find the device now, not at the release candidate: the Gate 3 condition forces a first `devicecheck` run two stages early. A maintainer's Apple silicon machine suffices; a CI runner is better and is *confirm*. The criterion is never met by a device that has `Float64` |
| The device found differs from the machine model (fuses, flushes, or lacks a correctly rounded `sqrt`) | Gate 3 | Flushing is already designed for and tested on the CPU. Fusing is closed by M4b. A primitive that is not correctly rounded gets a corrected `Float32` form at level 1, behind the same interface; the probe measures its seed bound |
| M9 slips and holds 2.0 | Gate 4 | The worst-case search and both certificates are done first, as M7 work, so the size of M9 is known a stage early. The kernel is measured; the reducer has a `BigFloat` reference from the start. The device set is not trimmed to make a date without a ruling |
| Real powers (M12) cannot meet a bound of 2.225 near the range limits | Gate 4 | Derive the bound before writing the code, and start the derivation at M8, when the three-word `log2` exists. The route states the bound that is proved; if it is wider than 2.225 near `floatmax` or the floor, that is a stated, tested bound and needs the maintainer's acceptance, not an unmet gate hidden by a narrower test range |
| Gate 4 now holds three bodies of new numerical work (M9, M11, M12) | Gate 4 | M11 is the least risky: its forms are compositions of kernels already qualified at Gate 3 (`expm1`, `log1p`, `atan`, `sqrt`), and five of its small-range kernels exist. Order within the gate: M9, M11, M12, each family its own pull request so one late family does not hide the state of the others |
| P-F32 cannot run on a runner with no GPU, so criterion 9 (a) is not checked on every pull request | M1 | Two forms. The walk over `code_typed` (no statement of a wider type, no foreign call, no unresolved call, into every callee) runs on every pull request. Device IR, which is the authority, runs in the device job and at each gate |
| A gating performance floor fails on a new CUDA or driver version | Gate 4 | The floors are ratios against the 1.13 operators measured in the same run, not absolute rates |

## 9. What was run for this document

| Claim | Result |
|:--|:--|
| Total `+`, `−`, `*`, `/` against `BigFloat`, ten exponent settings, 400,000 each | 0 NaN, 0 wrong class, 0 not normalized; errors 0.50, 0.57, 0.90, 1.27 |
| Audit cases | G-4 gives `Inf`; G-5 gives `(2.7394015f38, −1.0141205f31)` |
| 507 special pairs across three operations | 0 wrong, after the sign-of-zero selection was added (25 wrong before) |
| Sparse tails through cancellation | `(floatmax, δ) + (−floatmax, δ) = 2δ` |
| `floor`, `ceil`, `trunc`, `round` on pairs, 400,000 each | 0 wrong, 0 not normalized |
| Device IR of the totals and the rounding functions | No `br`, no `double` |
| CPU bits against device bits: 1,048,576 pairs on each of two ranges for a first form of `+ * /`, and for `floor`, `round`; 1,048,697 pairs including specials for the forms of §3.2 | Equal on the two ranges. With specials, 23 to 29 differ per operation, every one a NaN on both sides |
| Guarded against select-only, 1,048,697 pairs per operation | All equal. A variant of `mul_w` that swapped operands differed on 823 products at or above `2^125`; the form of §3.2 does not swap |
| Device underflow mode | Gradual, operands and results |
| Flush emulation on the CPU | §3.0 |
| Throughput | §5.1 |
| A struct carrier against the same word functions on tuples, three chains | Device: 12.4 against 12.8, 22.1 against 22.1, 25.9 against 26.0. CPU: equal within 1% |

Not run: anything on Metal or another device; every reducer; the
worst-case search; both reduction certificates; the families beyond
what `apothic_gpu32` measured; `sqrt`, `cbrt`, `hypot`, `fma`, and
`pack_w` in their total forms; the exact integer oracle; the `GPUDouble32`
struct inside the package (the prototype used a bare struct of the same
layout); the effect of the cores on `Double64`; P-CONTRACT; the
flushing ranges *derived* in §3.1.

The scripts are in `benchmark/studies/gpu32/`, with a note on how to run
them. The code of §3.1 and §3.2 is what they ran, with the names changed:
`add_w` here is `add_w2` there. The adopted forms were rerun together on
2026-11-27 after the first measurements, with the same counts and, within
2%, the same rates.
