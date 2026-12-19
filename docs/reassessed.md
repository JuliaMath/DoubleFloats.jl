# DoubleFloats 2.0.0 reassessment: implementation plan

Date: 2026-12-09. Base commit: `df57d144` (`main`, 2.0.0 released).
Companion to `docs/reassess.md`, whose item numbers (1.1, 2.6, 3.1, 4.2,
and so on) are used here without restating the evidence.

This is a plan. Nothing in `src/`, `ext/`, or `test/` has been changed.
It follows the order of section 10 of the reassessment, with the
adjustments listed in "What the review of the plan changed" below.

## How to read this

- A **phase** corresponds to one numbered entry of section 10.
- A **sequence** is a group of steps inside a phase that share files, a
  helper, or a test, and must land in the stated order.
- A **step** is one micro-plan: one commit of one kind, in the sense of
  `CONTRIBUTING.md`. Each step gives the change, how it fits the existing
  source, how it is shown correct, and a **Review** line: what a second
  reading of the first draft of that step changed.
- Facts marked *checked* were re-run against `df57d144` while this plan
  was written. Facts marked *confirm* were not, and the step says how to
  confirm them before code is written.

## What the review of the plan changed

Each of these departs from, or adds to, the first draft that simply
followed section 10.

1. **A preparation phase was added (phase 0).** The prototypes live in a
   temporary directory, the benchmark suite has no entry for most of the
   operations to be made faster, and `CONTRIBUTING.md` has no commit kind
   for a documentation change. Without phase 0 a speed claim cannot be
   checked by `benchmark/compare.jl` and a later regression cannot be
   seen.
2. **The proven dead-code removal (4.1) moves ahead of the defects.**
   Section 10 puts defects first. But three defect sites are in dead
   code: the generic `Base.cot` at `trig.jl:473-478` is one of the two
   sites of 1.4, and the dead generic `sin` and `cos` hold three of the
   five source callers of `_special_value`. Removing 243 proven-dead
   lines first means the fixes are written once. The rest of phase 2
   stays where section 10 puts it.
3. **Decisions were collected at the start and are implemented in
   their place.** Phase 6 needed rulings from the maintainer. They were
   given on 2026-12-09 and are recorded in "Decisions taken". The
   device qualification of 2.17 to 2.19 takes calendar time and can be
   arranged while phases 0 to 5 proceed.
4. **Root causes replace point fixes in four places.** Checking the
   source showed that
   - 1.9 (`sqrt(-4 - 0im)`) is caused by `Float128(x::Double64) =
     Float128(x.hi) + x.lo`, which turns `-0.0` into `+0.0` (*checked*:
     `signbit(Float128(Double64(-0.0)))` is `false`). Every `Float128`
     route loses the sign of a negative zero argument, not only complex
     `sqrt`.
   - `log(Double64(0))` returns `(-Inf, -Inf)` (*checked*). It is a
     further non-canonical producer that the reassessment did not list.
     A property test over every function (step 1A.1) replaces the search
     for individual offenders.
   - Arithmetic already stores `(NaN, 0.0)` and `(Inf, 0.0)` (*checked*
     for `Inf - Inf`, `0/0`, `Inf*0`, `1/0`, overflow, and the
     two-argument constructor). So the canonical form is already the
     rule on the hot path, and only cold special-value exits break it.
   - 1.2 (`rem2pi` with `RoundNearest`) and 1.1 to 1.3 are one defect in
     how the fraction is complemented. One reduction kernel with the
     rounding mode as an argument fixes all four and replaces five
     bodies.
5. **Two "identical result" items were re-labelled.** 2.1 changes the
   stored words of `A'*B` (same kernel as `A*B`, not the generic path),
   and deleting the `clamp` methods changes `clamp(NaN, lo, hi)`. Both
   are observable, so both are `fix` commits with a note in the release
   notes, not `move`.
6. **Three steps gained a precondition.** 2.2 waits on the reason for
   the `2^-20` bound (introduced in `01c83931`, no rationale found in
   `docs/` or `planning/`). The `cot` pole (1.4) and `clamp` NaN rule
   are current, deliberate-looking behaviour, so each was put to the
   maintainer (D4, D5) instead of being changed silently; both now
   follow Base. The `Double32` range extension (3.1) must keep
   `simdmap!` and scalar results identical, so the batch routes move
   with it.
7. **Phase 8 was given hosts.** "As files are touched" is not a plan. A
   table in phase 8 assigns each duplication and idiom item to the step
   that already edits the file, and lists the few that need a step of
   their own.

## Rules for every step

These are the existing rules of the repository, applied to this work.

### Commit kinds

`CONTRIBUTING.md` defines `move`, `fix`, `add`, `drop`, `config`. This
work uses them as follows.

| Work | Kind | Evidence required in the same commit |
|:--|:--|:--|
| A defect of section 1 | `fix` | A test added first and shown failing; corpus entries it alters regenerated; the list of altered subjects stated in the message |
| Speed with identical results | `move` | Corpus unchanged, and a bit-identity test where the corpus does not cover the function |
| Speed with a result change (2.1, 2.14, 3.1, 3.2) | `fix` | An accuracy test against `BigFloat`; corpus regenerated |
| Dead code | `drop` | Corpus unchanged; `test/layering_allowed.txt` and the `using Module: name` list in `src/DoubleFloats.jl` pruned in the same commit, since both tests fail on a stale entry |
| New benchmarks, new test helpers | `add` | The suite passes |
| Documentation | `doc` (new, step 0.1) | Manual builds; links resolve |

A step that needs two kinds is split, `move` first. The usual shape is:
`move` to put several copies onto one body with results unchanged, then
`fix` in the one place.

### Gates

Run from an environment made by `julia test/tools/setup.jl ENV`.

| Gate | Command | Passes when |
|:--|:--|:--|
| G1 suite | `julia --project=ENV test/tools/suite.jl` | Exit status 0 |
| G2 corpus | `julia --project=ENV test/tools/corpusdiff.jl` | No subject differs (`move`, `drop`, `add`), or exactly the subjects the step names (`fix`) |
| G3 class of difference | `test/golden/diff.jl` then `test/tools/classify.jl` | For a `fix`: differences fall only in the expected class (for example "stored form of a non-finite value") |
| G4 conformance | `julia --project=ENV test/tools/conformance.jl` | No new failure; an entry of `broken.txt` that now holds is removed from it |
| G5 speed | `julia benchmark/compare.jl rev:v2.0.0 path:. 1.05 3` | No benchmark slower than 1.05; the benchmarks the step targets faster by about the stated factor |
| G6 quality | part of G1 (`test/quality.jl`, Aqua) | No new ambiguity, piracy, or stale import |
| G7 versions | G1 on Julia 1.10, 1.11, 1.12, and the 1.13 line | Required before each phase merges, not per commit |

G5 uses `rev:v2.0.0` as the baseline for this work. CI's comparison with
`release-1.13` and its limits file stay as they are.

### How new code should sit in the existing source

- **Layer.** A helper goes in the lowest layer that can define it, in
  the file of its family. A new file is added only when no existing file
  is the natural home; none is planned here.
- **Guarded, total, and bare forms.** New arithmetic inside a kernel
  uses the unguarded cores (`two_sum_`, `two_prod_`, `add_pair_core`,
  `_batch_*`) only where the comment above it states why the operands
  are ordinary numbers. Existing code states this in one or two lines
  above the call (`hyperbolic.jl` for `asinh` is the model).
- **Cold exits.** Special values leave the hot path through one
  `@noinline` function per family, as `add_g` and `mul_g` do. A new
  special-value test must not add a branch to the ordinary path that G5
  can see.
- **Canonical values.** A non-finite result is built with
  `DoubleFloat{T}(T(Inf))` or `DoubleFloat{T}(T(NaN))`, or through
  `unsafe_double(T, w, zero(T))`. `unsafe_double(T, w, w)` is never
  written.
- **Routes.** A function evaluated through `routes`/`evaluate` gets its
  new path as a route record with domain and tested range, not as an
  `if` in front of `evaluate`. The `source` field names a file under
  `docs/`, never `planning/`.
- **Literals and `fma`.** The two rules of `CONTRIBUTING.md` apply to
  every new kernel line: no bare floating literal in code generic in the
  word type; `fma` or `two_prod`, never `a*b + c`.
- **`@inline`.** Added only to a function on a measured hot path, with
  the measurement in the commit message. Not added to constant getters.
- **Comments.** A measured choice records the measurement and its date,
  as the existing kernels do. A comment that cites another document
  cites a file under `docs/`.
- **Errors.** `DomainError` for an argument outside a real domain,
  `DimensionMismatch` and `LinearAlgebra.checksquare` for shapes,
  `InexactError` for conversions. No `ErrorException` with a string.
- **Tests.** A behaviour test goes in the existing `test/unit/` file of
  its topic. A property that must hold for every function goes in
  `test/conformance/`. Reference implementations go in `test/support/`.
- **Benchmarks.** Named `"<Type> / <family> / <operation>"`, as the 28
  existing entries are.

## Decisions taken

Ruled by the maintainer on 2026-12-09. D1 to D6 and D9 follow the
recommendation made for each; D7 assigns the device work; D8 goes
against the proposal of the reassessment. The steps below are written to these rulings.

| # | Question | Ruling | Implemented in |
|:--|:--|:--|:--|
| D1 | Replace the `Float128` round trips of 3.3 with native forms at about 1 to 1.6 units? | No. A function leaves its `Float128` route only when a native form is shown at or below 0.5 unit. | 6.1 |
| D2 | Make stepping symmetric (`nextfloat(-x) === -prevfloat(x)`, `eps(-x) == eps(x)`)? | Yes, in 2.1.0, with the corpus entries at powers of two regenerated. | 6.2 |
| D3 | `GPUDouble32` with `Float64` throws; `convert(Int, gpu32"1.5")` returns 1. | The promotion error stays and is documented (a device type must not pull in `Float64`). The conversion throws `InexactError` on the host, as `Double64` does. | 6.3 |
| D4 | `cot(Double64(pi))` returns `Inf`; the exact value at that pair is `3.339e32` (*checked*). | Match Base. The pole band is removed: `cot(x)` is `inv(tan(x))`, and an infinity only at `±0`. | 1B.4 |
| D5 | `clamp(Double64(NaN), lo, hi)` returns `lo`; Base returns `NaN`. | Match Base. The three package methods are deleted, so a NaN argument gives NaN. | 1E.5 |
| D6 | Version numbers. | 2.0.1 for phases 0 to 3 and 5. 2.1.0 for phases 4, 6, 7 and the deprecations of phase 8. | releases |
| D7 | Who runs the device qualification of 2.17 to 2.19, on which card? | The maintainer, on the card of the recorded runs in `docs/reports/device/qualification.toml` (NVIDIA GeForce RTX 5090). Phase 7 does not merge without that run. | 7 |
| D8 | Replace the device Cody–Waite reduction with Payne–Hanek (2.20)? | No. Cody–Waite is kept. | 7.5 |
| D9 | Adopt the `@simd` block-admission reduction (2.21)? | Hold. Measure three things first; adopt only if no workload in the benchmark suite slows, otherwise drop. | 7.6 |

D4 and D5 were taken as recommended, reversed, and then restored by
the maintainer on the same day after the origin of each behaviour was
traced. Neither is a recorded design choice. The `cot` band dates from
2019-03-14 (`157719d1`) and treats the pair nearest pi as pi itself.
The `clamp` rule is a side effect of which operand the 2019 method
(`11115ee4`) falls through to; the comment stating it as a rule was
added on 2026-12-02. No test and no manual page asserts either, and
integer bounds already reach Base's `clamp` and return NaN. Both
changes alter results a caller can see, so each gets a line in the
2.0.1 release notes.

D7 names who and where; it does not supply the run. No device run was
made in the review or in writing this plan.

## Phase 0. Preparation

No result changes in this phase.

**0.1 `doc`. Add the `doc` commit kind to `CONTRIBUTING.md`.** One row
in the table: "Documentation only; the manual builds and its links
resolve." Correct, in the same commit, the three statements of that file
that the reassessment found wrong (8, item 4): internal names "begin
with an underscore" becomes "new internal names begin with an
underscore; older ones such as `unsafe_double` and `two_sum` do not";
the suite table lists all thirteen suites; the corpus was recorded
"from the release named in the header of `corpus.toml`".
*Review:* the first draft left this to phase 5. Every later commit
message depends on the kinds, so it is first.

**0.2 `add`. Benchmarks for everything this plan makes faster.** Add to
`benchmark/benchmarks.jl`, after checking which already exist:

| Benchmark | Item |
|:--|:--|
| `Double64 / matrix / A' * B, 64`; `mul!(y, A, x), 64`; `lu, 128`; `exp, 64`; `Complex / A * B, 256` | 2.1, 2.3, 2.2, 2.4, 2.5 |
| `Double64 / contract / hash, low word`; `Int128(x)` | 2.6, 2.13 |
| `ComplexDF64 / elementary / sin`, `cos`, `exp`; `Double64 / elementary / cis`, `sinh`, `tanh`, `coth`, `mod2pi`, `mod2pi negative` | 2.7, 2.8, 3.2, 2.11, 1B |
| `Double64 / random / rand`; `rand!, 10^4` | 2.9 |
| `Float64 / arithmetic / add2`, `mul2`, `mul2 loop 1000` | 2.10 |
| `Double32 / arithmetic / x - Float64`; `Double16 / arithmetic / -`; `Double16 / contract / fld`, `mod` | 2.12, 2.14, 2.15 |
| `Double32 / elementary / asin`, `acos`, `atan`, `tan`, `sinh`, `asinh`, `cot`, `sinpi`, `expm1`, `log` (range of 3.1) | 3.1 |
| `GPUDouble32 / host / ^`, `sin`, `sinh`, `tanh` | 2.17 to 2.19 |
| `Double64 / elementary / cot`; `Double64 / contract / clamp.(v, Float64, Float64), 10^4` | 1B.4, 1E.5 |

*Review:* adding benchmarks after the change, as first drafted, gives no
"before" from `compare.jl`. Landing them first also means CI guards the
gains from then on.

**0.3 `add`. Test support.** In `test/support/`:

- `canonical.jl`: `iscanonical(x)` is true when `hi == RN(hi + lo)` for a
  finite value and the low word is `+0` for an infinite or NaN value;
  `special_arguments(T)`: `±0`, `±1`, `±Inf`, `NaN`, `±floatmax`,
  `±floatmin`, the smallest subnormal, and values just inside and outside
  each real domain boundary.
- `bitsame.jl`: `mismatches(f, g, inputs)` counts inputs where
  `f(x) !== g(x)`, and returns the first three, for the bit-identity
  claim of every `move`.
- `reference.jl` already has `exactbig` and `relerr`; add
  `maxerr(f, reference, inputs)` returning the maximum, the mean, and the
  worst input, in working units.

*Review:* the prototypes each carried their own copy of these three
helpers. One copy in `test/support/` makes each later test three lines.

**0.4 Not a commit. Preserve the prototypes.** They are in a temporary
directory that a reboot clears. The essential ones are reproduced in the
steps below, so the plan does not depend on that directory.

**0.5 Not a commit. Baseline.** Run G1, G2, G5 on `df57d144` plus 0.1 to
0.3 and keep the benchmark output. It is the "before" for every G5.

## Phase 2a. Proven dead code, pulled forward

**2a.1 to 2a.4 `drop`.** Remove the 243 lines of 4.1, one commit per
file group so a failure is easy to place:

1. `src/elementary/trig.jl`: `sin_circle`, `cos_circle`, `tan_circle`,
   `sin_kernel`, `cos_kernel`; the generic `Base.sin`, `Base.cos`,
   `Base.cot`; `twopi`, `sixteenthpi`, `threesixteenthpi`,
   `thirtysecondpi`.
2. `src/elementary/explog.jl`: `inv_oddint_f64`, `inv_oddint_lo`, both
   `_log2_10`, `_log1p_direct`, `_expm1_series`, `_expm1_horner`,
   `_expm1_double`, the `_expm1_coeffs` loop.
3. `src/constants/tables.jl`, `triple.jl`, `triple_pi.jl`: `exp_int`,
   `nused_inv_fact`, `mul232`, `sub232`, two-argument `clean0s`,
   `x_minus_qrtrpi`.
4. The unreachable `Float32` instances: narrow the five signatures from
   `T<:_DF64or32` to `Double64`, delete the constant `T === Float64`
   tests and `_ln_2(Float32)`, `_log10_2(Float32)`, `_log2_e(Float32)`,
   `_log_tiny(Float32)`.

Each commit: G1, G2 unchanged, and for commit 2 a timing of
`using DoubleFloats` and of precompilation (the `_expm1_coeffs` loop
builds `BigFloat` tables at load).

*Review:* (a) the removal was proven as one change in a scratch copy;
re-apply it from the list above, not from that copy, and re-prove it.
(b) Commit 4 changes signatures, which the first draft treated as a
deletion. Before narrowing, confirm with `which(exp, (Double32,))` and
`which(exp, (Double16,))` that neither width reaches these methods.
(c) `test/layering_allowed.txt` can only shrink and the test fails on an
entry that no longer occurs, so each commit prunes it.

## Phase 1. Defects

Five sequences. 1A first, because the others return special values and
should use the canonical form from the start.

### Sequence 1A. One stored form for infinities and NaN

**1A.1 `add`. The property test, failing.** In
`test/conformance/canonical.jl`: for every exported unary function and
each type, `iscanonical(f(x))` over `special_arguments(T)`; the same for
binary functions over pairs of special arguments; the same for
`DoubleFloat{F}(::Float128)` and the SpecialFunctions extension. Calls
that throw are skipped. Failures at this commit are listed in
`test/conformance/broken.txt`, which is that file's purpose. Known to be
on the list: `asech(0)`, `log(0)` (*checked*: `(-Inf, -Inf)`), `1^Inf`,
`Double64(Float128(Inf))`, `Double32(Float128(1e300))`,
`gamma(Double32(40))`.
*Review:* the first draft fixed the three known producers. The probe
that found `log(0)` shows the list is incomplete, and only a sweep finds
the rest. The sweep also keeps the property from regressing.

**1A.2 `fix`. Delete `_special_value`.** `src/core/specialvalues.jl:4`
stores the value in both words. Its callers are `archyperbolic.jl:92`,
four sites in `trig.jl` (three gone after 2a.1), and four deprecations.
Replace each call by `typeof(x)(Inf)` or `typeof(x)(NaN)`, which the
constructor already makes canonical (*checked*: `Double64(NaN, NaN)` and
`Double64(Inf, 1.0)` store a zero low word), and delete the function.
The deprecations in `src/deprecated.jl:3-6` become
`Base.@deprecate nan(T::Type{<:DoubleFloat}) T(NaN)` and likewise for
`inf`, `posinf`, `neginf`; this also settles the item of section 6 that
a deprecation message names a private function.
Corpus: G3 must show only "stored form of a non-finite value".
*Review:* the draft changed the body to store a zero low word and kept
the name. With a canonical constructor the function is a second
spelling of `T(value)`; one fewer name is the cleaner end state.

**1A.3 `move`, then `fix`. `Float128` conversions.**
`src/contract/quadmath.jl` is three per-type copies.
- `move`: one loop over `(Float64, Float32, Float16)` generating
  `Float128(::DoubleFloat{F})`, `DoubleFloat{F}(::Float128)`, the
  complex pair, and the `convert` methods that are not already Base
  fallbacks (delete those that are; section 5). Delete
  `ComplexDF32ComplexF128` and `ComplexDF16ComplexF128` (4.2; the second
  has the wrong argument type). Bit-identity test over random values and
  `special_arguments`, since the corpus does not cover `Float128`.
- `fix` (1.12): the low word is zero unless the high word is finite.

      @inline function DoubleFloat{F}(x::Quadmath.Float128) where {F<:IEEEFloat}
          hi = F(x)
          lo = F(x - hi)
          return unsafe_double(F, hi, ifelse(isfinite(hi), lo, zero(F)))
      end

- `fix` (root of 1.9): keep the sign of a negative zero going in.

      @inline Quadmath.Float128(x::DoubleFloat{F}) where {F<:IEEEFloat} =
          Quadmath.Float128(HI(x)) + ifelse(iszero(HI(x)), HI(x), LO(x))

  For a zero high word this adds the zero to itself, which keeps its
  sign. The `Double16` method widens its low word through `Float32`
  today; keep that conversion inside the loop.

Tests: `test/unit/` conversions for the reproducers of 1.12;
`signbit(Float128(Double64(-0.0)))`; `gamma(Double32(40.0))`; `sqrt`,
`asin`, `atan` of `-0.0` for every function with a `Float128` route. G5
on every `Float128` route: the measured cost of the first `ifelse` was
17 to 20 ns on a conversion inside routes that take 400 ns or more.
*Review:* (a) the draft fixed 1.9 with a `copysign` after complex
`sqrt`. The probe shows the conversion is the cause, so the fix belongs
there and corrects every route at once. (b) Two fixes are two commits,
each with its own failing test first.

**1A.4 `fix`. Real powers at special values (1.11).**
`explog.jl:732-737` computes `exp(n * log(r))` for every non-integer or
large `n`. Add a test for special operands in front of it, leading to
one `@noinline _pow_special(r, n)`:

- `n` is NaN: 1 if `r == 1`, else NaN. `r` is NaN: 1 if `n == 0`, else
  NaN.
- `n` is infinite: compare `abs(r)` with one **as a pair**, not by its
  high word (`Double64(1.0, 1e-17)^Inf` is `Inf`): equal gives 1;
  `(abs(r) > 1) == (n > 0)` gives `Inf`; otherwise 0.
- `r` is zero or infinite and `n` finite: the IEEE table, with the sign
  taken from whether `n` is an odd integer as a pair.
- `r` negative and finite, `n` finite and not an integer: `DomainError`,
  as now.

The guard on the ordinary path is one test of the high words:
`isfinite(HI(n)) & isfinite(HI(r)) & (HI(r) > 0)`, so G5 on `^` must
show no change. The table already exists for the device type in
`test/gpu32/power_specials.toml`; the host test reads the same file, so
host and device cannot drift. Narrower widths: confirm whether
`Double32` and `Double16` reach this method or their own, and cover all
three.
*Review:* the draft delegated special operands to `HI(r)^HI(n)`. That is
wrong exactly where a pair differs from its high word (a base of
`1 + tiny`, an exponent whose integrality or parity lies in the low
word). The table is short; write it out and test it from the shared
file.

**1A.5 `fix`. The remaining producers.** Whatever 1A.1 still lists after
1A.2 to 1A.4, starting with `log(0)`. Each is a cold return of a special
value: route it through the constructor. Empty the corresponding lines
of `broken.txt`.

**1A.6 `move`, conditional. Simplify unary minus.**
`src/core/reflection.jl:46` tests `isnan(lo)` before negating the low
word. Once 1A.1 passes with nothing listed as broken, every package
result has a zero low word when NaN, but a caller can still build
`unsafe_double(Float64, NaN, NaN)`. Remove the test only if (a) G5 shows
a gain on `Double64 / arithmetic / -` and on a loop of negations, and
(b) the result for a NaN low word is still a NaN pair. Otherwise leave
the line and add a comment saying why it stays.
*Review:* the reassessment offered this as a consequence of canonical
form. It is a consequence only for values the package produced, so it is
made conditional on a measurement and is the last step, not part of the
fix.

### Sequence 1B. Argument reduction (1.1 to 1.4, with 2.11)

Current state: `src/elementary/reduce.jl` has four copies of one
20-line body (`mod2pi`, `mod1pi`, `modhalfpi`, `modqrtrpi`) and a
separate `rem2pi(x, RoundNearest)`. `mod2pi` tests the sign of the
argument one way and the other three another way, and all four correct
the sign after multiplying by the period. `modhalfpi` and `modqrtrpi`
have no caller in `src/` (4.3). `mod2pi` works for all three widths
(*checked*).

**1B.1 `add`. Failing tests.** In `test/unit/modrem.jl`: the three
reproducers; `0 <= mod2pi(x) < 2pi` and `0 <= mod1pi(x) < pi` on 10^5
arguments of each sign; `maxerr` against `mod(exactbig(x), 2*big(pi))`
below 1 unit for `|x| < 1000` of each sign; each `rem2pi` rounding mode
against Base's definition `x - 2pi*round(x/(2pi), r)` in `BigFloat`,
including `1e22`; `@allocated mod2pi(x) == 0`.

**1B.2 `move`. Remove the allocation (2.11).** In each of the four
bodies replace `three_sum([modf(x)[1] for x in himdlo]...)` with
`three_sum(map(w -> modf(w)[1], himdlo)...)`. Results are bit-identical
(G2, and `mismatches` on 10^6 arguments); 84 to 50 ns, 160 bytes to 0.
*Review:* this is done before the fix, on the old bodies, so the fix
commit that follows contains only a change of results.

**1B.3 `fix`. One kernel.** Replace the four bodies and
`rem2pi(x, RoundNearest)` by:

    # The fraction of x/period in [0, 1) as a three-word value, for |x|
    # below the limit stated at _REDUCE_LIMIT. `inv_period` is 1/period
    # to three words.
    @inline function _period_fraction(x::Double64, inv_period)
        hi, md, lo = three_sum(map(w -> modf(w)[1], mul323(inv_period, HILO(abs(x))))...)
        if hi >= 1.0
            hi, md, lo = three_sum(hi - 1.0, md, lo)
        end
        if signbit(HI(x)) && !(iszero(hi) & iszero(md) & iszero(lo))
            # 1 - f, formed before scaling so no digit of the period is lost.
            a, b = two_diff(1.0, hi)
            c, d = two_diff(b, md)
            hi, md, lo = three_sum(a, c, d - lo)
        end
        return hi, md, lo
    end

    @inline function _mod_period(x::Double64, inv_period, period)
        h = mul333(period, _period_fraction(x, inv_period))
        return unsafe_double(Float64, two_hilo_sum(h[1], h[2])...)
    end

    Base.mod2pi(x::Double64) = _mod_period(x, inv_pi_2o1_t64, pi_2o1_t64)
    mod1pi(x::Double64)      = _mod_period(x, inv_pi_1o1_t64, pi_1o1_t64)

`rem2pi` takes the same fraction and moves it into the interval of its
rounding mode before scaling: `RoundDown` uses `f`; `RoundNearest`
uses `f - 1` when `f > 1/2`; `RoundUp` uses `f - 1` when `f` is not
zero; `RoundToZero` chooses by the sign of `x`. The subtraction
`f - 1` is the same exact complement as above, so one helper
`_complement(hi, md, lo)` serves both. The narrower widths convert to
`Double64`, reduce, and convert back, as `rem2pi` already does for them.

Details the kernel must settle, each with a test:
- **Exact zero fraction** for a negative argument: the result is zero,
  not the period.
- **Small arguments.** The existing early returns (`y < 2pi` returns
  `y`) stay for the positive side so results there do not change. For a
  negative argument above `-period` the complemented path is used; show
  it is under 1 unit down to the smallest magnitudes, where
  `2pi - |x|` rounds to `2pi` itself: decide and state whether
  `mod2pi(-1e-40)` returns the pair below `2pi` (in range) or `2pi`
  (Base's `mod2pi(-1e-40)` returns `6.283185307179586`, the `Float64`
  nearest `2pi`). Recommended: the largest pair below `2pi`, so the
  stated range `[0, 2pi)` holds.
- **Large arguments (note to 1.2).** Three words of `1/period` carry
  about 159 bits, so accuracy falls by one bit per bit of `|x|` above
  `2^53`. Measure where the error passes 1 unit, define
  `_REDUCE_LIMIT` there, and above it take a `@noinline` path that
  reduces in `BigFloat` at a precision of the argument's exponent plus
  256 bits. It allocates and is slow; it replaces a wrong answer. The
  docstrings state the limit and the cost beyond it.
- **`modhalfpi`, `modqrtrpi`.** They become one-line calls of
  `_mod_period` in this commit and are dealt with as test-only code in
  phase 2 (4.3).

Corpus: `mod2pi` is not a subject, but `sin`, `cos`, `cot` and the
trigonometric batch subjects may reach it; G2 names the subjects that
moved, and G3 must show only finite-value changes for negative
arguments. Speed: 84 ns to about 47 ns (prototype).
*Review:* (a) the prototype came in two forms. The first complemented
with `three_sum(1.0 - hi, -md, -lo)`, where `1.0 - hi` is inexact for a
small `hi`. The form above uses `two_diff` and is the one to implement;
the 0.79-unit figure must be re-measured for it. (b) The draft fixed
`rem2pi(RoundNearest)` separately as `mod2pi` followed by a subtraction
of `2pi`, which cancels near `2pi`. Complementing the fraction does not.
(c) The draft left the four copies and fixed each; four fixed copies are
four chances to diverge again.

**1B.4 `fix`. `cot` at tiny arguments and at the pole band (1.4;
ruling D4).** After 2a.1 one site remains, `_cot_pole_admits` at
`trig.jl:403-407`. It returns `Inf` whenever `tan(x)` is tiny and
`|mod1pi(x)| <= eps`, which catches every tiny positive argument (the
reported defect) and, by its 2019 design, the pair nearest each multiple
of pi. By D4 the band goes: `cot(x)` is `inv(tan(x))`, as in Base;
delete `_cot_pole_admits` and `_cot_pole`. `cot(±0)` is `±Inf` by that
quotient; confirm the sign for each width.

What changes for a caller: `cot(Double64(pi))` was `+Inf` and becomes
about `3.339e32`, the correctly rounded value at that pair, with the
sign of the side of the pole the pair lies on. The band returned `+Inf`
on both sides.

Tests: `cot(±1e-33) == ±1e33`; `cot(±0.0)`; `isfinite(cot(T(pi)))` and
`maxerr` below the function's bound at the pairs nearest `k*pi` for
`k` in `-100:100`, against `BigFloat`; the `Double32` and `Double16`
routes, which widen. Speed: the ordinary path loses one comparison and
arguments near a pole lose a `mod1pi` call; G5 must show `cot` no
slower. Corpus: the `cot` subjects change only on inputs that were in
the band (G3: infinite to finite). Release note.
*Review:* the first draft kept the band and added a size test. The
probe shows the band returns `Inf` where the true value is `3.339e32`,
an error of the same kind as the reported one. The ruling went to
removal, then to keeping, then back to removal once the band was traced
to a 2019 commit with no recorded reason and no test.

### Sequence 1C. Type stability

**1C.1 `fix`. `cis` (1.5), with 2.7 for the real case.**
`trig.jl:480-484` and `trigpi.jl:60` return the real argument for NaN.

    function Base.cis(x::DoubleFloat{T}) where {T<:IEEEFloat}
        isinf(x) && throw(DomainError(x, "cis(x) is defined only for finite x"))
        s, c = sincos(x)
        return Complex(c, s)
    end

Confirm first that `sincos` of a NaN returns a NaN pair for each width
and does not throw. Test: `@inferred cis(x)` and `@inferred cispi(x)`
for the three types; `mismatches(cis, x -> cos(x) + im*sin(x), xs) == 0`
on finite arguments; 129 to 67 ns.
*Review:* the type fix and the `sincos` change touch the same three
lines; splitting them would rewrite the line twice. The commit is a
`fix` (the NaN result changes type); bit-identity on finite arguments
is part of its test.

**1C.2 `fix`. `agm`, `agm1`, `ellipk` keep their type (1.6).**
`agm.jl:18` multiplies by the literal `0.5`, a `Float64`, which widens a
`Double32`. Use `mul_by_half(a + b)`, exact and already used in the
hyperbolic kernels (confirm it accepts every `T<:Real` the signature
admits, or fall back to `(a + b) / 2`). Check `agm1` and `ellipk` for
the same literal and for `Double64` constants. Test: `@inferred` and
`typeof` for the three types; values against `BigFloat`. Update
`docs/src/special.md:3-4`. Also here, because it is the same file and
the same kind: `ellipk(Double64(-1.0))` throws where `ellipk(-1.0)` is
`1.311`; extend the domain to negative parameters by the same
transformation SpecialFunctions uses, tested against it.

### Sequence 1D. Complex functions (1.7 to 1.10)

`src/elementary/complex.jl` is 1,074 lines, 488 of them commented Maple
output. The finite path of each function is sound; the `isinf` branches
are where 115 of 270 special values disagree with Base.

**1D.1 `add`. The grid test, failing.** In `test/unit/complex.jl`: for
each of the 27 functions, and real and imaginary parts drawn from
`±0, ±1, ±Inf, NaN`, compare with `Complex{Float64}` by class and sign
of each part (and by value where finite); every part must be canonical;
every finite, non-integer part must equal the pair constant, not its
high word (1.10). Functions that disagree go in `broken.txt` so progress
is visible per function.

**1D.2 `drop`. Delete the commented Maple output and the commented-out
`sqrt`.** 488 lines, no code. Done before the edits so their diffs are
readable.
*Review:* moved ahead of the fixes for that reason; it was last in the
draft.

**1D.3 `fix`. One special-value exit.** Each function keeps its
ordinary path behind one test,
`isfinite(real(z)) & isfinite(imag(z))`, and otherwise calls

    # The result for an argument with an infinite or NaN part. Its parts
    # are infinities, NaNs, zeros, small integers, or multiples of pi/4,
    # so the machine-precision function on the high words gives the class
    # and sign of each part, and the multiples of pi/4 are replaced by
    # their pair constants.
    @noinline function _complex_special(f::F, z::Complex{DoubleFloat{T}}) where {F,T}
        w = f(Complex{T}(HI(real(z)), HI(imag(z))))
        return Complex(_special_part(DoubleFloat{T}, real(w)), _special_part(DoubleFloat{T}, imag(w)))
    end

`_special_part` returns the canonical pair for a non-finite or integer
word and otherwise `k * (pi/4)` from the pair constant with
`k = round(w / (pi/4))`, after asserting in the test (not at run time)
that `k` is in `-4:4` and that the word was within a few ulps of that
multiple. This fixes 1.7 and 1.10 together. The premise in the comment
is checked by 1D.1 for all 27 functions; a function for which it fails
gets an explicit table instead.

For the six functions with no scalar window (`asin`, `acsc`, `asec`,
`asinh`, `atanh`, `acsch`) the long formula runs only for zero or NaN
because the wide route takes every other input: replace the formula by
the explicit values (section 5).
*Review:* (a) the draft rewrote each `isinf` branch by hand: 27
functions by about 10 cases is where the present errors came from. One
exit that defers to Base cannot disagree with Base. (b) The draft's exit
returned the machine result converted, which reproduces 1.10 (one word
of pi); `_special_part` is the correction. (c) `Complex{Float16}`
functions exist in Base for every one of the 27; confirm on Julia 1.10.

**1D.4 `fix`. `log` of a large or small complex number (1.8).**
`complex.jl:80` forms the modulus in a way that overflows at `1e200`.
Keep the present expression when both high words have exponents in a
safe band (one integer comparison on each, the pattern of the range
tests in `arith/kernels.jl`), and otherwise scale both parts by a power
of two, take the logarithm, and add the exponent times `log(2)` as a
pair. Test `1e200(1 + im)`, `1e-200(1 + im)`, and `maxerr` on moduli
across the exponent range; G5 unchanged on the ordinary path.

**1D.5 Verify. Complex `sqrt` (1.9)** now passes through 1A.3. If it
does not, the remaining cause is in `complex.jl:13` and is fixed here.

**1D.6 `move`. Shared pieces (2.7 for the complex case).** `sin`, `cos`,
`tan`, `exp`, `sinh`, `cosh`, `tanh` of a complex argument call real
`sin`, `cos`, `sinh`, `cosh` separately. Use `sincos` and one helper

    # (sinh(x), cosh(x)) from one exponential, for an ordinary x.
    @inline function _sinhcosh(x::DoubleFloat) ... end

defined in `hyperbolic.jl` beside the real kernels and using the same
unguarded operations as 2.8 (phase 3 step 3.7 lands with it or before
it). Bit-identity on 10^5 arguments per function was shown for the
prototype; `sin` 193 to 121 ns, `exp` 140 to 85.
*Review:* placed after the special-value exit so that the ordinary path
it optimizes is already the only path through these lines.

### Sequence 1E. Matrices and smaller items

**1E.1 `fix`. Non-finite entries in the packed product (1.13).** The
plane kernel of `matmul.jl:90-149` turns one `Inf` into NaN from n = 32.
In `_combine!`, and in the complex combining loop, accumulate
`ok &= isfinite(Ch[idx])` while storing; if `ok` is false, recompute `C`
by `_dd_matmul_small!` (the scalar kernel, which gives `Inf`) and apply
`α`, `β` as before. When `β` is not zero the original `C` is needed for
the recomputation, so test before overwriting: scan the planes first,
then combine. Measured cost: none (97.7 against 97.9 microseconds at
n = 64). Tests: the reproducer at n = 8, 32, 64; an `Inf`, a `-Inf`, and
a NaN entry; the five-argument form with `β = 1`; real and complex.
*Review:* the draft checked while combining, which destroys `C` before
the fallback needs it in the five-argument form.

**1E.2 `move`, then `fix`. Matrix powers (1.14).** The four `^` methods
of `matrixfunction.jl:15-53` share one body.
- `move`: one `_matrix_power(m, pw)` with the square-root shortcut kept
  as it is for the real case; four one-line methods call it.
- `fix`: in `_matrix_power`, when the exponent is real and an integer
  as a pair with `|p| <= 2^20`, return `m^Int(p)` (power by squaring,
  the rule the scalar `^` already uses), which gives zeros for a
  nilpotent matrix. Add `Base.:(^)(b::Number, A::Matrix{<:Union{DoubleFloat,Complex{<:DoubleFloat}}}) = exp(log(b) * A)`,
  with `b` converted so the product has the matrix's element type. Check
  G6 for ambiguity with Base's methods for `Irrational{:ℯ}` and for
  `AbstractMatrix` on each Julia version; add the `ℯ` method explicitly
  if needed.
Tests: the two reproducers; `A^2.0 == A^2` to the bit; `2.0^A` against
`BigFloat`.

**1E.3 `fix`. `expm1` of a matrix.** `exp(m) - I` loses everything for a
small matrix. For `opnorm(m, 1) < 1/2` evaluate
`m * phi1(m)`, with `phi1` by its Taylor polynomial through the existing
`_ps_polyval` (degree chosen for a remainder below `2^-110` at that
norm); otherwise keep `exp(m) - I`. Test: diagonal `1e-20`; `maxerr`
against `BigFloat` across norms; continuity across the switch.
*Review:* lowest priority of the sequence and the only one that adds a
numerical method; it can move to 2.1.0 without affecting anything else.

**1E.4 `fix`. Text and conversions.** `string(ComplexDF64(1, NaN))`
prints `NaN*im` as Base does (`src/io/show.jl` or `string.jl`; the
complex printing path). `Double64(ComplexF128(1, 2))` throws
`InexactError` as `Float64(1 + 2im)` does. Each with its test in
`test/unit/string.jl` and `test/unit/construct.jl`.

**1E.5 `fix`. `clamp` (ruling D5).** Delete `src/contract/clamp.jl`
and its `include`. Base's `clamp` then serves every combination of
argument and bound types, returns the promoted type, and returns NaN
for a NaN argument, as it already does for integer bounds. Before
deleting, confirm on each supported Julia version that Base's method
infers concretely for `(Double64, Float64, Float64)`,
`(Float64, Double64, Double64)`, and integer bounds, and what type each
returns; Base's definition of `clamp` changed between 1.10 and 1.13.
Tests: `@inferred clamp(x, 0.0, 1.0)`;
`eltype(clamp.(v, 0.0, 1.0)) == Double64`; NaN gives NaN for pair,
word, and integer bounds; values equal to the deleted methods on random
finite inputs; the existing conformance property `misc/clamp`; the
broadcast benchmark (51 to 15 microseconds on 10^4 elements). Release
note: a NaN argument now gives NaN, and a mixed call returns the
promoted type.
*Review:* reversed once to keep the package rule with type-stable
methods, then restored. Deletion gives the same type stability with no
code and removes the difference between integer and other bounds.

## Phase 2. Remaining dead code

**2.1 `move`, then `drop`. Device tables.** `gpu32_trig.jl:118-126` and
`gpu32_arctrig.jl:1-5` recompute, in `BigFloat` during precompilation,
values that `src/constants/generated32.jl` already holds
(`_GPU32_ATAN_TABLE`, `_GPU32_EXP_COEFFS`, `_GPU32_ATAN_COEFFS`,
`_GPU32_SIN_COEFFS`, `_GPU32_COS_COEFFS`), bit-equal.
- `add`: a test in `test/generated32.jl` that each recomputed value
  `===` its generated table.
- `move`: point the kernels at the generated tables.
- `drop`: delete the recomputation, the test of the previous `add`
  (its subject is gone), and `_GPU32_HALF`.
Measure precompilation time before and after. Check that
`gen/constants32.jl` regenerates the file unchanged, so the generator
remains the single source.
*Review:* the direction matters and is easy to get backwards: the
generated file is kept, the load-time computation goes.

**2.2 `drop`. The list of 4.2**, one commit per file:
`src/arith/nonfinite.jl` (whole file and its `include`; this also
settles `isainf`); the four `*_dbdb_db_nonfinite` functions and
`two_cbrt` in `operators.jl`; `two_sum4_`; `negulp`; the complex sampler
in `rand.jl:28-35`; the eight `via_df64`/`dot_df64` functions in
`deprecated.jl:11-23`; `routes(^, GPUDouble32, GPUDouble32)`.
Before each: search `src`, `ext`, `test`, `benchmark`, `docs/src`, and
the README for the name, and check it is not exported or declared
`public`. A name that is documented or exported is not dead; it needs a
deprecation (phase 8).

**2.3 `move`. Test-only kernels (4.3).** Move `inv_dd_dd`,
`unsafe_inv_dd_dd`, `add_fpdd_dd`, `sub_fpdd_dd`, `sub_ddfp_dd`,
`add_ddfp_dd`, `mul_ddfp_dd`, `dvi_ddfp_dd` to
`test/support/reference_kernels.jl`, included by `runtests.jl` before
`unit/guarded_kernels.jl`. Then decide the rest by whether a test should
exist: `two_inv`, `two_sqrt`, `frexps`, `ldexps` are small public-looking
utilities; check `docs/src/api.md` and the export list. If documented,
they stay. `modhalfpi`, `modqrtrpi`, `qrtrpi` go, with their tests,
unless documented.
*Review:* the draft moved all fifteen. Some may be documented API that
happens to have no internal caller; the check comes first.

## Phase 3. Speed with identical results

Order within the phase: section 10's list (2.1, 2.6, 2.7, 2.9, 2.10,
2.16, then 2.2), then the remaining items of section 2, which section
10 did not place. Every step is a `move` with G2 unchanged unless
marked.

### Sequence 3A. Matrix products (2.1, 2.5, 2.3)

**3.1 `move`. One packing function.** `_planes` and `_pack_planes!`
duplicate each other. Keep `_pack_planes!(H, L, A; negate = false)`,
written as an explicit loop over `axes` so it accepts any
`AbstractMatrix{Double64}`, and define `_planes(A)` as an allocation
plus that call. Write the complex four-product sequence once, as
`_complex_gemm!`, used by the three places that spell it out.

**3.2 `move`. Complex products without temporaries (2.5).** In the
complex `mul!`, pack real and imaginary planes directly from `A` and
`B` with a `part` argument (`real` or `imag`) and the `negate` flag, in
place of `real.(A)`, `imag.(A)`, `.-Bih`, `.-Bil`. Bit-identical;
n = 256 memory 11.3 to 6.1 MB.

**3.3 `fix`. Wrapped operands (2.1).** Define

    const _PlaneOperand{T} = Union{
        StridedMatrix{T},
        Adjoint{T,<:StridedMatrix{T}},
        Transpose{T,<:StridedMatrix{T}},
    }

and widen the two plane-kernel `mul!` signatures from `Matrix` to
`_PlaneOperand` for `A` and `B` (the destination stays `Matrix`). For
the complex case the adjoint conjugates: the packing takes the sign of
the imaginary plane from the wrapper type. `_dd_matmul_small!` must
accept the same operands; check its signature.
This is a `fix`: `A'*B` at or above the size threshold now returns the
words of the plane kernel, not those of the generic path. The invariant
that makes it testable: `A' * B === Matrix(A') * B`, and likewise for
`transpose`, views, and both operands wrapped, at sizes on both sides
of the threshold. Add accuracy against `BigFloat`.
G6 on every supported Julia version: LinearAlgebra's own `mul!` methods
for wrapped operands differ between 1.10 and 1.13, and the prototype's
"no new ambiguity" was observed on 1.12 only.
1E.1 (the non-finite guard) precedes this step, so the new entry points
inherit it.
*Review:* the draft called this a `move`. The corpus subjects `matmul5`
and `matmul8` are below the threshold and would not notice, but the
words a user sees change.

**3.4 `move`. `mul!(y, A, x)` (2.3).** The kernel is inside
`Base.:*(A::Matrix{T}, x::Vector{T})`. Extract it as
`_matvec!(y, A, x)`, call it from both `*` and
`LinearAlgebra.mul!(y::Vector{T}, A::Matrix{T}, x::Vector{T})`, and fall
back to the generic method under the same conditions as now. Test
`mul!(y, A, x) === A * x`, the five-argument form, aliasing of `y` with
`x` (must fall back or copy, as LinearAlgebra requires), and zero
allocation beyond the two word buffers.

**3.5 `move`. One buffer in `_ps_polyval` (2.4).** Reuse the block
buffer across the Horner steps. Bit-identical on the corpus subjects
`matexp5`, `matexp8`, and on n = 64 by `mismatches`.

### Sequence 3B. Scalar

**3.6 `move`. `hash` with a low word (2.6).** In `contract/hash.jl`,
between the two existing fast paths and the generic fallback:

    n1, p1, s1 = Base.decompose(hi)
    n2, p2, s2 = Base.decompose(lo)
    d = p1 - p2
    if 0 <= d <= 70
        n = (Int128(n1) << d) + (s1 == s2 ? Int128(n2) : -Int128(n2))
        return invoke(hash, Tuple{Real,UInt}, _ExactValue(n, p2, s1), h)
    end

`_ExactValue` is a private three-field `Real` whose only method is
`Base.decompose`; it exists so that Base's own algorithm runs on an
`Int128` numerator instead of a `BigInt`. It is never returned or
stored. Tests, in `test/conformance/`: `hash(x, h) == hash(big(x), h)`
and `== hash(Rational(big(x)), h)` on 200,000 pairs and the edge list of
the prototype (low word subnormal, exponent gaps of 0, 70, 71, and
beyond, opposite signs, `floatmin`); equality of hashes for `isequal`
values across the three widths; zero allocations. Run on every
supported Julia version, because the property depends on Base's
`hash(::Real)` and on `decompose` returning `(numerator, exponent,
sign)` there.
*Review:* (a) two alternatives were considered and rejected: calling
Base's internal hashing helpers directly (their names changed between
1.10 and 1.13), and making `Base.decompose(::Double64)` itself return an
`Int128` when it can (a union return type for every other consumer).
(b) The package already defines `Base.decompose` methods in
`contract/decompose.jl`, so relying on that protocol is not new. (c) The
sign handling `s1 == s2 ? + : -` assumes `decompose` reports the sign
separately from a non-negative numerator; assert that in the test.

**3.7 `move`. Hyperbolic kernels (2.8).** In `hyperbolic.jl:16-30` use
`_batch_sub`, `_batch_add`, `_batch_inv`, `_batch_div`, `mul_by_half`,
`mul_by_two` in the ordinary branch, with the comment that states why
the operands are ordinary (the branch condition bounds `exp(|x|)`), as
`asinh` does. From the prototype:

    w = exp(abs(x)); copysign(mul_by_half(_batch_sub(w, _batch_inv(w))), x)   # sinh
    w = exp(-mul_by_two(abs(x))); copysign(_batch_div(_batch_sub(1.0, w), _batch_add(1.0, w)), x)  # tanh

with the literals written for the word type. Bit-identity must be shown
over the whole branch, including its ends and the values where `w`
underflows; the prototype covered `1 < |x| < 37.5` for `sinh` and
through `Inf` for `tanh`. `_sinhcosh` of 1D.6 is defined here.

**3.8 `move`. `rand` (2.9).** Replace two `ldexp` calls and the
normalizing constructor:

    @inline _rand_steps(::Type{Float64}) = (0x1p-53, 0x1p-106)
    @inline _rand_steps(::Type{Float32}) = (Float32(0x1p-24), Float32(0x1p-48))
    @inline _rand_steps(::Type{Float16}) = (Float16(0x1p-11), Float16(0x1p-22))

    hi = F(_randbits(rng, F)) * a
    lo = F(_randbits(rng, F)) * b
    # |lo| < 2^-p <= |hi| unless hi is zero, where the sum is exact anyway.
    return unsafe_double(F, two_hilo_sum_(hi, lo)...)

Both products are exact (an integer below `2^p` times a power of two,
within range; for `Float16` the second step `2^-22` is subnormal and the
products are multiples of it). Tests: `mismatches` against the old
method on 10^6 draws per type from the same seed, kept in the commit as
a pinned checksum of the first 4096 draws per type and generator so the
stream cannot change unnoticed later; the range and grid properties the
docstring states. Delete the unconstructible complex sampler in the same
file if 2.2 has not.
*Review:* the prototype wrote `F(2.0^-p)`, a bare `Float64` literal in
generic code, against the rule; the constants are per-type methods like
`_randbits` just above them.

**3.9 `move`. `add2`, `sub2`, `mul2`, `div2` (2.10).** `add_fpfp_db`
and `sub_fpfp_db` pass a two-sum result through the normalizing
constructor; use `unsafe_double(T, two_sum(x, y)...)`. For `mul2` and
`div2` the second pass matters only near underflow: take the bare path
when the operands pass the bit-pattern range test the guarded kernels
already use (reuse that predicate; do not write a second one), and the
present code otherwise. Tests: `mismatches` over 2 x 10^6 inputs per
word type and every special bit pattern, and specifically below
`floatmin * 2^(p+2)` where the unguarded form is known to differ; the
operators `⊕ ⊖ ⊗ ⊘` follow because they call these.
`mul2` 5.1 to 1.8 ns; 8x in a loop.

**3.10 `add`. Precompilation (2.16).** Extend `src/precompile.jl` in its
existing style with `inv`, `\`, `exp` of a matrix, `mod`, `rem`, `hash`,
`show` for the `IO` types a REPL and `print` use, `^`, and the
`Double32` entry points. Add `benchmark/latency.jl`, report-only: first
call times in a fresh process for a fixed list, so the numbers in the
reassessment (0.74 s, 0.42 s, 0.16 s) can be re-measured. Record
precompilation time and cache size before and after; they are the cost.
Check each `precompile` returns `true` in the latency script, since a
signature that does not match fails silently.

**3.11 Precondition, then `move`. Packed LU (2.2).** Not started until
the reason for `_lu_head_admitted`'s lower bound `2^-20` is known. It
came in with `01c83931` ("Recover CPU performance in DoubleFloats 2.0")
and neither `docs/` nor `planning/` mentions it. Steps:
1. Read that commit and `docs/archive/regainspeed.md` for the derivation; if
   none, derive the bound the kernel actually needs (`_panel_product`
   and `sub_pair_core` are unguarded, so the requirement is that no
   intermediate be subnormal or overflow) and write it as the comment
   above the predicate.
2. Set the bound from the derivation, not from the prototype's
   `2^-300`.
3. Remove the `n <= 64` cap in `lu!`, or raise it to where the packed
   form stops winning (measure 128, 256, 512, 1024).
4. Test: factors and pivots `===` those of the generic method
   (`invoke`) on random, sparse, integer, triangular, and graded
   matrices at n = 8 to 256; the one signed-zero difference seen in the
   review must be reproduced and either removed or shown to be a zero of
   the opposite sign in a position where the generic path's sign is
   itself an accident, and then documented in the test.
*Review:* held back in section 10 for the same reason; the step now says
what "explained" means.

### Sequence 3C. Mixed widths and conversions

**3.12 `move`. `Double32 - Float64` (2.12).** In `arith/mixed.jl:18-26`
add `x - y = x + (-y)` and `y - x = (-x) + y` beside the existing `+`
methods. Bit-identical on 10^6 pairs and the special grid; 6.2 to 3.0
ns.

**3.13 `move`. `Int128(x)` (2.13).** In `contract/convert.jl:46-51`:
when the value is an integer and `abs(hi) < 2^126`,
`Int128(hi) + Int128(lo)`; otherwise the present path, which also keeps
the present errors. `UInt128` rejects a negative sum. Test against the
old method on 200,000 values, including the exception type.

**3.14 `fix`. `Double16` subtraction (2.14).** Define `-` as
`x + (-y)` so it takes the `Float64` route that `+` has. The result
changes (maximum error 2.27 to 0.50 unit), so the corpus subjects
`-2/Double16` and those that subtract internally are regenerated and
named.

**3.15 `move`. `Double16` quotient and remainder (2.15).** Route
`fld`, `cld`, `div`, `rem`, `mod` for `Double16` through the exact
`Float64` value as `Double32` does. While there, `divrem.jl:600-608` is
written for `IEEEFloat` and serves `Float16` only: narrow its signature
(section 6). No mismatch on 12 x 10^6 cases in the prototype; corpus
subjects `mod2/Double16`, `rem2/Double16` unchanged.

## Phase 4. `Double32` through `Float64`, and `coth`

**4.1 `move`. One mechanism.** `widened.jl` (`_MachineScalar`,
`_machine_eligible`, `_exact_float64_pair`) and `double32.jl`
(`_double32_exact`, `_double32_split`) implement the same idea. Keep the
`double32.jl` form (8 to 16% faster, identical results): for `Double32`,
`_MachineScalar` calls `_double32_exact` and `_double32_split`;
`_machine_eligible(f, ::Double32)` and `_exact_float64_pair` go if
nothing else uses them. `Double16` keeps `_half_value`. Corpus unchanged
for `sin`, `cos`, `log10` of `Double32`.

**4.2 `add`. A qualification tool.** `test/tools/qualify32.jl f lo hi`
prints, for a function and a range of the high word: the fraction of
arguments admitted, maximum and mean error of the present route and of
the `Float64` route against `BigFloat`, the worst argument, and any
result that is a negative zero, infinite, NaN, or beyond
`floatmax(Float32)`. Its output for each adopted range is saved under
`docs/reports/` and cited by the route's `source`.
*Review:* the existing ranges cite `docs/newfixes.md` entries 23 to 33
for the same evidence; the tool makes that evidence reproducible and
gives the new `source` strings somewhere to point.

**4.3 `fix`, one commit per family. Extend the ranges (3.1).** For each
function of the table in 3.1, add a `_double32_range` method (or widen
the existing one) and add the function to the list that selects the
`Float64` route. Families: inverse circular (`asin`, `acos`, `acot`,
`acsc`, `atan`); circular (`tan`, `cot`, `sec`, `csc`); hyperbolic and
inverse hyperbolic; pi-scaled (`sinpi`, `cospi`); exponential and
logarithmic (`expm1`, `log1p`, `log`, `log2`, `exp10`). Leave out `asec`
and `asech`. Rules for each range:
- It excludes every argument whose result can be a negative zero,
  infinite, NaN, or beyond the `Float32` range, as the comment above
  `_double32_plain_range` requires; 4.2 reports these.
- The admitted maximum error is below 0.15 unit; otherwise the range is
  narrowed.
- The route record states the domain and the tested range actually
  qualified, and `samples`.
- **Batch agreement.** `batch/double32.jl` holds the `simdmap!` routes
  for `Double32`. Confirm that `test/unit/simd_elementary.jl` asserts
  `simdmap!(f, …)` equals the scalar `f` element by element; if it does
  not, add that assertion first (`add`). Then each family's commit moves
  the batch route with the scalar route so the assertion holds. The
  reassessment noted all six `Double32` batch records report `(-8, 8)`
  where the predicates admit less; correct the records in these commits.
- Corpus: the subjects `<f>/Double32` and `batch<f>/Double32` of the
  family change and no others; G3 shows finite-value changes only.

**4.4 `fix`. `Double64` `coth` (3.2).** In `hyperbolic.jl:37`:

    function Base.coth(x::Double64)
        if abs(HI(x)) > 1
            w = exp(-mul_by_two(abs(x)))
            return copysign(_batch_div(_batch_add(1.0, w), _batch_sub(1.0, w)), x)
        end
        return inv(tanh(x))
    end

The first form must not be used at or below 1 (4,340 units there). The
threshold is on the high word; show by `maxerr` that both sides are
under their stated bounds at the seam (`1 ± ulp`, pairs with high word
exactly 1 and either sign of low word). Check zero (signed infinity),
`±Inf`, NaN, and large arguments where `w` underflows to zero and the
quotient is exactly one. `Double32` and `Double16` reach `coth` through
the widened route, so corpus subjects `coth/Double64`, `coth/Double32`,
`coth/Double16` change; no others. 73 to 35 ns; maximum error 1.88 to
1.11.

## Phase 5. Documentation

All `doc` commits. None changes code except 5.3.

**Status, 2026-12-09:** 5.1 and 5.2 are done in the working tree, ahead
of the order above and not yet committed, together with the three
`CONTRIBUTING.md` corrections of step 0.1 (the `doc` commit kind of 0.1
is not yet added). Still open from 5.2: the `test/quality.jl` check that
`CITATION.cff` and `Project.toml` agree on the version. Changes beyond
the text of 5.1 and 5.2: `docs/reports/accuracies.jl` now stamps the
report with the date and the last commit that touched `src/` or `ext/`,
and the report was regenerated on Julia 1.12.7. `special.md` states the
present widening of `agm`, `agm1`, and `ellipk`, so 1C.2 must change it
again.

**5.1 Facts.** (1) The CUDA override list in `docs/src/device.md:16-17`,
`test/gpu32/README.md:25`, and `LowLevelChanges.md:33-35`: generate the
list from the extension source once, state it in `device.md`, and make
the other two refer to it. (2) Multiplication:
`LowLevelChanges.md:173-175` and `docs/upstream.md` say operands are
ordered by magnitude; the kernel is symmetric with no ordering.
(3) `docs/src/special.md:3-4` after 1C.2. (4) `addingfunctions.md`:
`src/special/` does not exist; `import` is not allowed.

**5.2 Metadata.** `CITATION.cff` to 2.0.0 and its date;
`WhatIsNew.md:46-49` links to the tag `v2.0.0`; `README.md:67`
"Antropic"; README links all to hosted pages; `test/README.md`
rewritten from `runtests.jl` and `test/tools/README.md`;
`docs/reports/accuracy_report.md` regenerated at the phase's commit and
stamped with it. Add to `test/quality.jl` a check that the version in
`CITATION.cff` equals the one in `Project.toml`, so it cannot go stale
again.

**5.3 `move`. Route sources.** Eleven route records cite
`planning/checkpoint.md`. Extract the derivation each one relies on
into `docs/reports/routes.md` (one section per route, with the
measurement and its date), change the eleven strings, and add to
`test/routes.jl`: every `source` names an existing file under `docs/`,
and none names `planning/`. After this the working documents can be
archived without breaking the public `guarantee` API.

**5.4 Structure.** In this order, each its own commit: one `NEWS.md`
grouped by topic with the present `WhatIsNew.md` as its opening section
and `LowLevelChanges.md` folded in; `upgrade.md` keeps only how to
migrate; installation and compatibility in `index.md` only; precision
floors in `characteristics.md` only; the batch interface in
`userguide.md` only; vocabulary (pair, high word, low word, kernel,
route) applied across the manual, with "head", "route", "tier",
"carrier" added to the glossary and the 33 unlinked entries linked or
removed. Then move superseded working documents to `docs/archive/`,
keeping `docs/reports/arithmetic.md`, `downstream.md`, `upstream.md`,
`worstulps.md`, and `qualification.toml` where they are. `reassess.md`
and this file are archived when the work closes.
*Review:* 5.3 was last in the draft; it is the only item here that a
user of the API can observe, and archiving depends on it.

## Phase 6. Decided items

Each implements a ruling of "Decisions taken".

**6.1 (D1) `Float128` round trips.** The native forms at 1 to 1.6
units are not adopted. For the two mildest groups, try to reach 0.5
unit natively: (a) `sin` and `cos` for `6.28 < |x| < 1600` with a
three-word reduction by `pi/2` (prototype `reduce_halfpi`, 0.84 to 0.94
unit with a two-word tail; carry the third word into the kernel);
(b) `acos` (0.78) with one Newton correction from `cos`. A function
switches route only when `qualify`-style evidence shows 0.5 unit or
better, as a `fix` with its corpus subjects. If neither reaches 0.5
unit, both keep their present route and the attempt is recorded in
`docs/reports/`. `asin`, `acsc`, `atan(y, x)`, `tan`, and complex
`sqrt` keep `Float128`.

**6.2 (D2) Stepping symmetry.** `ulp` and `posulp` in
`reflection.jl:98-100` are one sign-dependent function. Define the step
on the magnitude: `nextfloat(x)` for negative `x` is
`-prevfloat(-x)`, `eps(x) == eps(abs(x))`; delete `posulp`, keep `ulp`
if exported (with a deprecation for `posulp` if it is). Tests:
`nextfloat(-x) === -prevfloat(x)` and `prevfloat(nextfloat(x)) === x`
on 200,000 values and every power of two for each type. Corpus subjects
`nextfloat`, `prevfloat`, `eps`, `ulp` change at powers of two only (G3).
`fix`, in 2.1.0.

**6.3 (D3) `GPUDouble32` rules.** Document in `docs/src/device.md` that
mixing with `Float64` is a promotion error and why; give that error a
message that names the rule, if the present one is Base's generic
promotion failure. Make
`convert(Int, x)` throw `InexactError` for a non-integer on the host;
confirm with `test/devicecheck.jl` that the method still compiles for
the device or is host-only. Also here, from section 7: choose one arity
convention so `route(atan, x, y)` returns a record as `route(^, x, y)`
does; make `Route` and `Guarantee` `public` and documented; have
`simdmap` and `simdmap!` accept the same argument shapes and throw an
`ArgumentError` when `threaded = true` cannot be honoured.

## Phase 7. Device

Constraints on every device kernel, beyond the general rules: no
`Float64`, no branch on data (`ifelse`), no allocation, no exception on
the device path, `fma` for every product that feeds a sum. Evidence for
each step: host bit-identity by `mismatches` on at least 200,000 inputs
and the specials files (`test/gpu32/specials.toml`,
`power_specials.toml`); `test/devicecheck.jl` and `test/contraction.jl`;
then `test/gpu32/runtests.jl` on a real device, run by the maintainer
(D7), with
`test/gpu32/status.txt` and `docs/reports/device/qualification.toml`
updated in the same commit.

**7.1 `move`. Device routes as a table.** Before changing kernels: the
eleven-field `Route(…)` written out seven times becomes one helper, as
`_host_elementary_route` is for the host, and the sixteen
`Base.f(x::GPUDouble32) = evaluate(…)` lines become a loop, as the
arctrig and hyperbolic files already do. Routed and direct `exp` both
take 15.7 ns, so this costs nothing; it makes 7.2 to 7.4 small diffs.

**7.2 `move`. `^` (2.17).** Taper the two polynomials and use the lean
triple product; 3170 to 558 ns, identical on 200,000 inputs. Redo the
derivation in `docs/reports/device-power.md` for the new product
**before** the code is merged: bit-identity on a sample is evidence for
those inputs, and the route's guarantee rests on the derivation.

**7.3 `move`. `sin` and `cos` (2.18).** One series chosen by quadrant
parity with `ifelse` on the coefficients, not a branch. 34.6 to 20.0 ns.

**7.4 `move`. Hyperbolic and inverse circular (2.19).** Word kernels for
operands known ordinary. `sinh` and `tanh` were measured; measure the
others of the same shape before changing them and change only those that
gain.

**7.5 Not adopted (2.20; ruling D8).** The Cody–Waite reduction in
`gpu32_trig.jl:79-116`, its certificate generator in
`gen/constants32.jl`, and the tables it generates stay as they are. No
device measurement is needed for this item. One `doc` change only: a
comment above the Cody–Waite path recording that on the host it
measured slower than the Payne–Hanek path it guards (103 against 51 ns,
2026-12-09), that it is kept by decision, and that its cost on a device
was not measured, so the next reader does not rediscover the question.
7.3 (one series by quadrant parity) is independent of the reduction and
proceeds.

**7.6 Measure, then adopt or drop (2.21; ruling D9).**
`src/batch/blocks.jl:63` admits a block with a short-circuit
`all(predicate, block)`. The proposal replaces it with a `@simd`
reduction that does not exit early. The evidence so far is one run on
two functions: `Double64` `inv` on all-admitted input, 1.77 to 1.30 ns
per element; `exp` on all-rejected input, 2.43 to 2.77 ns, 14% slower.
Results are bit-identical either way. Nothing changes in `src/` until
the following are measured. This is host work and does not wait on D7.

1. `add`: benchmarks, for each batch function and for `Double64` and
   `Double32`, on four inputs of 10^4 elements: every block admitted;
   every block rejected; 1% of blocks holding one rejected element; 10%
   of blocks holding one. `inv` alone overstates the gain, because its
   kernel is the cheapest and the check is the largest share of its
   cost.
2. Measure three forms: the present short-circuit; the full `@simd`
   reduction; a hybrid that tests the first element with a short-circuit
   and reduces over the rest. The hybrid is not prototyped. It is meant
   to reject an all-rejected block at its first element and keep the
   vectorized check otherwise; a block whose only rejected element is
   late still pays the full scan.
3. Rule: adopt a form, as a `move`, only if no benchmark of step 1 and
   none in the existing suite is slower than the present code beyond the
   G5 limit of 1.05, and at least the all-admitted workloads are faster.
   If no form meets that, drop 2.21 and record the measurements in
   `docs/reports/` so it is not proposed again. The benchmarks of step 1
   stay either way.

Evidence for an adopted form: `mismatches` between `simdmap!` before and
after on every input of step 1, including blocks with NaN, infinities,
zeros, and subnormals at the first, a middle, and the last position;
zero allocation, as `test/unit/simd_elementary.jl` already asserts;
the threaded path, which admits blocks the same way.
*Review:* the reassessment listed this under "speed with identical
results" with a caveat. A change that slows some inputs does not meet
the brief's "no attendant performance hit" as it stands, so it became a
measurement with a stated pass rule instead of a step.

## Phase 8. Duplication and idiom

Items attached to a step that already edits the file. The cleanup is a
separate `move` commit immediately before or after its host, never
mixed into a `fix`.

| Item (sections 5, 6) | Host step |
|:--|:--|
| Four `mod*pi` bodies | 1B.3 (done by it) |
| `quadmath.jl` three copies; restated `convert` methods there | 1A.3 |
| Commented Maple output in `complex.jl` | 1D.2 |
| Four matrix `^` bodies | 1E.2 |
| `_planes` and `_pack_planes!`; complex four-product sequence | 3.1 |
| `ulp`, `posulp`, `negulp` | 6.2 and 2.2 |
| Device `Route` records and one-line methods | 7.1 |
| Unreachable `T === Float64` tests | 2a.4 |
| `divrem.jl:600-608` signature | 3.15 |
| `ErrorException("matrix must be square")` in `matfun.jl` | 3.5: use `LinearAlgebra.checksquare` |
| Stale comment header of `core/predicates.jl`; stale citations and headings in `explog.jl`; `tables.jl:3-4` | 2a.2, 2a.3 |
| Pi stored four times; `log(2)` likewise | 1B.3 for pi (the kernel names one triple; the others become aliases, then go) |

Items that need a step of their own, in this order:

**8.1 `move`. `FloatWithFMA` to `IEEEFloat`.** 30 sites, identical
type. Mechanical; done at a moment when no other branch is open, since
it touches many files. Delete the alias.

**8.2 `move`. `src/eft/errorfree.jl`.** Delete the commented-out
implementation at the top; one docstring for `two_hilo_sum`, without the
sentence about an operand swap the code does not perform. Do **not**
merge the guarded and unguarded families: the guarded forms are used in
`constants/triple*.jl`, `arith/fma.jl`, and `contract/divrem.jl`, and
which sites may drop the guard is a per-site proof, outside this plan.

**8.3 `move`. Small equalities.** `floatmax`: three literal methods to
the one generic form (checked `===` for all three types). `core/type.jl`:
drop the `Tuple{T,T}` methods of `HI`/`LO`/`HILO` covered by the
`Tuple{T1,T2}` ones, and the two constructors that restate Base.
`core/constructors.jl`: `_round_to` and `_narrow_pair_fast` call
`_rounds_alone` instead of repeating it, if G5 on construction is
unchanged. `arith/fma.jl:141-149`: one `muladd` body. `triple.jl`:
`mul323` in terms of `mul322` plus its last four lines.
`contract/divrem.jl`: name the repeated `up = …` and `rneg = …`
expressions as two inline helpers. Nine restated `convert` methods in
`contract/convert.jl:177-190` and seven in `core/gpudouble32.jl:43-48`:
delete each only after timing shows the Base fallback equal and G6 shows
no ambiguity appears. One commit per file.

**8.4 `move`. Signatures.** `where {T<:Float64}` to a concrete
argument type; bare `where {T}` to `{T<:IEEEFloat}` where the siblings
have it (17 places); remove unused type parameters (21 places). After
each file, G6, since a signature change can create an ambiguity.

**8.5 `fix`, in 2.1.0. Deprecations.** `+ - * /` between a
`DoubleFloat` and a `Tuple{T,T}` (`operators.jl:88-98`) and
`Vector{DoubleFloat{T}} + T` (`mixed.jl:5-16`): `Base.@deprecate` to
`x + DoubleFloat{T}(t...)` and to broadcasting, with tests in
`test/unit/deprecated.jl` and lines in `upgrade.md`. Docstrings for the
seven deprecated exports that lack one. Extensions: the 27 one-line
SpecialFunctions methods to a loop; the shared part of the real and
complex `eigen` bodies to one function.

**8.6 Not done. `@inline`.** 1,001 uses. No wholesale removal: the gain
is cosmetic and the risk is to tuned paths.

## Sequence and releases

    Phase 0   0.1  0.2  0.3  0.5
    Phase 2a  2a.1 .. 2a.4
    Phase 1   1A.1 .. 1A.6 | 1B.1 .. 1B.4 | 1C.1 1C.2 | 1D.1 .. 1D.6 | 1E.1 .. 1E.5
    Phase 2   2.1  2.2  2.3
    Phase 3   3.1 .. 3.5 | 3.6 .. 3.11 | 3.12 .. 3.15
    Phase 5   5.1  5.2  5.3  5.4
                                                   -> release 2.0.1
    Phase 4   4.1  4.2  4.3  4.4
    Phase 6   6.1  6.2  6.3
    Phase 7   7.1 .. 7.4           (needs the device run of D7)
              7.6                  (host only; measure, then adopt or drop)
    Phase 8   8.1 .. 8.5
                                                   -> release 2.1.0

Dependencies that cross sequences:

- 1A.3 before 1D (complex `sqrt` and the special-value exit use the
  conversions).
- 1A.2 before any step that returns a special value.
- 1E.1 before 3.3.
- 3.7 with or before 1D.6 (`_sinhcosh`).
- 4.1 before 4.3; 4.2 before 4.3.
- 5.3 before any working document is archived.
- 7.1 before 7.2 to 7.4.
- 1B.4 does not depend on 1B.3: with the band removed, `cot` no longer
  calls `mod1pi`. Confirm that no other live code in `trig.jl` does.
- Sequences 1B, 1C, 1E, 3A, 3B, 3C are otherwise independent of one
  another and can proceed in parallel on separate branches. 1D and 3B
  both edit `hyperbolic.jl` and `complex.jl`; keep them on one branch.

One pull request per sequence. G7 (all Julia versions) and a full G5
before each merge. Each release: corpus header updated to name the
release it was recorded from, `NEWS.md` lists every `fix` with its
before and after, and `benchmark/compare.jl rev:v2.0.0 path:.` output
is published as the 2.0.0 benchmarks were.

## What this plan does not establish

- No step has been implemented. The code shown is from prototypes run
  outside the repository on Julia 1.12.7, or is a sketch marked by its
  surrounding text.
- The speed and error figures are those of `docs/reassess.md`, mostly
  from single runs. Each step re-measures before it claims a number.
- Nothing has been run on a GPU or on Julia 1.10, 1.11, or 1.13. D7
  assigns the device run; until it is made, 2.17 to 2.19 are qualified
  on the host only.
- Whether a native `sin`, `cos`, or `acos` can reach the 0.5 unit that
  D1 requires is not known. 6.1 is an attempt with a stated bar, not a
  promised result.
- Items marked *confirm* (whether `Double32` and `Double16` reach the
  generic `^`; whether `mul_by_half` accepts every `agm` argument type;
  whether the `simdmap!` and scalar agreement is already asserted; which
  test-only names are documented; the reason for the `2^-20` bound) are
  open until the named check is made.
- The `BigFloat` fallback for very large arguments in 1B.3 and the
  matrix `expm1` method in 1E.3 are new numerical code with no
  prototype.
