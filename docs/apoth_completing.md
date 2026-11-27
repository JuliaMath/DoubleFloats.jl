# Apoth completing

The steps that take `src/` from its state in `apoth_remains.md` to the
design of `apothecary.md`, in order. Each step carries its design, how to
implement it, what to test first, what a reviewer checks, and when it is
done. `apothic.md` gives the method and the stages; this document is the
working sequence inside them, corrected by what the source showed.

Where this document and `apothic.md` differ on order or on a design
detail, §2 says why, and this one governs until `apothic.md` is edited to
match.

## 0. Reading this document

**Evidence labels.** *Verified*: run against the working tree on
2026-11-26 (Julia 1.13.3, x86_64 Linux), or stated as verified in
`apothecary.md` or `apothic.md`. *Sketch*: written to the design, not run.

**Step fields.**

| Field | Holds |
|:--|:--|
| Resolves | Ledger rows (apothecary §12) and rows N1–N10 of §3 below |
| Needs | Steps that must be merged first |
| Commits | The kinds (`move`, `fix`, `add`, `drop`, `config`) in order |
| Design | What the code becomes, with a reference body where it is new |
| Implement | Files and sites, and the order to touch them |
| Test first | The conformance keys or new tests that fail before and pass after |
| Corpus | What the golden corpus is predicted to do |
| Review | What a reviewer must look at; these are the ways the step goes wrong |
| Done | The observable condition |

## 1. The loop every step follows

Stated once. A step that departs from it says so.

1. **Start clean.** `git status` empty; the suite passes; the corpus
   matches.
2. **Test first.** For a `fix`: the property exists in
   `test/conformance/` and its key is in `broken.txt`. If the property
   does not exist, add it and its key in an `add` commit of its own, and
   see the suite stay green.
3. **Change the source.** One kind per commit.
4. **Run the suite.** A property that starts to hold is reported as an
   error until its key is removed from `broken.txt`. Remove exactly the
   keys the step names. A key that leaves the list unexpectedly, or one
   that stays, is a finding: stop and understand it.
5. **Corpus.** For `move`, `add`, `drop`: unchanged. For `fix`:
   `julia --project=. test/golden/generate.jl`, then
   `git diff --stat test/golden/corpus.toml`, and compare the changed
   subjects with the step's prediction. Use
   `julia test/golden/diff.jl rev:HEAD~1 path:.` to see inputs for any
   subject not predicted.
6. **Benchmark.** `julia benchmark/compare.jl rev:release-1.13 path:.`.
   Ratios stay under 1.2 locally, or the step predicted the cost.
7. **Record.** One line in `NEWS.md` under "Changed behaviour" for each
   `fix` a caller can see; the step gives the line. Mark the row in
   `checkpoint.md`. Mark the ledger row in apothecary §12.
8. **Layering and quality.** `test/layering.jl` and `test/quality.jl`
   pass; no new upward use; no new unqualified import.

**Review, for every step.** Besides the step's own list:

- Does each commit do one kind of thing, and does the subject say which?
- Is every new construction of a pair either the normalizing constructor
  or an `unsafe_double` whose invariant is evident from the three lines
  above it?
- Does any new code read the low word of a value whose high word may be
  non-finite (D1)?
- Does any new code read or set a global (`setprecision`, a `Ref`, the
  default RNG)?
- Is every new method parametric on `F`, with no `@eval` over the three
  types?
- Do `Double32` and `Double16` have the same property tests as
  `Double64`?

**Local environment.** The ignored root `Manifest.toml` pins a
GenericLinearAlgebra that does not precompile on Julia 1.13. Delete it or
run `Pkg.update()` before the first step, or `--project=.` cannot load the
package.

## 2. What this sequence changes in the plan

Each change comes from a finding in `apoth_remains.md` or from a
prototype run for this document.

| # | Change | Reason |
|:--|:--|:--|
| 1 | The struct parameter is bounded first (step 1), before exact construction | It deletes the nested-type methods of `hash`, `convert`, `HI`/`LO`, and `widened.jl` in one `drop`, so steps 2 to 6 do not have to step around them |
| 2 | "Correctly rounded pair" (apothecary §3.3) is restated as "nearest normalized pair" | `hi = F(x)`, `lo = F(x − hi)` is not normalized when `lo` rounds to exactly half a unit of `hi` and `hi` is odd. The words must go through the normalizing constructor. *Verified*: 22,244 such cases among 200,000 narrowing conversions biased toward ties |
| 3 | Conversion to a narrower machine float gets its own step (step 3) | `Float32(x::Double64)` is `Float32(HI(x))`, which rounds twice. `Float32(Double64(1 + 2^-24, 2^-80))` returns `1.0`; the value is above the tie and rounds to `1.0000001`. Apothecary §4.2 says this conversion is already correct. It is not |
| 4 | Mixed comparison is not always "widen the other operand to the pair type" | A `Float64` is not representable as a `Double32`. Comparison of a narrow pair with a wider machine float is done in `Double64`, where both are exact. Today `Double32(1) == Double64(1)` is an ambiguity error |
| 5 | `isapprox` is fixed by deleting the package's methods | `Base`'s generic method gives the required behaviour once `==` is right. *Verified* by calling it through `invoke` |
| 6 | `round` to nearest, ties to even, is a step (step 8) | Found by the conformance suite; in no plan |
| 7 | `rand` draws integer bits, not two `rand(F)` values | The number of random bits in `rand(rng, Float64)` depends on the generator. Drawing `p` bits twice from `UInt64` does not |
| 8 | `tan` on a wide argument joins the R3 list (step 33) | `_tan_wide` is a `Float128` path with no item |
| 9 | `explog.jl` and `trig.jl` are split inside the family conversions (step 24), not before | As the checkpoint decided; recorded here so the split is not forgotten |
| 10 | The remaining `@eval` loops are removed by the step that rewrites their file | A separate sweep would touch every file twice |
| 11 | `trunc`, `floor`, `ceil` are corrected with `round` (step 8), and all four are written on the exact pair without branches | G3 of the ledger: wrong for an integer head of at least `2^p` with a fractional low word. Rulings D26 and D29 (2026-11-27) put the correction in the word layer every type shares |
| 12 | `+`, `*`, `/` become total forms directly after step 4 (M4a); the arithmetic audit (step 22) then closes their cores against contraction (M4b) | G4 and G5 are wrong results and belong to the correctness stage. G2 changes last bits everywhere and belongs with the audit, so each corpus difference has one cause. The `_`-suffixed kernels the audit had to explain are the cores |
| 13 | Steps M0 to M14 of `gpu32_meld.md` are part of this sequence and of its gates (§4.1) | The device carrier `GPUDouble32`, ruled by D26, gates 2.0 by D30 |

## 3. Rulings and ledger rows to add first

### 3.1 Rulings

Ruled 2026-11-27, each as recommended (apothecary R12). The last column
names the step each governs.

| # | Question | Ruled | Step |
|:--|:--|:--|:--|
| D17 | `normalize` means two things: the plans list it as "normalize a pair"; the source has `normalize(x, y)`, which scales two values to unit hypotenuse and shadows `LinearAlgebra.normalize` | No pair-normalizing function: the constructor does it. Rename the source function `_unit_pair`, keep `normalize` as a deprecated alias through 2.x, and strike `normalize` from apothecary §9 | Step 2 (the name), step 38 (the deprecation) |
| D18 | `convert(DoubleFloat{T}, ::Tuple{T,T})`, `DoubleFloat(::Tuple)`, `Double64(::Tuple)` build values from client words, the first two without normalizing | Remove the `convert` method and the comparison methods with tuples; make the tuple constructors internal as `pack(T, words)`, the same helper the carriers use (`apothic.md` §4.8) | Step 2 |
| D19 | `DoubleFloat(x::Integer, y::Integer)` returns `Double64` whatever the integers are | Remove; `Double64(x) + y` says it | Step 2 |
| D20 | Default tolerance of `isapprox` | `Base`'s rule: `sqrt(eps(T))` of the looser type | Step 12 |

Added 2026-11-27. D21 to D31 are ruled (apothecary §2.2); D31 gives
`GPUDouble32` the string macro `@gpu32_str`. No ruling is open.

### 3.2 Rows to add to the ledger

| ID | Defect | Step |
|:--|:--|:--|
| N1 | `Float32(x::Double64)`, `Float16(x)` round twice | 3 |
| N2 | `Double32(x::Double64)`, `Double16(x)` keep only the high word | 3 |
| N3 | `round(Double64(2.5))` is `3.0`; ties do not go to even | 8 |
| N4 | `isapprox(NaN, NaN)` is `true`; default tolerance is not `sqrt(eps)` | 12 |
| N5 | `csc`, `sec` are the package's own functions, not `Base` methods | 14 |
| N6 | `DomainError` carries the message as the value at 17 sites | 14 |
| N7 | `_tan_wide` computes in `Float128` | 33 |
| N8 | `==` between two pair types is an ambiguity error | 6 |
| N9 | A public `convert` from a tuple bypasses the invariant | 2 |
| N10 | The `≤ 5u²` citation sits on commented-out code; the live `mul_fpdd_dd` has none | 22 |

## 4. The sequence at a glance

| Step | Item | Subject | Needs |
|--:|:--|:--|:--|
| 1 | W1.3c | Bound the struct; drop nested-type methods | |
| 2 | W1.3b | Exact construction, one method per argument kind | 1 |
| 3 | new | Conversion between widths, correctly rounded | 2 |
| 4 | W1.2a | Comparison on one type | 2 |
| 5 | W1.4a | `decompose`, `Rational` | 4 |
| 6 | W1.2b | Exact mixed comparison | 3, 5 |
| 7 | W1.4b | `hash` | 5, 6 |
| 8 | new | `round`, ties to even; `trunc`, `floor`, `ceil` on the exact pair (M4a) | 4, M3 |
| 9 | W1.6a | Integer conversion throws; conversion from the pair (M5a) | 2, 8 |
| 10 | W1.6b | `rationalize` | 5 |
| 11 | W1.5 | Parsing | 2 |
| 12 | W1.8, W1.7a | Promotion; `isapprox` | 3, 6 |
| 13 | W1.7b | `rand`, `randpm` | 2 |
| 14 | W1.7c | Macros, `csc`/`sec`, `DomainError` | |
| 15 | W1.9 | Ambiguities, piracy, non-public names; **Gate 1** | 1–14 |
| 16 | W2.1a | `_shortest` | 11 |
| 17 | W2.1b | `string`, `print` | 16 |
| 18 | W2.2, W2.3 | `show`: `repr`, `:typeinfo`, compact | 17 |
| 19 | W2.4 | `Printf` | 17 |
| 20 | W2.5 | `showtyped`; **Gate 2** | 18 |
| 21 | W3.1, W3.5a | Route records and their property suite | Gate 2 |
| 22 | W3.2 | Arithmetic audit | 21 |
| 23 | new | `floatmin_full`; reflection in one place | 21 |
| 24 | W3.4 | Scalar families as routes (eight sub-steps) | 21 |
| 25 | W3.3 | Batch kernels as routes | 24 |
| 26 | W3.5b | `public` | 25 |
| 27 | W3.6 | Docstrings; rule on doubtful exports; **Gate 3** | 26 |
| 28 | W4.0 | Gate harness | Gate 3 |
| 29 | W4.2 | `sinpi`, `cospi` | 28 |
| 30–34 | W4.1, W4.3, W4.4, W4.5, W4.9 | Gated `Float128` replacements, with `tan` | 28 |
| 35 | W4.6a, b | Linear algebra and special functions to extensions | Gate 3 |
| 36 | W4.6c | Quadmath to an extension, if R3's list is empty | 29–34 |
| 37 | W4.6d | Precompile workloads | 35 |
| 38 | W4.7 | Reduced exports; `deprecated.jl` | 27, 35 |
| 39 | W4.8 | Transparent broadcast; **Gate 4** | 25 |
| 40 | Stage 5 | Release candidate | Gate 4 |

Steps 4 to 14 mostly touch different files. They are ordered so that each
can assume the ones before it; where *Needs* allows, two may be in review
at once.

### 4.1 The device steps in the sequence

Rulings D21 to D30 were made on 2026-11-27 (apothecary R9, R10). By D30
the device carrier `GPUDouble32` gates 2.0, so its steps are part of this
sequence and of its gates. They are the steps of `gpu32_meld.md` §6.

| Device step | Subject | Placed | Needs | Gate |
|:--|:--|:--|:--|:--|
| M0 | `KernelAbstractions` as a weak dependency; `test/gpu32/` environment | Done in part with the ruling; the environment with M1 | | 1 |
| M1 | `devicecheck`, the survey file, P-F32 harness, the flush-mode switch | Now | M0 | 1 |
| M2 | Error-free transformations: `two_sum_ord`, stated ranges, both underflow modes | Now | | 1 |
| M3 | Exact host oracle; special-value table; grid tests keyed broken | Before step 8 | M2 | 1 |
| M4a | Total `+ * /`; rounding on the exact pair; operators of all three types moved onto them | Rounding is step 8. Operators directly after step 4 | M3, step 4 | 1 |
| M5a | Integer conversion from the pair | Step 9 | M4a | 1 |
| M4b | Contraction-closed cores | Step 22, first | step 21 | 3 |
| M5b | `sqrt`, `cbrt`, `hypot`, `fma`, `ldexp`, `frexp`, integer `^` as total word functions | Step 22 | M4b | 3 |
| M6 | `GPUDouble32`: the type, its contract, its arithmetic | After step 22 | M4b, M5b, steps 1, 2 | 3 |
| M7 | Constant generator, generated tables, the worst-case search and reduction certificates | With step 24 | | 3 |
| M8 | Exponentials and logarithms on words | With step 24, after its `exp` and `log` sub-steps | M6, M7 | 3 |
| M13 | `Double32`'s `Float64` route as a declared route (D22) | Step 25 | step 24 | 3 |
| M9 | Trigonometric reducer; `sin`, `cos`, `sincos`, `tan` | Beside steps 29 to 33 | M7, M8, step 28 | 4 |
| M10 | Qualification on a device without `Float64` | Step 40, on the candidate commit | Gate 4 | 5 |
| M14 | Manual page and generated support table | Step 40 | M10 | 5 |
| M11 | π forms; inverse trigonometric; hyperbolic and inverse hyperbolic; reciprocal forms | After step 29 and M9, family by family | M9, step 29 | 4 |
| M12 | Powers with a real exponent | Last of the families | M8, M11 | 4 |

What each gate adds for the carrier is stated in the gate's own step:
15, 27, 39, 40.

## 5. Stage 1: correctness

### Step 1 — Bound the struct; drop nested-type methods (W1.3c)

- **Resolves:** F11.
- **Commits:** `drop` (the methods), then `fix` (the bound).

**Design.**

```julia
struct DoubleFloat{F<:IEEEFloat} <: MultipartFloat
    hi::F
    lo::F
    global unsafe_double(::Type{F}, hi::F, lo::F) where {F<:IEEEFloat} = new{F}(hi, lo)
end
```

`MultipartFloat` moves from the module file into `core/type.jl`, above
the struct.

**Implement.**

1. Delete, in a `drop` commit, every method whose signature names a pair
   of pairs: `contract/convert.jl:38–44`; `core/type.jl` `hash` methods
   two and three, and `HI`/`LO`/`HILO` on `Tuple{T,T}` with
   `T<:DoubleFloat`; `elementary/widened.jl:39–40`. Search:
   `grep -rnE 'DoubleFloat\{Double|T<:DoubleFloat\{' src`.
2. Add the bound. The package must still load: any remaining signature
   with `DoubleFloat{T}` where `T` is constrained to a pair is now an
   error at definition, which is how a missed one shows itself.
3. Signatures written `DoubleFloat{T}) where {T}` (for example `clamp`,
   `lerpi` in `contract/approx.jl`) are still valid. Leave them; step 15
   reviews those methods.

**Test first.** Keys `construct/nested pair type cannot be named/*`
(three). **Corpus.** Unchanged.

**Review.** That the `drop` commit removed only unreachable methods:
before the bound, check that no test or corpus subject constructs
`DoubleFloat{Double32}`. That the docstring of the struct now states the
invariant, not "magnitude-ordered, non-overlapping".

**Done.** `DoubleFloat{Double32}` throws `TypeError`; three keys gone.

### Step 2 — Exact construction (W1.3b)

- **Resolves:** F4; N9; rulings D17 (name only), D18, D19.
- **Needs:** 1.
- **Commits:** `add` (properties for anything not yet keyed), `fix`,
  `drop` (the per-type copies and the tuple methods).

**Design.** A value built from a real `x` is the normalized pair nearest
to `x`. One method per kind of argument; the difference `x − hi` is
formed exactly in the argument's own arithmetic, and the two words go
through the normalizing constructor (change 2 of §2).

```julia
DoubleFloat{F}(x::F) where {F<:IEEEFloat} = unsafe_double(F, x, zero(F))

function DoubleFloat{F}(x::Integer) where {F<:IEEEFloat}
    hi = F(x)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    return DoubleFloat{F}(hi, F(_exact_diff(x, hi)))
end
_exact_diff(x::Base.BitInteger64, hi) = Int128(x) - Int128(hi)
_exact_diff(x::Integer, hi) = big(x) - big(hi)

function DoubleFloat{F}(x::BigFloat) where {F<:IEEEFloat}
    hi = F(x)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    p = max(precision(x), precision(F)) + 1
    return DoubleFloat{F}(hi, F(BigFloat(x; precision = p) - BigFloat(hi; precision = p)))
end

function DoubleFloat{F}(x::Rational) where {F<:IEEEFloat}
    hi = F(x)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    return DoubleFloat{F}(hi, F(Rational{BigInt}(x) - Rational{BigInt}(hi)))
end

DoubleFloat{F}(x::AbstractIrrational) where {F<:IEEEFloat} =
    DoubleFloat{F}(BigFloat(x; precision = 4 * precision(F) + 64))
```

The integer method is *verified* in `apothic.md` §4.1 on eight cases. The
`BigFloat`, `Rational`, and `Irrational` bodies are *sketches*. Two
points in them need care:

- `Int128(hi)` requires `|hi| < 2^127`; it holds for `BitInteger64`
  arguments. `Float16(x)` is infinite for `|x| ≥ 65520`, which the
  `isfinite` guard catches.
- `F(x::Rational)` and `F(x::BigFloat)` must themselves be correctly
  rounded. `Float64(::BigFloat)` is. `Float64(::Rational{Int})` divides
  two floats and is not when the terms exceed `2^53`: use
  `F(BigFloat(x; precision = …))` with enough precision, or compute `hi`
  from `Rational{BigInt}`. The property test must include such a
  rational.
- The low word `F(d)` is rounded once. If `d` is a tie in `F` the pair is
  still the nearest normalized pair only up to that tie. State the
  contract as: `hi + lo` differs from `x` by at most half a unit of `lo`.

Pair-to-pair conversion of the same or greater width
(`Double64(x::Double32)`) is exact: convert both words and call the
normalizing constructor. Narrowing is step 3.

**Implement.**

1. `core/constructors.jl` becomes the home of every constructor. Move the
   conversions *out* of a pair (`Float64(x)`, `Int64(x)`, `BigFloat(x)`)
   to `contract/convert.jl` in a `move` commit first.
2. Replace `core/type.jl:54–56, 119–169` and
   `core/constructors.jl:18–40` with the methods above. This removes one
   `@eval` loop from each file.
3. `convert(::Type{DoubleFloat{F}}, x::Real) = DoubleFloat{F}(x)`: one
   method replaces `convert.jl:12, 23–36, 51–52`.
4. D18: find internal uses of the tuple forms
   (`grep -rnE 'Double(64|32|16)\(two_|DoubleFloat\(two_|convert\(DoubleFloat' src`),
   point them at `unsafe_double` or the constructor as the invariant
   allows, then drop the public methods. Where a tuple of words is to
   become a value, the one internal form is `pack(T, words)`, which is
   `unsafe_double` on a tuple and does not normalize: it is for the
   result of a word function that has established the invariant. Client
   words go through the constructor.
5. D17: rename `normalize(x, y)` to `_unit_pair` with its batch kernel;
   keep `normalize` as an alias until step 38.

**Test first.** Keys `construct/2^62 + 1 is exact/Double64`,
`construct/typemax(Int64) is exact/Double64`,
`construct/integers wider than a word are exact/*`. Add properties, each
over the three types: a random `Rational{BigInt}` with 200-bit terms; a
random `BigFloat` at precision 300; `π`; every result `isnormalized`;
`Double64(x::Double32)` exact.

**Corpus.** Changes on subjects that construct from `Int64` above
`2^53`, from `Int128`, from `Rational`, and from `Irrational` for
`Double32` and `Double16` (the precision used changes from 122 and 60
bits). Constants built at load from `BigFloat` must **not** change: if a
constant subject changes, the old constructor was mis-rounding a constant
and the kernel that uses it changes with it. Treat each such subject as a
separate decision.

**NEWS.** "Integers, rationals, and `BigFloat` values convert to the
nearest pair. `Double64(2^62 + 1)` is now exact."

**Review.**

- Benchmark `Double64(::Int)` and `Double64(::Float64)`: these are on
  hot paths (`x + 1`). The `Float64` method must stay a single
  `unsafe_double`; the `Int64` method must not allocate
  (`@allocated Double64(2^62 + 1) == 0`).
- Mixed arithmetic with integers (`arith/mixed.jl`, `operators.jl`)
  converts through these methods; check `x * 3` did not slow.
- Any constant whose bits changed.

**Done.** The listed keys are gone; no constructor in `src/` names a
concrete `Double64`, `Double32`, or `Double16` in its signature except
the aliases.

### Step 3 — Conversion between widths (new)

- **Resolves:** N1, N2.
- **Needs:** 2.
- **Commits:** `add` (properties, keyed broken), `fix`.

**Design.** *Verified* today: 0 wrong in 200,000 against `BigFloat`, for
both functions below, on inputs biased toward `Float32` ties.

```julia
# The value hi + lo of a normalized pair of W, correctly rounded to F
# (F narrower than W).
function _round_to(::Type{F}, hi::W, lo::W) where {F<:IEEEFloat,W<:IEEEFloat}
    r = F(hi)
    (isfinite(r) & !iszero(lo)) || return r
    d = hi - W(r)                      # exact
    iszero(d) && return r
    n = d > 0 ? nextfloat(r) : prevfloat(r)
    # hi is a tie between r and n, and lo lies on n's side
    return (W(n) - hi == d) & (signbit(lo) == signbit(d)) ? n : r
end

function DoubleFloat{F}(x::DoubleFloat{W}) where {F<:IEEEFloat,W<:IEEEFloat}   # F narrower
    hi = _round_to(F, HI(x), LO(x))
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    a, b = two_sum(HI(x) - W(hi), LO(x))
    return DoubleFloat{F}(hi, _round_to(F, a, b))
end
```

| Conversion | Rule |
|:--|:--|
| `F(x::DoubleFloat{F})` | `HI(x)` |
| `W(x::DoubleFloat{F})`, `W` wider | `W(HI(x)) + W(LO(x))`: operands exact, one rounding |
| `F(x::DoubleFloat{W})`, `F` narrower | `_round_to(F, HI(x), LO(x))` |
| `Float32(x::Double16)` | Through `Float64`: the sum of two `Float16` words is exact in `Float64`, then one rounding |

**Implement.** `contract/convert.jl`. Dispatch on the relation between
widths with `sizeof(F) < sizeof(W)`, resolved at compile time, or with
three explicit pairs of types; no `@eval`. Remove `type.jl:158–160`.

**Test first.** New keys `convert/narrow machine float is correctly
rounded/*` and `convert/narrow pair is nearest/*`: ties of `F` in the
high word with low words of both signs; values that overflow `F`;
subnormal results. Reference: `F(exactbig(x))`.

**Corpus.** Changes on `Float32(::Double64)`, `Float16(…)`, and on
`Double32(::Double64)`, `Double16(…)`. The last two change on almost
every input, since the low word was zero before. `elementary/widened.jl`
computes `Double32` functions in `Double64` and narrows the result, so
**every widened subject changes**. That is the intended improvement (48
bits delivered instead of 24), and it is large: review the corpus diff
subject by subject against the list of functions in `widened.jl`.

**NEWS.** "Converting a `Double64` to `Double32` or `Double16` keeps the
low word. `Float32(x)` and `Float16(x)` are correctly rounded."

**Review.** `W(n) - hi == d` at `n = ±Inf` and at the top of `F`'s range.
`_round_to` on a subnormal `r`. That `Double32` elementary accuracy tests
were not depending on the truncation (their tolerances may now be
tightened; do that in a separate `add` commit).

**Done.** The new keys hold on the three types.

### Step 4 — Comparison on one type (W1.2a)

- **Resolves:** F13, F14, F17.
- **Needs:** 2.
- **Commits:** `fix`.

**Design.** The four bodies of apothecary §4.1, *verified* there, with
`<=` added:

```julia
Base.:(<=)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F} =
    (x.hi < y.hi) | ((x.hi == y.hi) & (!isfinite(x.hi) | (x.lo <= y.lo)))
```

The `<=` body is *verified* today on the 289 ordered pairs of 17 values
(zeros, neighbours, extremes, three stored forms of infinity and NaN).
NaN on either side gives `false` because `x.hi == y.hi` is then false;
equal infinities give `true` without reading `lo`.

**Implement.** `contract/compare.jl:1–24`. Delete `posnegzeros`: `==` on
the words treats signed zeros correctly. Do not define `>`, `>=`, `!=`;
`Base` derives them. Remove the comparison methods against tuples (D18).

**Test first.** Keys `order/==/*`, `order/!=/*`, `order/</*`,
`order/<=/*`, `order/isequal/*`, `order/isless/*`, `order/sort/*`,
`order/NaN is not equal to itself/*` (24 keys). Some of these cover
mixed pairs and will remain until step 6; if a key stays, read the
property to see which operand types it draws.

**Corpus.** Unchanged for values, unless a kernel branches on a
comparison with NaN or on `-0.0 < 0.0`. Any change is a kernel that was
relying on the defect: examine it individually.

**NEWS.** "`NaN == NaN` is `false`. `isless` orders `-0.0` before `0.0`
and NaN last, so `sort` agrees with `Float64`."

**Review.** `min`, `max`, `minmax`, `extrema`, `sort`, `issorted`,
`searchsortedfirst`, `unique` on vectors with NaN and both zeros: `Base`
builds them from `isless` and `<`, and the package may define its own
(`grep -n 'Base.min\|Base.max' src`). Benchmark comparison-heavy
subjects (`sort`, branch chains in `explog.jl`).

**Done.** The same-type keys are gone.

### Step 5 — `decompose` and `Rational` (W1.4a)

- **Resolves:** F16.
- **Needs:** 4.
- **Commits:** `fix`.

**Design.** The `decompose` of apothecary §4.1, *verified* there. Then:

```julia
Base.Rational{T}(x::DoubleFloat) where {T<:Integer} =
    isfinite(HI(x)) ? Rational{T}(HI(x)) + Rational{T}(LO(x)) : throw(InexactError(:Rational, Rational{T}, x))
Base.Rational(x::DoubleFloat) = Rational{BigInt}(x)
```

*Sketch.* `Rational(::Float64)` returns `Rational{Int64}`, which cannot
hold a pair in general, hence `BigInt` by default.

**Implement.** New file `contract/decompose.jl`, included after
`compare.jl`. Delete `core/type.jl:198–203`. `Base.decompose` is not
public API: it is used knowingly, and step 15 lists it among the
non-public names the package depends on, with a test that pins its
three-tuple contract.

**Test first.** Keys `construct/decompose is exact/*`,
`construct/Rational of a pair is exact/*`. **Corpus.** Unchanged
(`decompose` threw; it is not a subject).

**Review.** Zero, negative zero, subnormal words, a low word of opposite
sign to the high word, both non-finite forms. That
`n * 2^q` equals `exactbig(x)` and that the third element carries the
sign.

**Done.** Six keys gone.

### Step 6 — Exact mixed comparison (W1.2b)

- **Resolves:** F15, N8.
- **Needs:** 3, 5.
- **Commits:** `fix`.

**Design.** For each pairing, a type in which both operands are exact,
then the same-type comparison of step 4.

| Pair type | Other operand | Compare in | Allocates |
|:--|:--|:--|:--|
| `DoubleFloat{F}` | `IEEEFloat` no wider than `F` | `DoubleFloat{F}` | no |
| `Double32`, `Double16` | `IEEEFloat` wider than the word | `Double64` | no |
| `DoubleFloat{F}` | `DoubleFloat{G}` | The wider of the two | no |
| `Double64` | `Base.BitInteger64` | `Double64` (exact by step 2) | no |
| `Double32`, `Double16` | `Base.BitInteger64` | `Double64` | no |
| any | other `Integer`, `Rational` | `decompose` and integer arithmetic (apothic §4.2, *verified* for `Rational`) | yes |
| any | `BigFloat` | `BigFloat` at a precision that holds the pair exactly | yes |

Each row gives `==`, `<`, and `<=` in both argument orders. `isequal` and
`isless` across types fall to `Base`'s generic methods, which use `==`
and `<`; check that they do on NaN and signed zeros, and add methods only
if the property fails.

The exact `BigFloat` of a pair needs precision
`exponent(hi) − exponent(lo) + precision(F) + 1` when `lo ≠ 0`. Put that
in one function, `_exactbig`, in `contract/convert.jl`, and have
`BigFloat(x)` use it: today `BigFloat(x)` adds at the global precision
and can round.

**Implement.** `contract/compare.jl` from line 26. Write the rows as
methods on unions (`const _NarrowPair = Union{Double32,Double16}`), not
as loops. Delete the `F<:AbstractFloat` methods: they are the source of
the `Double32 == Double64` ambiguity.

**Test first.** Keys `order/mixed ==/*`, `order/mixed </*`,
`order/mixed <=/*`, `order/a third is not 1//3/*`. Add: `Double32`
against `Double64`; `Double32` against a `Float64` that no `Double32`
holds; `Double64` against `typemax(Int64)` and `Int128` near `2^106`.

**Corpus.** Unchanged, with the same caveat as step 4.

**NEWS.** "Comparison with a number of another type is exact.
`Double64(1)/3 == 1//3` is `false`; `Double64(0.1) == 0.1` is `true`."

**Review.** `x == 1` and `x < 0.5` are in every branch chain: they must
compile to the pair comparison with no allocation and no call
(`@code_typed`, and the benchmark). Ambiguities: run
`Test.detect_ambiguities(DoubleFloats)` before and after; the count must
not rise.

**Done.** Mixed keys gone; `Double32(1) == Double64(1)` is `true`.

### Step 7 — `hash` (W1.4b)

- **Resolves:** F1.
- **Needs:** 5, 6.
- **Commits:** `fix`.

**Design.** Apothecary §4.1, *verified*:

```julia
Base.hash(x::DoubleFloat, h::UInt) =
    (iszero(x.lo) | !isfinite(x.hi)) ? hash(x.hi, h) :
                                        invoke(hash, Tuple{Real,UInt}, x, h)
```

**Implement.** New file `contract/hash.jl`. Delete `core/type.jl:185–194`
and the two constants above them.

**Test first.** Keys `order/hash follows isequal/*`,
`order/hash equals that of an equal Float64/*`,
`order/hash equals that of an equal BigFloat/*`,
`order/Dict lookup by an equal Float64/*`,
`order/Set merges equal values of two types/*` (15 keys).

**Corpus.** `hash` is not a subject. Unchanged.

**NEWS.** "A pair hashes like any equal number. `Dict` and `Set` find a
`Double64` under an equal `Float64` key."

**Review.** `hash(Double64(-0.0))` against `hash(-0.0)` and
`hash(0.0)`: `isequal(0.0, -0.0)` is `false`, so they must differ, and
the fast arm gives that. The slow arm allocates; time
`hash(Double64(1)/3)` and state the cost in the docstring. `unique` and
`Dict` over a large vector of non-`Float64` values is the case a client
will notice.

**Done.** 15 keys gone.

### Step 8 — `round`, ties to even (new)

- **Resolves:** N3.
- **Needs:** 4.
- **Commits:** `fix`.

**Design.** *Verified* today: 0 wrong in 200,000 against
`round(::BigFloat, RoundNearest)`, on half-integers with perturbed low
words, large values, and random values.

```julia
function Base.round(x::DoubleFloat{F}, ::RoundingMode{:Nearest}) where {F}
    h, l = HILO(x)
    isfinite(h) || return x
    r = round(h)
    r == h && return DoubleFloat{F}(h, round(l))
    if abs(r - h) == 0.5 && !iszero(l)     # h is a tie; l decides
        r = l > 0 ? ceil(h) : floor(h)
    end
    return DoubleFloat{F}(r)
end
Base.round(x::DoubleFloat) = round(x, RoundNearest)
```

When `h` is an integer and `|l| = 1/2`, normalization has already made
`h` even, so `round(l) = 0` is the tie-to-even answer.

**Implement.** `arith/rounding.jl:57–98`. `RoundNearestTiesAway` and
`RoundNearestTiesUp` are built on `RoundNearest` there: rewrite each from
its definition, with the same two cases, and do not derive one from
another. `round(::Type{I}, x)` becomes `I(round(x))` for every integer
type through one parametric method, after step 9.

**Test first.** Keys `convert/round rounds ties to even/*`,
`convert/round to Int rounds ties to even/*`. Add properties for the
three nearest modes against `BigFloat`, and for `digits` and `sigdigits`
keywords if the package accepts them.

**Corpus.** Changes on `round` at exact half-integers only. The corpus's
random points rarely hit them; the structured points do.

**NEWS.** "`round(x)` rounds ties to even, as `Base` does:
`round(Double64(2.5))` is `2`."

**Amended by D29.** The body above is correct and is the reference. The
form to commit is `round_w` of `gpu32_meld.md` §3.2, with `floor_w`,
`ceil_w`, and `trunc_w` beside it in `arith/totals.jl` (this is the
rounding half of M4a; its operator half follows step 4): the same results
by selection, no branch, no `Float64` literal, 0 wrong of 400,000 each
against `BigFloat`, and equal bits on the device. That closes G3 and the
`round` half of G6 in this step. Add the conformance points first: heads
in `[2^p, 2^2p]` with fractional low words of both signs, for the three
types. Corpus: `trunc`, `floor`, `ceil` on large arguments as well as
`round`. NEWS gains "`trunc`, `floor`, and `ceil` are exact for values of
at least `2^p` with a fractional low word."

**Review.** The sign of a zero result: `round(Double64(-0.3))` must be
`-0.0`. Internal callers of `round` in reduction code
(`grep -rn 'round(' src/elementary`): if a kernel rounded a
`DoubleFloat` and relied on ties going up, its bits change; most round a
machine word and are unaffected.

**Done.** Six keys gone.

### Step 9 — Integer conversion throws (W1.6a)

- **Resolves:** C1.
- **Needs:** 2, 8.
- **Commits:** `fix`.

**Design.** Apothic §4.2, *verified*:

```julia
function (::Type{T})(x::DoubleFloat) where {T<:Base.BitInteger64}
    (isfinite(x.hi) & isinteger(x.hi) & isinteger(x.lo)) ||
        throw(InexactError(nameof(T), T, x))
    return T(Int128(x.hi) + Int128(x.lo))
end
```

`Int128(x.hi)` itself throws `InexactError` when `|hi| ≥ 2^127`, with
the word and not the pair in the message; guard with a range test first
so the error names `x`. `Int128`, `UInt128`, `BigInt`: sum in `BigInt`.
`Bool(x)`: only `0` and `1`. `convert(::Type{T}, x) where {T<:Integer}`
is `T(x)`; delete `convert.jl:14–17`, which returns `Int64` whatever `T`
is.

**Implement.** `contract/convert.jl`. Remove
`core/constructors.jl:9–13, 16`. `trunc`, `floor`, `ceil`, `round` to an
integer type: one parametric method each, `T(trunc(x))`.

**Amended by D29 (M5a).** `trunc(T, x)`, `floor(T, x)`, `ceil(T, x)`,
`round(T, x)` for a fixed-width `T` take the integer-valued pair from
step 8's word functions and add the two words as integers, after a range
test on the pair that is exact at the type's limits; no `BigFloat` and,
for `Int32` from `Float32` words, no integer wider than 32 bits. That is
the word function both carriers use. The check and the `InexactError`
above stay in the host carrier's method. Test both sides of `±2^31` and
`±2^63`.

**Test first.** Keys `convert/Int64 of a fraction throws InexactError/*`,
`convert/convert(Int, x) of a fraction throws InexactError/*`,
`convert/typemax(Int64) round trip/Double64`. Add: `UInt8(Double64(256))`
throws; `Int64(Double64(2.0)^63)` throws; `BigInt(Double64(2.0)^200 + 1)`
exact.

**Corpus.** Changes on integer-conversion subjects at non-integers,
which now throw: the subject must record a throw as a value. Check how
`test/golden/subjects.jl` treats exceptions before regenerating.

**NEWS.** "`Int64(x)` and `convert(Int, x)` throw `InexactError` unless
`x` is an integer in range. Use `round(Int, x)` or `trunc(Int, x)`."

**Review.** This is the change most likely to break a dependent.
`grep -rnE '\bInt(64|32)?\(' src` for internal conversions of pairs that
relied on rounding (table indices in `explog.jl`, quadrant counts in
`trig.jl`): each must become `round(Int, …)` or `trunc(Int, …)` in a
`move` commit **before** this step, proved by the corpus.

**Done.** Seven keys gone.

### Step 10 — `rationalize` (W1.6b)

- **Resolves:** C11.
- **Needs:** 5.
- **Commits:** `fix`.

**Design.** `rationalize(T, x::DoubleFloat; tol = eps(x))`, the
continued-fraction expansion of `Base.rationalize` run on the exact
`Rational{BigInt}(x)`, with the result converted to `Rational{T}`.
*Sketch.* The simplest correct body calls
`rationalize(T, _exactbig(x); tol)`; check that `Base`'s `BigFloat`
method terminates with `tol = eps(x)` and returns `1//3` for a third.

**Implement.** `contract/decompose.jl`. Find and remove the present
method (`grep -rn rationalize src`).

**Test first.** Keys `convert/rationalize finds 1//3/Double64`, `/Double16`.
Note `Double32` is absent from `broken.txt`: it holds today by accident.
Keep it holding.

**Corpus.** Changes on `rationalize` if it is a subject.
**NEWS.** "`rationalize(x)` uses `tol = eps(x)`."

**Done.** Two keys gone.

### Step 11 — Parsing (W1.5)

- **Resolves:** C2, C3, C4.
- **Needs:** 2.
- **Commits:** `fix`.

**Design.** Apothecary §4.3, *verified* on Julia 1.13.3:

```julia
function Base.tryparse(::Type{DoubleFloat{F}}, s::AbstractString; base::Integer = 10) where {F}
    prec = max(4 * precision(F) + 64, ceil(Int, ncodeunits(s) * log2(base)) + 64)
    b = tryparse(BigFloat, s; base, precision = prec)
    b === nothing ? nothing : DoubleFloat{F}(b)
end
function Base.parse(::Type{T}, s::AbstractString; kw...) where {T<:DoubleFloat}
    x = tryparse(T, s; kw...)
    x === nothing && throw(ArgumentError("cannot parse $(repr(s)) as $T"))
    return x
end
DoubleFloat{F}(s::AbstractString) where {F} = parse(DoubleFloat{F}, s)
```

Complex forms parse the two parts with the same function.

**Implement.** `io/parse.jl`, whole file: six `setprecision` pairs go.
The string macros call `parse`.

**Test first.** Keys `parse/tryparse of bad text is nothing/*`,
`parse/parse of bad text throws ArgumentError/*`,
`parse/digits beyond the head are kept/Double32`. The key
`misc/no public function changes BigFloat precision` already holds for
the paths it runs; extend it to a parse that fails midway.

**Corpus.** Changes on `parse` for `Double32` and `Double16` where 122
or 60 bits mis-rounded the low word. `Double64` should not change;
if it does, the old 254 bits were short for that input, which is worth
one line in the commit message.

**NEWS.** "`tryparse` returns `nothing` on bad text; `parse` and
`Double64(::String)` throw `ArgumentError`. Parsing no longer touches the
global `BigFloat` precision."

**Review.** Whitespace, `"Inf"`, `"-inf"`, `"NaN"`, `"1e400"` (overflow
to `Inf`, as `parse(Float64, …)` does), `"0x1p-3"`, underscores, a
60-zero digit string, `base = 2`. Thread safety: no global is touched,
which a test can show by parsing in two tasks.

**Done.** Seven keys gone; `grep -c setprecision src/io/parse.jl` is 0.

### Step 12 — Promotion and `isapprox` (W1.8, W1.7a)

- **Resolves:** C10, F3, N4; ruling D20.
- **Needs:** 3, 6.
- **Commits:** `fix` (promotion), `fix` (`isapprox`).

**Design, promotion.** The table of apothecary §4.4:

```julia
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{DoubleFloat{G}}) where {F,G} =
    DoubleFloat{promote_type(F, G)}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{G}) where {F,G<:IEEEFloat} =
    DoubleFloat{promote_type(F, G)}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{<:Union{Integer,Rational,AbstractIrrational}}) where {F} =
    DoubleFloat{F}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{BigFloat}) where {F} = BigFloat
```

*Sketch.* `promote_type(Float32, Float64)` is `Float64`, which yields
every "2.0" entry of the table. `promote_rule` is consulted in both
argument orders, so the mirrored `BigInt` and `BigFloat` methods at
`promote.jl:13–25` go. The `Float128` row lives in `contract/quadmath.jl`
until step 36.

**Design, `isapprox`.** Delete the four methods of
`contract/approx.jl:10–44`. `Base.isapprox(::Number, ::Number)` then
applies, with `rtol = sqrt(eps)` of the looser operand. *Verified* by
`invoke`: with it, `1 ≈ 1 + 1e-12` is `false`, `1 ≈ 1 + eps` is `true`,
`1 ≈ 1 + eps^(1/4)` is `false`, and keywords work across types. It
returns `true` for two NaNs today only because `==` does, which step 4
removes.

`Base.rtoldefault` then no longer appears in the package. If `eps` of a
complex or array element type needs help, add
`Base.rtoldefault(::Type{DoubleFloat{F}})` only on evidence.

**Implement.** `contract/promote.jl`, whole file. `contract/approx.jl`
keeps `clamp` and `lerpi` until step 15 reviews them; rename the file
then or move its remainder.

**Test first.** Keys `promote/*` (five), `misc/isapprox default
tolerance/*`, `misc/isapprox with NaN/*`.

**Corpus.** Promotion changes the *type* of mixed results; a subject
that computes `Double32 + Float64` now returns `Double64` and its
checksum changes. Unit tests that use `≈` with the old loose default may
now fail: each such failure is a test that was not testing what it said.
Give it an explicit `rtol` that the function's guarantee supports, in an
`add` commit before the `fix`.

**NEWS.** "`Double32` with `Float64` gives `Double64`; no promotion
narrows." and "`isapprox` uses `Base`'s default tolerance,
`sqrt(eps)`, and `isapprox(NaN, NaN)` is `false`."

**Review.** `Double32` arrays multiplied by `Float64` literals
(`2.0 .* v`) change element type: this is the most visible effect and
goes in the upgrade guide with the remedy (`2 .* v` or `2f0 .* v`).
Mixed arithmetic methods in `arith/mixed.jl` and `operators.jl` that are
written for `DoubleFloat{T}` with any `IEEEFloat` must be restricted to
words no wider than `T`, so that the wide case falls to promotion.

**Done.** Eleven keys gone.

### Step 13 — `rand` and `randpm` (W1.7b)

- **Resolves:** C12.
- **Needs:** 2.
- **Commits:** `fix`.

**Design.** Uniform on the grid `2^-2p` in `[0, 1)`. *Verified* today
for `Float64`: exact and normalized on 100,000 draws.

```julia
_randbits(rng, ::Type{Float64}) = rand(rng, UInt64) >>> 11     # 53 bits
_randbits(rng, ::Type{Float32}) = rand(rng, UInt32) >>> 8      # 24 bits
_randbits(rng, ::Type{Float16}) = rand(rng, UInt16) >>> 5      # 11 bits

function Base.rand(rng::AbstractRNG, ::Random.SamplerTrivial{Random.CloseOpen01{DoubleFloat{F}}}) where {F}
    p = precision(F)
    hi = ldexp(F(_randbits(rng, F)), -p)
    lo = ldexp(F(_randbits(rng, F)), -2p)
    return DoubleFloat{F}(hi, lo)
end
```

The value is below 1, but its high word can be exactly `1.0` with a
negative low word. `x < 1` holds; `Float64(x) < 1` may not. Say so in the
docstring. For `Float16` the low word can be subnormal (it is a multiple
of `2^-22`, and `floatmin(Float16)` is `2^-14`), and is still exact:
*verified* today over all 2,048 low words against 56 high words.

`randpm(rng::AbstractRNG, …)`: change the four signatures at
`random/rand.jl:27–74`. `randn` states its method in its docstring.

**Test first.** Key `misc/randpm accepts any generator/*`. Add: the
value times `2^2p` is an integer; mean and variance of 10⁵ draws within
five standard errors; `rand(Xoshiro(1), Double64, 3)` and
`rand!(…)` work; `StableRNGs` is not needed since the corpus does not
record random draws (confirm in `subjects.jl`).

**Corpus.** Unchanged if `rand` is not a subject.
**NEWS.** "`rand` is uniform on a grid of `2^-106`; streams differ from
1.x. `randpm` accepts any generator."

**Done.** Three keys gone; `MersenneTwister` no longer imported.

### Step 14 — Macros, `csc`/`sec`, `DomainError` (W1.7c)

- **Resolves:** C13, N5, N6.
- **Commits:** `fix` ×3.

**Design.**

1. `macros.jl:36`: `Float32.(…)` in place of `Float64.(…)`. The macros
   are deprecated in step 38.
2. `Base.csc(x::DoubleFloat) = inv(sin(x))` and `Base.sec`, replacing the
   package's own functions of those names, so that a caller's `csc(x)`
   reaches them. Keep the present bodies.
3. `throw(DomainError(x, "sin(x) is defined only for finite x"))` at the
   17 sites: `trig.jl:230–352`, `archyperbolic.jl:23–69`, `agm.jl:2`,
   `elliptic.jl:2`. First decide whether `sin(Inf)` should throw at all:
   `sin(Inf)` throws `DomainError` in `Base`, `tan(Inf)` and `cos(Inf)`
   too, so keep them. `acosh(0.5)` throws in `Base`: keep.

By D24 the domain check and its `throw` are written in the carrier
method of `Double32` and `Double64`, not in the kernel. A kernel returns
NaN for an argument outside its domain; the device carrier returns that
NaN. So item 3 moves each check outward where it now sits inside a
kernel, in a `move` commit, before the message is changed. The message
is a constant string: an interpolated one allocates and cannot be
compiled for a device (G7).

**Test first.** Keys `misc/@via_df32 returns Float32…`,
`misc/csc and sec are Base methods/*`. Add: `e.val === x` for one site
per file.

**Corpus.** `csc`, `sec` unchanged in value. Subjects that record a
throw are unchanged if they record only the exception type.

**Done.** Four keys gone.

### Step 15 — Ambiguities, piracy, non-public names; Gate 1 (W1.9)

- **Resolves:** C16.
- **Needs:** 1–14.
- **Commits:** `fix` or `drop` per group, then `add` (Aqua in
  `test/quality.jl`).

**Design.**

1. Run `Test.detect_ambiguities(DoubleFloats)` again: steps 1, 6, and 12
   removed methods, and the twelve are no longer the same twelve. Resolve
   each remaining one by removing the less specific of two overlapping
   methods, not by adding a third.
2. **Piracy.** `Base.clamp(x::T, lo::DoubleFloat{T}, hi::DoubleFloat{T})`
   and the other `clamp` methods own a `DoubleFloat` argument, so they
   are not piracy; ask instead whether `Base`'s generic `clamp` after
   promotion gives the same answer, and delete them if so.
   `Base.lerpi(j::Integer, d::Integer, a::DoubleFloat, b::DoubleFloat)`
   exists so that ranges of pairs are accurate. It extends a non-public
   function. Keep it only with a test that fails if `Base` stops calling
   it (`range(Double64(0), Double64(1), length = 11)[4]` exact to the
   last bit).
3. **Non-public names.** List every one in a comment block in
   `test/quality.jl` with the test that pins it: `Base.decompose`
   (step 5), `Base.lerpi`, `Base._cpow`, `Base.uinttype`,
   `Base.mightalias`, `Base.MPFR.libmpfr` and the MPFR rounding enum.
   Replace what has a public equivalent: `Base.uinttype(F)` by a
   three-method `_uinttype`. `Base.mightalias` has no public equivalent;
   keep it, listed. Then enable
   `check_all_qualified_accesses_are_public` and
   `check_all_explicit_imports_are_public` with the listed names in
   `ignore`.
4. `Aqua.test_all(DoubleFloats)`. Undefined exports, unbound type
   parameters, and stale dependencies will show; fix each in its own
   commit. `deps_compat` needs nothing (W0.1 did it). Persistent tasks
   pass trivially.
5. Remaining `@eval` loops in `core/`, `contract/`, and
   `arith/rounding.jl`: each becomes a parametric method, in `move`
   commits proved by the corpus.

**Device steps (D30).** M1 to M3, M4a, and M5a are in by here. Their
keys are Stage 1 keys: the grid of binary operations over special,
extreme, and top-binade operands; the special-value table; `trunc`,
`floor`, `ceil` at heads of `2^p` and above. The word suites
(`test/eft32.jl`, `test/pair32.jl`) pass twice, the second time under
`set_zero_subnormals(true)` with the floor of `2^-78`.
`test/gpu32/status.txt` reproduces the survey and is enforced.

**Gate 1.** No Stage 1 key in `broken.txt`. Aqua passes without
exclusions. The corpus diff since Gate 0 equals the union of the
predictions of steps 2 to 14 and of M4a and M5a; write that list into `checkpoint.md` and
tick each against `git diff --stat`. Tag `2.0.0-alpha.1`.

## 6. Stage 2: text

No doctest is written before Gate 2. Every printed value changes here.

### Step 16 — `_shortest` (W2.1a)

- **Resolves:** groundwork for C6, C7.
- **Needs:** 11.
- **Commits:** `add`.

**Design.** `io/digits.jl`, the only place a value becomes decimal
digits:

```julia
# Fewest significant digits whose text parses back to x.
# Returns (negative, digits, exponent): value = ±0.d₁d₂… × 10^exponent.
function _shortest(x::DoubleFloat{F}) where {F}
    b = _exactbig(x)
    lo = ceil(Int, 2 * precision(F) * log10(2))
    hi = lo
    while !_roundtrips(x, b, hi); hi *= 2; end
    while lo < hi                                # least d that round-trips
        mid = (lo + hi) >>> 1
        _roundtrips(x, b, mid) ? (hi = mid) : (lo = mid + 1)
    end
    return _digits(b, lo)
end
```

*Sketch*; the linear search is *verified* in apothecary §5.1 (29 to 37
digits on random `Double64`, 41 for `Double64(1.0, 1e-40)`). The lower
limit is wrong as a *minimum*: a value equal to a `Float64` needs 17 or
fewer. Start the bisection at 1 for values with a zero low word, or
handle them by `Base.Ryu` on the high word, which is the common case and
must be fast.

Is "round-trips at `d`" monotone in `d`? Not strictly: a shorter string
can round-trip by luck where a slightly longer one, rounded differently,
does not. Bisection then finds *a* round-tripping length, not always the
least. Decide which is promised. Recommended: promise "round-trips, and
no longer than `⌈2p·log₁₀2⌉ + 3` digits when the low word is within `2p`
bits of the high word", and test that, not minimality.

`_digits(b, d)` uses `Base.MPFR` digit generation
(`Base.MPFR._string` is not public; `@sprintf("%.*e", …)` on a
`BigFloat` is, through `Printf`). Prefer the public route.

**Test first.** `test/conformance/text.jl`, new, with P-TXT over random,
sparse (`lo` 100 and 200 binades below `hi`), subnormal, extreme, and
special values for the three types: `parse(T, text) === x` where `text`
is assembled from the triple. Keys recorded as broken for `string`-level
properties until step 17.

**Review.** Time: `_shortest` on a random `Double64`, and on a sparse
one. State both in the docstring. It runs only when printing.

**Done.** The triple round-trips on every class.

### Step 17 — `string` and `print` (W2.1b)

- **Resolves:** C6, C7; the `string` row of F18.
- **Needs:** 16.
- **Commits:** `fix`.

**Design.** `Base.print(io, x)` formats the triple the way `Float64`
does: positional notation for exponents in `−5:20`, scientific otherwise,
a trailing `.0` on integers, `Inf`, `-Inf`, `NaN`. `string(x)` is
`Base`'s, through `print`; delete the package's `Base.string` methods and
define `print` (or `show` plus `print`) only. Complex values need no
method: `Base` prints `Complex{<:AbstractFloat}` through `show` of the
parts.

**Implement.** `io/string.jl`. The `Float128` call at line 3 goes.

**Test first.** P-TXT keys from step 16; `string(Double64(1.0, 2.0^-200))`
round-trips; `string(Double32(1)/3)` has at most 17 digits;
`string(Double64(2))` is `"2.0"`.

**Corpus.** Every `string` subject changes. No numeric subject does.

**NEWS.** "Printed digits are the fewest that read back to the same
value: fewer for `Double32`, more for values with a far low word."

**Review.** Whether `string(Double64(2))` was `"2.0"` before; integral
values printing differently is what users see first. `stringtyped` still
uses word-level `string` of machine floats and is unaffected.

**Done.** `grep -c Float128 src/io` is 0.

### Step 18 — `show` (W2.2, W2.3)

- **Resolves:** C5, C8.
- **Needs:** 17.
- **Commits:** `fix` (`repr` and `:typeinfo`), `fix` (compact), `drop`
  (one-argument `show`).

**Design.** Apothic §4.3:

```julia
function Base.show(io::IO, x::DoubleFloat{F}) where {F}
    if get(io, :compact, false)::Bool
        _print_rounded(io, x, 6)
    elseif get(io, :typeinfo, Any) === DoubleFloat{F}
        print(io, x)
    else
        print(io, _macro_prefix(F), '"'); print(io, x); print(io, '"')
    end
end
```

`_print_rounded(io, x, 6)`: six significant digits of the *value*, by
`_digits(_exactbig(x), 6)` with trailing zeros removed, or, when the low
word cannot affect six digits, the `Float64` compact form of the high
word. The second is the fast path; prove the condition or do not take
it. `show(io, ::MIME"text/plain", x)` at the REPL should print bare
digits (as `Float16` does: the REPL shows `Float16(0.1)` as `0.1`), so
define it as `print(io, x)`.

Delete the `Complex` `show` methods if `Base`'s give the same text once
the real `show` is right; they exist today to implement compact form.

**Test first.** `eval(Meta.parse(repr(x))) === x`;
`repr([x]) == "Double64[0.333…]"` with bare digits;
`repr(Complex(x, x))` round-trips; a 2×2 matrix and a 2-vector show the
same six digits; `sprint(show, x; context = :compact => true)` of
`Double64(1)/3` is `"0.333333"`.

**Corpus.** `show` and `repr` subjects change.
**NEWS.** "`repr(x)` is `df64\"…\"` and reads back exactly. Arrays show
six significant digits per element."

**Review.** `Double16` and `Double32` prefixes. Non-finite values:
`repr(Double64(Inf))` must parse (`df64"Inf"`). Negative values in a
complex number. Printing inside `Dict`, `Pair`, `Tuple`, named tuples,
and `DataFrames`-style tables, where `:typeinfo` is absent and
`:compact` may be set.

**Done.** P-TXT `repr` keys gone.

### Step 19 — `Printf` (W2.4)

- **Resolves:** C9.
- **Needs:** 17.
- **Commits:** `fix`.

**Design.** `Printf.tofloat(x::DoubleFloat) = _exactbig(x)`; delete
`io/show.jl:1, 47–52`. New file `io/printf.jl`. `tofloat` is not public:
a test pins `@sprintf("%.30f", x)`, `%e`, `%g`, and `%a` against the
same call on `_exactbig(x)`, on Julia 1.12 and current.

**Review.** `Printf.tofloat` exists on 1.12 (R4's minimum); confirm in
CI, not locally. Remove `ini_dec`, `fix_dec` from the non-public list of
step 15.

**Done.** `@sprintf("%.30f", Double64(1)/3)` shows 30 correct digits.

### Step 20 — `showtyped`; Gate 2 (W2.5)

- **Commits:** `fix`.

`showtyped(x)` prints `Double64(hi, lo)` with each word in `Float64`'s
own shortest form (it already does, through `string` of the words).
Verify `eval(Meta.parse(stringtyped(x))) === x`, which now relies on the
constructor leaving a normalized pair unchanged. Complex form likewise.

**Gate 2.** P-TXT passes for the three types. `broken.txt` has no
`text/` key. Tag `2.0.0-alpha.2`.

## 7. Stage 3: contract

### Step 21 — Route records and their suite (W3.1, W3.5a)

- **Resolves:** groundwork for F6, F7.
- **Commits:** `add`, `add`.

**Design.** `routes/types.jl`, `evaluate.jl`, `guarantee.jl` as apothic
§4.4. Decisions to make in this step, because every later step copies
them:

1. **Predicates on what?** `admits` takes the value, not the head, so a
   route can test the low word.
2. **Float type of `valid`, `measured`, `bound`.** `Float64` for all
   three pair types.
3. **Kernel signature for two-argument functions.** `evaluate(rs, x, y)`
   as a second pair of methods; decide now, not at `atan(y, x)`.
4. **`_BatchKernel` stays** as the pair `(eligible, evaluate)` and gains
   a wrapping `Route`; `routes/batchrecords.jl` moves into
   `routes/types.jl`.
5. **`Guarantee`** is a plain struct with the fields of apothecary §7.4
   and a `show` method that prints one line.

`test/routes.jl`: the six properties over `methods(routes)`, passing
vacuously. Reflection over `methods(routes)` is *not measured*
(apothic §7): each method's signature gives `typeof(f)` and `T`;
recover `f` by `sig.parameters[2].instance`. Prototype this first; if a
`routes` method on a non-singleton callable defeats it, fall back to a
registry tuple that a test compares with `methods(routes)`.

**Test first.** A three-route toy function in the test: inlines (no
`:call` or `:invoke` to `evaluate` in `@code_typed`), `@allocated` zero.

**Done.** The suite runs; `routes(sin, Double64)` is `()`.

### Step 22 — Arithmetic audit (W3.2)

- **Resolves:** apothecary §6.2; F12; N10.
- **Needs:** 21.
- **Commits:** `move` (comments to docstrings, dead code out), `add`
  (`routes` for arithmetic), and `fix` only if a kernel is replaced.

**Design.** For each function of `arith/kernels.jl`: place it beside the
algorithm of Joldes, Muller, Popescu (2017) it claims, line by line, and
write a docstring with the citation, the bound, and the preconditions.
Outcomes per kernel:

| Outcome | Record |
|:--|:--|
| Matches the paper | Tier `bounded`, bound and algorithm number |
| Differs | Tier `sampled`, with the difference described and the sampled bound from the report job |
| Dead | Deleted |

Start with these, which are already known to be doubtful: the
commented-out `mul_fpdd_dd` and the uncited live one
(`kernels.jl:25–44`); the "Algorithm 9" comment inside `sub_dddd_dd`
(line 290, F12); `dvi_dddd_dd`, which apothecary calls "a variant";
`sqrt_dd_dd`, `inv_dd_dd`, `cbrt_dd_dd`, `fma`, which have no citation;
the trailing-underscore variants (`add_dddd_dd_` and so on), whose
purpose (a non-FMA or batch form) must be stated or they go.

Subtraction as "Algorithm 6 reworked" needs an argument, not a comment:
`x − y = x + (−y)` and negation is exact, so the bound carries over if
the code is Algorithm 6 applied to `(−yhi, −ylo)`. Check that it is.

**Amended by D29 and D30.** By this step the operators already call the
total forms (M4a, in Stage 1): the guard that cost G1 is gone, G4 and G5
are closed, and the head sum of addition is `two_sum_ord`. What remains
for the audit is M4b and M5b of `gpu32_meld.md`, done before the
docstrings are written so that the audit lands on the kernels that stay.

1. The trailing-underscore variants are the cores. State that and drop
   the suffix (`move`).
2. Rewrite each core by the contraction rule: a product whose error is
   wanted is a `two_prod`; a product that is only added is an operand of
   `fma`. `mul_dddd_dd` (`t1 = xhi*ylo; t2 = xlo*yhi; t = t1 + t2`) is
   the first. One `fix` and one pull request per kernel. An `fma` in
   place of a product and a sum is not the cited algorithm verbatim; the
   docstring says what is implemented and the tier follows the table
   above.
3. `sqrt`, `cbrt`, `hypot`, `fma`, `ldexp`, `frexp`, and integer powers
   become total word functions (M5b); `cbrt` loses its `Float64`
   constant (G6).

Predicted corpus change: results in the last bit where a kernel is
rewritten, on all three types, and nothing else. Property P-CONTRACT (no
`fmul` whose only use is an `fadd` or `fsub` in a kernel's optimized IR)
is added first with the present offenders listed, and the list empties.
Benchmark: host arithmetic no slower than `release-1.13`. NEWS: "Results
of `*`, `inv`, `hypot`, and `cube` may differ from 1.x in the last bit;
they now agree between a CPU and a GPU."

**Review.** A second person, or a second session given only the paper
and the kernel, repeats the comparison for `+`, `*`, `/`. Close the
*confirm* item on the `5u²` multiplication bound here with the citation.

**Done.** `guarantee(+, Double64)` and relatives return a value; every
kernel has a docstring; no commented-out code in `arith/`.

### Step 23 — `floatmin_full`; reflection in one place (new)

- **Resolves:** F5.
- **Commits:** `add`, `move`.

`floatmin_full(::Type{DoubleFloat{F}}) = DoubleFloat{F}(ldexp(floatmin(F), precision(F)))`
in `core/reflection.jl`; `2^-969` for `Double64`. Move `precision`,
`eltype` (delete: `Base` supplies it), and the `@eval` at
`type.jl:175` there. Route tests use it as the lower end of the
`forward` metric.

By D25 there is a second method,
`floatmin_full(::Type{DoubleFloat{F}}, mode::Symbol)`, for `mode === :flush` returning
`ldexp(floatmin(F), 2precision(F))`: `2^-78` for the `Float32` pairs, the
threshold on a device that flushes subnormals to zero. The word suites
run under `set_zero_subnormals(true)` with this value as their lower end.

### Step 24 — Scalar families as routes (W3.4)

- **Resolves:** F6, F8 (source side).
- **Needs:** 21.
- **Commits:** per family: `move` (split the file), `move` (kernels out
  of branch chains), `add` (routes and metadata).

One pull request per family, in this order: `exp`, `log`, `pow`,
`hyperbolic`, `trig`, `arctrig`, `archyperbolic`, `double32` and
`widened`, `complex`.

**Procedure for one family.**

1. **Split.** `git mv` and cut so the family has one file
   (`explog.jl` + `fast_explog.jl` → `exp.jl`, `log.jl`, `pow.jl`;
   `trig.jl` + `local_hyperbolic.jl` → `trig.jl`, `trigpi.jl`, and the
   hyperbolic part to `hyperbolic.jl`). Tables go to
   `constants/tables.jl`. Remove the nested `include`. Corpus unchanged.
2. **Read the branch chain** of each entry point and write it down as a
   table: condition, kernel, range. This table is the review artifact.
3. **Extract** each arm into `_name_region(x)` with a one-line
   precondition. No arm may test admission of another arm.
4. **Declare** a `Route` per arm. `valid` comes from the mathematics of
   the kernel (where its series or table is defined); `measured` from the
   accuracy report. If they are the same numbers today, that is F6: find
   the real `valid` or say in `source` that it is unknown and equal to
   `measured`.
5. **Entry point** becomes `evaluate(routes(f, T), x)`.
6. **Check.** Corpus unchanged. Benchmark within noise for that family.
   The six route properties pass at 10⁴ samples.

**The fallback** (apothic Stage 3): if step 5 costs time, keep the
hand-written chain as the `Base` method, declare the routes beside it,
and add a test that `evaluate(routes(f, T), x) === f(x)` on every corpus
input. Record it in the route's `source`.

**Family notes.**

| Family | Watch for |
|:--|:--|
| `exp` | `explog.jl:564, 744` use `setprecision(prec) do`: a global while it runs. Replace by `BigFloat(…; precision)` arguments |
| `log` | The MPFR `ccall`s (`explog.jl:296–355`) are a route of their own, tier `sampled` or `exact` rounding of an MPFR result; say which |
| `trig` | The `Float128` arms stay as routes with the precondition "representable in `Float128`" until steps 29–33 |
| `arctrig` | Fifteen `@eval` methods become five parametric ones |
| `double32`, `widened` | "Computed in `Double64`" is a route: `x -> DoubleFloat{F}(f(Double64(x)))`, narrowing by step 3. By D21 and D22 the `Float64` route of `double32.jl` (`_double32_exact`, `_double32_split`) stays and is declared the same way; no `Double32` result changes for the device's sake. Where a family gains a word kernel for `GPUDouble32` (M8, M9, M11), that kernel is also listed for `Double32` only if it passes the family's benchmark gate there |
| `complex` | 955 lines; convert only what has a branch chain, leave algebraic compositions as plain methods with the weakest-tier rule |

**Done per family.** Its file reads top to bottom as constants, kernels,
routes, entry. **Done for the step.** No elementary entry point contains
a range literal.

### Step 25 — Batch kernels as routes (W3.3)

- **Needs:** 24.
- **Commits:** `move`.

`routes(f, T, Batch())` returns the batch routes;
`batch/simdmap.jl` reads them in place of `_batch_kernel`. Split
`simdmap.jl` into `blocks.jl` (overlap, selection, repair) and
`simdmap.jl` (entry points, threading). Set `identical = true` only for
kernels where P-IDENT passes on every admitted corpus input; the eleven
candidates are listed in apothecary §7.5. `arith/batchops.jl` and
`batch/double32.jl` keep their places; add them to the tree listing in
`apothic.md` §3.1. This is also M13: a bounded `Double32` batch kernel is
retired only when the family's word kernel subsumes it with the same
bits on its range.

**Corpus.** Unchanged for every batch subject.

### Step 26 — `public` (W3.5b)

- **Resolves:** C14.
- **Commits:** `add`.

One `public` statement in the module file after `export`, with the names
of apothecary §9's second row less `normalize` (D17). No version guard
(R4). Each name needs a docstring before step 27's gate, not before this
step.

### Step 27 — Docstrings and doubtful exports; Gate 3 (W3.6)

- **Resolves:** C15.
- **Commits:** `add` per group of names; `drop` for names removed.

**Design.** The template of apothecary §10.2. For the 29 undocumented
exports, and the 13 "document or remove" names of §9, decide each:

| Decision | Names (recommended) |
|:--|:--|
| Document, keep exported | `HI`, `LO`, `HILO`, `ulp`, `square`, `cube`, `agm`, `agm1`, the three string macros |
| Document, make public only | `intpart`, `fracpart`, `randpm`, `showtyped`, `stringtyped`, `MultipartFloat` |
| Deprecate (step 38) | `nan`, `inf`, `posinf`, `neginf`, `showall`, `isposinf`, `isneginf`, `@via_df64`, `@via_df32`, `lgamma` |
| Remove or deprecate, ruling needed | `fmod`, `sld`, `tld`, `signs`, `spread`, `isnonzero`, `isnonpositive`, `isnonnegative`, `isfractional`, `isnormal`, `issquare`, `matrixfunction` |
| Belongs to `Base` from 1.13 | `ispositive`, `isnegative`: export only on 1.12 |

For the fourth row, the test is use: search the registered dependents
(the downstream job's list) for each name. A name no dependent uses is
deprecated; one that is used is documented.

Doctests are written now, after Gate 2, and run in the docs build.

**Device steps (D30).** M4b, M5b, M6, M7, M8, and M13 are in by here.
`GPUDouble32` is exported and has its docstring; so has `devicecheck`.
`@gpu32_str` is exported with it (D31). Its host contract is in: P-ORD,
conversion, `hash`, and P-TXT with `repr` as `gpu32"…"` (criterion
9 (f)).

**Gate 3.** Release criteria 2, 3, 4 of apothecary §13.
`checkdocs = :exports` passes. For the device carrier: criterion 9 (a) to
(c) for arithmetic, exponentials, and logarithms, with P-DEVICE on the
CUDA control; and the report of one `devicecheck` run on a device that
has no `Float64` is committed. If that report departs from the machine
model of `gpu32_meld.md` §2 (L0), the departure is resolved in the word
layer before the tag, since the tag fixes the cores. Tag `2.0.0-beta.1`.

## 8. Stage 4: structure

### Step 28 — Gate harness (W4.0)

- **Commits:** `add`.

`test/gate.jl`: for a candidate and the route it would replace, the four
conditions of apothecary §8.1 at 10⁶ samples, on two input classes
(within 113 bits; wide), with endpoint-biased sampling next to every
zero, pole, and domain end, and the constructed cases as named tests.
Output is a table that goes into the pull request.

**Done.** Run on the present `Float128` routes, it reproduces the table
of apothecary §8.1 to within sampling.

### Step 29 — `sinpi`, `cospi` (W4.2)

- **Resolves:** F18 (unconditional part).
- **Commits:** `fix`.

**Design.** Apothic §4.6, *verified* (error ≤ 0.82 `ε_D` on four input
classes, 126 ns). Add the explicit branches the prototype lacks: an
integer argument returns a zero of the right sign for `sinpi`; a
half-integer returns an exact zero for `cospi`; `±1` exactly otherwise at
the extrema. Signs follow `Base.sinpi(::Float64)` case by case; tabulate
them in the test. `tanpi`, `sincospi`, `cispi` use the same reduction
once, not `sinpi(x)/cospi(x)` twice.

New file `elementary/trigpi.jl`, with routes. `_reduce_half` goes in
`elementary/reduce.jl`.

**Corpus.** `sinpi`, `cospi`, `tanpi`, `sincospi`, `cispi` change
everywhere.
**NEWS.** "`sinpi` and `cospi` are accurate to the last bit or two for
every argument and exact at integers and half-integers."

### Steps 30–34 — Gated `Float128` replacements

One pull request each, merged whichever way the gate falls
(apothic Stage 4).

| Step | Function | Candidate | Note |
|--:|:--|:--|:--|
| 30 | `sinh`, `cosh` above 709 (W4.1) | `exp(x − ln2)` with two-word `ln2` | The band is narrow (709 to 710.5); the simplest candidate is likely to pass |
| 31 | `asin`, `acos`, `acsc`, `asec`, `acot` (W4.3) | `atan` and `sqrt` kernels, with `1 − x²` formed as `(1 − x)(1 + x)` exactly near ±1 | `acos(Double64(1.0, -2.0^-120))` must return `1.23e-18` |
| 32 | `atan(y, x)` (W4.4) | Quotient, unary `atan`, quadrant correction with two-word `π` | All sixteen signed-zero and infinity cases of `Base.atan(y, x)` as named tests |
| 33 | `sin`, `cos`, **`tan`** for large or wide arguments (W4.5, N7) | One reduction modulo `π/2`: `BigFloat` first, native Payne–Hanek if the gate's speed condition fails | `_tan_wide` and `_tan_mpfr` are served by the same reduction; retire both if it passes |
| 34 | `sqrt(::ComplexDF64)` (W4.9) | The generic `Complex` method on the real `sqrt` and `hypot` kernels | Restores the subject to the corpus on ARM macOS |

For each: the candidate is a new kernel and a new `Route`; if it passes,
the `routes` tuple names it in place of the `Float128` route (`fix`,
with corpus change on that function's affected range); if not, the
`Float128` route gains its `precondition` string and the candidate stays
in `test/gate.jl` with its numbers.

### Step 35 — Extensions for linear algebra and special functions (W4.6a, b)

- **Resolves:** D7; part of C17.
- **Commits:** `move` ×2, `add` (error hints), `config`.

**Design.** Decide the split of `linalg/` by one test per function:
does it call GenericSchur or GenericLinearAlgebra? `eigen.jl` does
(all of it). For `matfun.jl`, `matrixfunction.jl`, `sylvester.jl`: grep
each function for `schur`, `eigen`, `svd`. Those that do go to
`ext/DoubleFloatsGenericLinearAlgebraExt/`; `ddmatmul.jl` becomes
`linalg/matmul.jl` and stays.

`special/bessel.jl`, `gamma_erf.jl`, `elliptic.jl` go to
`ext/DoubleFloatsSpecialFunctionsExt/` (which requires Quadmath, as
apothecary §8.2 lists); `agm.jl` to `elementary/agm.jl`. The exports of
`erf`, `gamma`, the Bessel names, `ellipk`, `loggamma`, `lgamma` go:
they belong to SpecialFunctions, and an extension cannot export.

Error hints, in the core's `__init__`:

```julia
Base.Experimental.register_error_hint(MethodError) do io, exc, argtypes, kwargs
    if exc.f in (eigen, eigvals, schur, svd) && _has_double(argtypes)
        print(io, "\nLoad GenericLinearAlgebra and GenericSchur for this function on DoubleFloat matrices.")
    end
end
```

*Sketch.* `erf` and the others are not known to the core once
SpecialFunctions is weak; match on `nameof(exc.f)` and the module name
as strings.

**Test.** In a temporary environment with only DoubleFloats:
`Base.loaded_modules` holds no GenericLinearAlgebra; `eigen` on a
`Double64` matrix throws a `MethodError` whose text contains the hint.
With the packages added, the present `test/unit/eigen.jl` passes.

**Corpus.** Unchanged, with the extension packages loaded in the test
environment.

**NEWS.** "`eigen`, `schur`, `svd` need `using GenericLinearAlgebra,
GenericSchur`; `erf`, `gamma`, and the Bessel functions need
`using SpecialFunctions`."

**Review.** This breaks dependents that relied on DoubleFloats loading
those packages. Run the downstream job on this pull request, not at the
release candidate.

### Step 36 — Quadmath extension (W4.6c)

- **Needs:** R3's retained list empty after steps 29–34.

If any gated kernel was retained, this step does not happen in 2.0;
Quadmath stays in `[deps]` and `contract/quadmath.jl` stays in the core
(apothecary §8.1). Otherwise: `contract/quadmath.jl` moves to
`ext/DoubleFloatsQuadmathExt/` with the `Float128` promotion row of
§4.4, and the helper names `Double64Float128` and relatives move with
it for the special-functions extension to use.

### Step 37 — Precompile workloads (W4.6d)

- **Resolves:** C17.

`PrecompileTools.@compile_workload` in the core: construct, add,
multiply, divide, `sqrt`, `exp`, `log`, `sin`, `string`, `show`, `parse`
for `Double64`; a 4×4 product and `lu`. In the linear-algebra extension:
`eigen` and matrix `exp` on 4×4. Measure first-call time for each
documented entry point in a fresh process; the criterion is under half a
second. PrecompileTools becomes a dependency: that is a new non-standard
package in `[deps]`, which release criterion 6 as written forbids.
Either amend the criterion or use plain `precompile` statements
generated once; decide here.

### Step 38 — Reduced exports; `deprecated.jl` (W4.7)

- **Commits:** `drop`.

One file, `src/deprecated.jl`, included last. Each name of step 27's
"deprecate" row as `Base.@deprecate` or a function calling
`Base.depwarn`; `macros.jl` moves into it; `normalize` (D17) too. The
Unicode operators leave `export` and join `public` (D9). Test: each
deprecated name warns (`@test_deprecated`) and returns what it did.

### Step 39 — Transparent broadcast; Gate 4 (W4.8)

One `copyto!` method on `Broadcasted` in `batch/broadcast.jl`
(apothecary §7.5). Merge only if P-IDENT holds on every CI platform for
the eleven kernels and the invalidations job shows no rise. Otherwise
the file is not created and nothing else changes.

**Device steps (D30).** M9, M11, and M12 are in by here: every family.

**Gate 4.** Release criteria 5, 6, 7. For the device carrier: criterion
9 (a) to (c) for the whole device set, and the gating floors of
`gpu32_meld.md` §5.2 on the CUDA control. Tag `2.0.0-beta.2`.

## 9. Stage 5

### Step 40 — Release candidate

As `apothic.md` Stage 5, W5.1 to W5.7, with four additions from this
document: the rows N1–N10 are in the ledger and marked done, and G1–G8
with them; rulings D17–D31 are in apothecary §2 and are checked against
the released behaviour (W5.5);
M10 and M14 are done, which is to say `GPUDouble32` is qualified on a
device without `Float64` on the candidate commit by release criterion 9
(d) and (e), the record is under `docs/reports/device/`, and the
generated support table names each qualified back end with that record;
`apoth_remains.md`, this file, and the four GPU documents leave `docs/`
with the other scaffolding (W5.7).

## 10. Risks specific to this sequence

| Risk | Step | Answer |
|:--|--:|:--|
| A load-time constant changes bits when construction becomes exact | 2 | Examine each changed constant subject; a changed constant is a separate `fix` with its own line |
| Narrowing with the low word changes every `Double32` elementary result | 3 | Intended; reviewed against the list in `widened.jl`; accuracy tolerances tightened afterwards |
| A kernel relied on `NaN == NaN` or on `Int64(x)` rounding | 4, 9 | The corpus shows it; internal conversions are made explicit in a `move` before step 9 |
| Promotion change alters element types in client array code | 12 | Upgrade-guide line with the remedy; downstream job |
| Unit tests pass only under the loose `isapprox` | 12 | Give each an explicit, justified `rtol` before the fix |
| `_shortest` is not minimal | 16 | Promise round-trip and a length bound, not minimality |
| `methods(routes)` reflection is fragile | 21 | Prototype first; registry tuple checked against `methods` as the fallback |
| PrecompileTools conflicts with "standard libraries only" | 37 | Decide between amending criterion 6 and plain `precompile` statements |
| Total operators change `Double64` results beyond the predicted cases, or slow `Double64` (the guarded form was measured for `Double32` only: 7 to 58% faster) | M4a | One kernel per pull request; the grid test of M3 is written first and the corpus diff is read against it |
| The select-only rounding functions are slower on the host than the branching ones | 8 | Benchmark both; the guarded pattern of the operators is available, with the same bits |
| 2.0 waits on a device without `Float64` | 27, 40 | Gate 3 requires the first probe run there; start looking at M1. The criterion is not met by a device that has `Float64` |
| The trigonometric reducer (M9) is the last new numerical code before Gate 4 | 28–33 | Its sizes are fixed at M7; its reference reducer is written first |

## 11. What was run for this document

| Claim | Result |
|:--|:--|
| `Float32(x::Double64)` rounds twice | `Float32(Double64(1 + 2^-24, 2^-80))` is `1.0`; wrong on 22,244 of 200,000 inputs biased toward ties |
| `_round_to` (step 3) | 0 wrong of 200,000 against `BigFloat` |
| Narrowing constructor (step 3) | 0 wrong of 200,000: normalized, and equal in value to `F(x) + F(x − F(x))` |
| `hi = F(x)`, `lo = F(x − hi)` is not always normalized | The same 22,244 cases |
| `round`, ties to even (step 8) | 0 wrong of 200,000 against `BigFloat` |
| `rand` grid from integer bits (step 13) | Exact and normalized on 100,000 draws, `Float64` only; the high word can be `1.0` |
| `Base`'s generic `isapprox` on pairs (step 12) | Gives the required results by `invoke`; `NaN ≈ NaN` remains `true` until `==` is fixed |
| `Double32(1) == Double64(1)` | Ambiguity error |

| `<=` body (step 4) | 0 wrong of 289 ordered pairs |
| `rand` grid for `Float16` (step 13) | Exact, including subnormal low words |

Not run: every body marked *sketch*; the promotion methods of step 12;
`_round_to` and the narrowing constructor for `Float16` targets; `rand`
for `Float32`.
