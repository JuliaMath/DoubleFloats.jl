# Apoth remains

What `apothecary.md` and `apothic.md` require of `src/` that the source does
not yet do. Measured on branch `stage1` at `d1a0a4a4`, Julia 1.13.3, x86_64
Linux, 2026-11-26.

## 1. Method

1. **Requirements** were taken from five places: the ledger (apothecary
   §12); the work items (apothic §5); normative rules that have no ledger
   row (apothecary §3–§10); the target tree (apothic §3.1); and findings in
   `checkpoint.md` that never entered the ledger.
2. **Evidence** is behaviour first: one probe per requirement, run against
   the working tree. Static search of `src/` second, for requirements with
   no observable behaviour (structure, source practice). `checkpoint.md`
   was treated as a claim to check, not as evidence.
3. **Cross-check**: `test/conformance/broken.txt` (103 keys). Every key
   agrees with a probe below; no probe contradicts the file.
4. **Scope** is `src/`. Work that lives only in `docs/`, `test/`, or CI is
   listed in §8 without detail.

Status words: **done** (behaviour matches the design), **partial**, **open**
(nothing in the source yet), **gated** (open, and waits on R3's gate).

Not checked: `Double16` and `Double32` beyond what the conformance keys
record; any platform but this one; accuracy of any kernel; benchmarks.

## 2. Summary

Rows of the tables in §3 and §4, counted by status:

| Stage | Rows | Done | Partial | Open |
|:--|--:|--:|--:|--:|
| 0 ground | 5 | 2 | 3 | 0 |
| 1 correctness | 18 | 1 | 3 | 14 |
| 2 text | 5 | 0 | 0 | 5 |
| 3 contract | 7 | 0 | 0 | 7 |
| 4 structure | 4 | 0 | 0 | 4 |

Of the ledger rows that concern `src/`, one is done (F2) and three are
partly done (F3, F4, F17). The `modf` fix is also in, and has no ledger
row. Stage 0 is complete except for three deferrals it recorded itself.
Everything from W1.3b on is untouched, as the checkpoint says. §7 lists
things in the source that the plans do not account for.

## 3. Stage 0: what the ground work left

| Item | Status | What remains in `src/` |
|:--|:--|:--|
| W0.7 tree | partial | See §6: 14 target files do not exist yet, 9 present files have no place in the target |
| W0.8 sealed struct | partial | The struct is `DoubleFloat{T}` with no bound, so `DoubleFloat{Double32}` can still be named (`core/type.jl:10`). `unsafe_double` and the normalizing outer constructor are in place |
| W0.9 imports, type loops | partial | 19 `@eval` sites in 12 files remain. `import Printf: ini_dec, fix_dec` remains (`io/show.jl:1`). Three lines per type instead of one parametric method are common (`convert.jl:1–10`, `type.jl:135–183`, `constructors.jl:30–44`, the 15 methods of `arctrig.jl:1–7`) |
| W0.6 formatting | done, with residue | 77 lines end in `;` |
| W0.1 | done | |

## 4. Ledger, row by row

### 4.1 Stage 1

| ID | Status | Observed today | Where |
|:--|:--|:--|:--|
| F1 hash | open | `hash(Double64(0.5)) == hash(0.5)` is `false`; `haskey(Dict(Double64(2) => 1), 2.0)` is `false` | `core/type.jl:186–194`; two of the three methods are for nested types |
| F2 raw constructor | **done** | `Double64(1.0, 1.0)` stores `(2.0, 0.0)`; `isnormalized` exists | `core/type.jl:34`, `core/predicates.jl:130` |
| F3 mixed `isapprox` | partial | `isapprox(Double64(1), 1.0; rtol = 1e-3)` works. `isapprox(Double32(1), Double64(1); rtol = 1e-3)` throws ``UndefVarError: `norm` `` | `contract/approx.jl:44`, the stray `norm = norm` |
| F4 exact integers | partial | Exact for `Int128(2)^100 + 1` and `big(2)^105 + 1`. Inexact for `2^62 + 1` and `typemax(Int64)` | `core/type.jl:167` builds from `Int64` through one `Float64`; `convert.jl:12` does `T(x)` |
| F11 nested types | open | `DoubleFloat{Double32}` is a type. Dead methods remain | `convert.jl:38–44`, `widened.jl:39–40`, `type.jl:191–194` |
| F13 `NaN == NaN` | open | `true` | `contract/compare.jl:6–11` compares words with `===` |
| F14 `isless`, `isequal`, `sort` | open | `isless(-0.0, 0.0)` is `false`; `sort` gives `[1, NaN, -1, -0.0, 0.0, Inf]` | `compare.jl:19–24`: `isless` is `<` |
| F15 exact mixed comparison | open | `Double64(1)/3 == 1//3` is `true`, and so is `== big(1)/3` | `compare.jl:26` on: the other operand is converted to the pair type first |
| F16 `decompose`, `Rational` | open | `Base.decompose(x)` throws ``UndefVarError: `decompose` `` for `Double64` and `Double32`; `Rational(x)` is a `MethodError` | `core/type.jl:198–203` calls a bare `decompose` that is not imported |
| F17 two infinities | partial | `Double64(Inf)` stores `(Inf, Inf)`; overflow stores `(Inf, 0.0)`; the pair constructor writes `(Inf, 0.0)` (R7 done). `==` reads only `hi` for infinities; `<`, `<=` and `isequal` still read `lo` | `compare.jl:12–17` |
| C1 integer conversion | open | `Int64(Double64(2.5))` is `2`; `convert(Int, …)` is `2`. `Int64(Double64(typemax(Int64)))` throws, through F4 | `core/constructors.jl:9–13`, `convert.jl:14–17` (which also ignores `I` and returns `Int64`) |
| C2, C3 parse errors | open | `tryparse(Double64, "x")` and `parse(Double64, "x")` throw `MethodError: Double64(::Nothing)`; `Double64("x")` throws `ArgumentError` | `io/parse.jl` |
| C4 global precision | open in source | Six `setprecision`/restore pairs with no `try`. The probe saw the precision restored after a bad parse, because the failure came after the restore; a throw between the two lines would leak it | `io/parse.jl:3–29, 69–90` |
| C10 promotion | open | `Double32 + Float64` is `Double32`; `Double16 + Float32` is `Double16`; `Double64 + Float128` is `Double64` | `contract/promote.jl:4–6`, `contract/quadmath.jl` |
| C11 `rationalize` | open | `rationalize(x)` is `1//4`; with `tol = 1e-2` it is `1//3` | default tolerance |
| C12 `randpm`, `rand` grid | open | `randpm(Xoshiro(1), Double64)` is a `MethodError`. `rand` has a nonzero low word but builds it by `frexp`/`ldexp` and a random sign, not as the `2^-2p` grid of §9 | `random/rand.jl:1–15, 27–74` |
| C13 `@via_df32` | open | The three-array form returns `Vector{Float64}` | `macros.jl:36` |
| C16 ambiguities | open | `Test.detect_ambiguities` finds 12 | |

### 4.2 Stage 2

| ID | Status | Observed today | Where |
|:--|:--|:--|:--|
| C5 `repr` | open | `repr(x)` is bare digits; `eval(Meta.parse(repr(x))) === x` is `false`; no `:typeinfo` handling | `io/show.jl:3–11` |
| C6 sparse low word | open | `string(Double64(1.0, 2.0^-200))` is `"1"` | `io/string.jl:3`, through `Float128` |
| C7 `Double32` digits | open | `string(Double32(1)/3)` prints 35 digits | same |
| C8 compact | open | Compact form prints `string(x.hi)`, 16 digits; a matrix shows 16 digits and a vector 35 | `io/show.jl:4–6` |
| C9 `@sprintf` | open | `@sprintf("%.30f", x)` prints the `Float64` digits. No `Printf.tofloat` method; `ini_dec`, `fix_dec` overloads remain | `io/show.jl:47–52` |

Also open here: `io/digits.jl` and `_shortest` do not exist; the
one-argument `show(x)` methods remain (`io/show.jl:25–27`); `showtyped`
prints 17-digit words, not shortest form.

### 4.3 Stage 3

| ID | Status | Observed today |
|:--|:--|:--|
| F5 `floatmin_full` | open | Not defined |
| F6, F7 routes and tiers | open | `Route`, `Tier`, `Metric`, `evaluate`, `routes`, `guarantee`, `route` are all undefined. `routes/` holds only `_BatchKernel`, `_BatchRepair`, `_BatchAlternatives` |
| F12 misplaced comment | open | The "Algorithm 9" comment still trails a line inside `sub_dddd_dd` (`arith/kernels.jl:290`) |
| C14 `public` | open | No `public` declaration anywhere; `simdmap!` is neither exported nor public |
| C15 docstrings | open | 29 of 68 exports have none: the five macros, `HI`, `LO`, `HILO`, `MultipartFloat`, `agm`, `agm1`, `cube`, `square`, `ulp`, `fmod`, `fracpart`, `intpart`, `issquare`, `lgamma`, `loggamma`, `matrixfunction`, `nan`, `inf`, `posinf`, `neginf`, `randpm`, `showall`, `showtyped`, `signs` |
| §6.2 arithmetic audit (W3.2) | open | Kernels carry one-line comments, no docstrings. See §7 item 6 |
| W3.4 family files | open | Every elementary entry point is a hand-written branch chain; no kernel is separated from its admission test |

### 4.4 Stage 4

| ID | Status | Observed today |
|:--|:--|:--|
| F18 `Float128` in the core | open | Sites listed below |
| C17 first-call time, extensions | open | No `ext/`; no `[weakdeps]`; no precompile workload; no error hints. `using DoubleFloats` loads GenericLinearAlgebra, GenericSchur, Quadmath, SpecialFunctions |
| §9 surface (W4.7) | open | No `deprecated.jl`, no `depwarn`. All 13 "document or remove" names, the four Unicode operators, the eight deprecated names, and the SpecialFunctions names are still exported |
| W4.8 broadcast path | open | No `Broadcast` method |

`Float128` sites outside `contract/quadmath.jl` and `special/`:

| Function | Site | Plan item |
|:--|:--|:--|
| `string` | `io/string.jl:3` | W2.1, unconditional |
| `sinpi`, `cospi` (and `tanpi`, `sincospi`, `cispi` through them) | `elementary/trig.jl:310, 316` | W4.2, unconditional. `sinpi(Double64(1))` returns `8.67e-35`, not zero |
| `sin`, `cos` for `abs(x) ≥ 6.28125` | `trig.jl:236, 247` | W4.5, gated |
| `asin`, `acos`, `acsc`, `asec`, `acot` | `elementary/arctrig.jl:1–7` | W4.3, gated. `acos(Double64(1.0, -2.0^-120))` returns `0.0` |
| `atan(y, x)` | `arctrig.jl:45–47` | W4.4, gated |
| `sinh`, `cosh` top band | `elementary/hyperbolic.jl:16, 40` | W4.1, gated |
| `sqrt(::ComplexDF64)` | `elementary/complex.jl:13` | W4.9, gated |
| `tan`, wide argument | `trig.jl:276–282` (`_tan_wide`) | **none**; see §7 item 1 |

## 5. Normative rules with no ledger row

| Rule | Status | Observed |
|:--|:--|:--|
| §3.3 one generic `Real` constructor | open | Per-type copies and an `@eval` loop (`constructors.jl:18–40`); `Rational` and `Irrational` go through `BigFloat` at a fixed precision of 250, 122, or 60 bits |
| §3.3 `DoubleFloat(x::Integer, y::Integer)` | open | Always returns `Double64`, through `BigFloat` at the global precision (`type.jl:54`) |
| §4.2 narrowing conversion correctly rounded | not in plan | `Double32(x::Double64)` and `Double16(…)` keep only `HI(x)` (`type.jl:158–160`), so 48 bits become 24 |
| §4.5 `DomainError(x, "message")` | open | 17 of 18 throws pass only a string, so the string is reported as the offending value (`trig.jl:230–352`, `archyperbolic.jl:23–69`, `agm.jl:2`, `elliptic.jl:2`) |
| §4.5 no global state | open | `io/parse.jl` (C4). `explog.jl:564, 744` use the `do` form of `setprecision`, which restores but is still global while it runs |
| §6.4 no `@fastmath` | done | None in `src/` |
| §8.4 leading underscore on internal names | open | About 188 top-level function names lack one, against about 254 that have it; most of the 188 are internal (`add_dddd_dd`, `posnegzeros`, `Double64Float128`, …) |
| apothic §4.7 module file | partial | The explicit `using` lines and the layer-ordered include list are in place. Nested includes remain: `explog.jl:842`, `trig.jl:250`, `linalg/matrixfunction.jl:1–4`, `special/specialfunctions.jl`. `MultipartFloat` is declared in the module file, not `core/type.jl` |
| §8.2 `Project.toml` | open | `keywords`, `license`, `desc`, `repo` keys remain; all four non-standard dependencies are in `[deps]` |

## 6. Tree against apothic §3.1

Target files that do not exist:

`deprecated.jl`; `eft/sums.jl`, `eft/products.jl` (one `errorfree.jl`
holds both); `core/accessors.jl`; `contract/decompose.jl`,
`contract/hash.jl`; `routes/types.jl`, `routes/evaluate.jl`,
`routes/guarantee.jl`; `elementary/exp.jl`, `log.jl`, `pow.jl`,
`trigpi.jl`, `agm.jl`; `batch/blocks.jl`, `batch/broadcast.jl`;
`io/digits.jl`, `io/printf.jl`; `linalg/matmul.jl`; all of `ext/`.

Present files with no place in the target:

| File | Destination by the plan |
|:--|:--|
| `macros.jl` | `deprecated.jl` |
| `arith/batchops.jl`, `arith/mixed.jl`, `arith/nonfinite.jl`, `arith/README.md` | Not named. The plan's layer table allows batch arithmetic in `arith/`; the file list does not show it |
| `routes/batchrecords.jl` | `routes/types.jl` |
| `constants/triple_consts.jl`, `triple_pi.jl` | `constants/triple.jl` |
| `contract/quadmath.jl` | Quadmath extension, when R3's retained list is empty |
| `elementary/explog.jl`, `fast_explog.jl`, `local_hyperbolic.jl`, `complexpow.jl` | Split in W3.4 |
| `elementary/widened.jl` | Kept (plan corrected), but absent from the §3.1 listing |
| `batch/double32.jl` | Not named |
| `linalg/ddmatmul.jl`, `eigen.jl`, `matrixfunction.jl`, `support.jl` | `matmul.jl`, the extension, `matfun.jl` |
| `special/*` | The extension; `agm.jl` to `elementary/` |

Functions in a file the target assigns elsewhere: `hash`, `decompose`,
`precision`, and `eltype` are in `core/type.jl`; conversions out
(`Float64`, `Int64`, `BigFloat`) are in `core/constructors.jl`, which
should hold constructors and instead holds none of the pair constructors;
`clamp` and `lerpi` are in `contract/approx.jl`.

## 7. In the source, in neither plan

1. **An eighth `Float128` path.** `_tan_wide` (`trig.jl:276`) evaluates
   `tan` in `Float128` when the pair fits 113 bits and falls back to MPFR
   otherwise. It is correct on wide inputs, unlike the others, but it keeps
   Quadmath in the core and has no W4 item, no gate, and no place on R3's
   list.
2. **`normalize` means two things.** Apothecary §9 lists `normalize` as
   public and apothic §3.1 puts it in `core/accessors.jl` beside
   `isnormalized`, as if it normalized a pair. In the source,
   `normalize(x, y)` scales two values to unit hypotenuse
   (`arith/hypot.jl:30`), has a batch kernel, and shadows
   `LinearAlgebra.normalize`. No function normalizes a pair except the
   constructor. A ruling is needed on the name.
3. **`Base.decompose` throws for all three types, not only `Double64`.**
   Both methods call an unqualified `decompose` that the module never
   imports. `release-1.13` has the same two methods and no import either
   (read, not run), so this is not a regression. The ledger's "inexact for
   `Double32`" (F16) describes what the method would return if it ran; it
   does not run. W1.4a replaces both methods.
4. **`<=` on NaN depends on the stored low word.** `Double64(NaN) <=
   Double64(NaN)` is `false` here because that value stores `lo = NaN`. By
   reading `compare.jl:15–17`, a NaN with `lo = 0`, which the pair
   constructor now writes, compares `true`. Not run. The checkpoint's
   "`NaN <= NaN` is `true`" and this probe are both right for different
   stored forms, which is the defect D1 exists to remove.
5. **From the checkpoint, still open and without ledger rows:**
   `round(Double64(2.5))` is `3.0` (`arith/rounding.jl:83`);
   `isapprox(NaN, NaN)` is `true`, because `HI(x) === HI(y)` is tested
   first (`approx.jl:35`); the default `isapprox` tolerance is the `Float64`
   one; `csc` and `sec` are not `Base.csc` and `Base.sec`; about 20 uses of
   non-public `Base` names remain (`uinttype`, `MPFR.libmpfr`,
   `rtoldefault`, `lerpi`, `_cpow`, `mightalias`, `decompose`).
6. **The cited multiplication bound sits on dead code.** The "Algorithm 12,
   relative error ≤ 5u²" comment heads a commented-out `mul_fpdd_dd` marked
   "not quite right?" (`kernels.jl:25–35`). The live method is a different
   algorithm with no citation. `mul_ddfp_dd` carries the same comment on
   live code. W3.2 should start here.
7. **`convert(::Type{DoubleFloat{T}}, x::Tuple{T,T})`** builds a value with
   `unsafe_double` from client words (`convert.jl:46`). It is a public way
   around law 1.
8. **`eltype(::Double64)` methods** (`type.jl:178–183`) restate what `Base`
   gives every `Number`.

Found afterwards, while preparing `apoth_completing.md`:

9. **`Float32(x::Double64)` rounds twice.** It is `Float32(HI(x))`.
   `Float32(Double64(1 + 2^-24, 2^-80))` returns `1.0`; the value lies
   above the tie and rounds to `1.0000001`. Apothecary §4.2 lists this
   conversion as already correct.
10. **`==` between two pair types is an ambiguity error.**
    `Double32(1) == Double64(1)` throws `MethodError`. So does
    `isapprox` on that pair once the stray `norm` keyword is removed.
11. **`hi = F(x)`, `lo = F(x − hi)` is not always normalized.** When `lo`
    rounds to exactly half a unit of an odd `hi`, the pair must still pass
    through the normalizing constructor. Apothecary §3.3 gives the two
    assignments as the definition of a correctly rounded pair.

## 8. Outside `src/`

Open, by the same probes or by listing: `ext/`; `test/routes.jl`;
`test/gate.jl`; `test/conformance/` has no file for text (P-TXT);
`NEWS.md` upgrade-guide lines; the manual re-layering (W3.8); the report
and downstream CI jobs. The current confirmation list supersedes the
arithmetic and FMA items from this snapshot.
[Current confirmations](../docs/reports/release-readiness.md#confirmations)

One local matter: the ignored root `Manifest.toml` pins a
GenericLinearAlgebra that does not precompile on Julia 1.13.3, so
`julia --project=.` cannot load the package. The probes ran in a fresh
environment. Deleting the file or running `Pkg.update` fixes it.

## 9. Order the remaining source work falls into

The plan's order stands. Three adjustments follow from what was found.

1. Bound the struct parameter (`F<:IEEEFloat`) with W1.3c, not separately:
   it deletes the nested-type methods of `convert.jl`, `widened.jl`, and
   `hash` in one `drop`.
2. Rule on `normalize` (§7 item 2) before W1.3 closes, since W1.3a's row
   says "`isnormalized`, `normalize` public".
3. Add `_tan_wide` to R3's list and give it an item beside W4.5; the
   native reduction that serves large `sin` and `cos` serves it too.
