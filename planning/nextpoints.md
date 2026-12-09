# Next points

The work that remains before 2.0, one task after another, from the state
recorded in `checkpoint.md` on 2026-11-27 (branch `stage1`, head
`d5d961a7` plus the checkpoint commit).

Gates 1 and 2 hold. The checkpoint records the Gate 3 route, batch, and
documentation checks. The N-29 legacy export ruling is implemented.
The checkpoint records Gate 4 evidence through N-36 and for N-38 and
N-39. N-40 still needs the candidate CI and CUDA control results.
N-37 is inapplicable because core routes still use Float128.

**Ids.** `[N-01]` to `[N-45]` are labels. The order of work is the order
of the table below; `[N-44]` and `[N-45]` were added after the others and
sit where the table puts them. Each task
names where it comes from: a step of `apoth_completing.md` (S15 is its
step 15) or a step of `gpu32_meld.md` (M1 to M14). Those documents hold
the design; this one holds what to do.

**Every task follows the loop** of `apoth_completing.md` §1: start clean,
test first, one kind of change per commit, suite, corpus, benchmark,
`NEWS.md`, checkpoint. It is not repeated below.

**Tools.** In `test/tools/`, with a README: `setup.jl` (an environment
to run them in), `suite.jl`, `conformance.jl`, `corpusdiff.jl`,
`classify.jl`, `tripwire.jl`. `test/golden/diff.jl path:OLD path:.` shows
the inputs behind a corpus difference and needs a worktree of the old
commit.

## At a glance

| Id | From | Task | Needs | Gate |
|:--|:--|:--|:--|:--|
| N-01 | S15 | Method ambiguities | | 1 |
| N-02 | S15 | `clamp`, `lerpi` reviewed | | 1 |
| N-03 | S15 | Non-public `Base` names pinned; `_uinttype` | | 1 |
| N-04 | S15 | `Aqua.test_all` | N-01 | 1 |
| N-05 | S15 | JET on the public entry points | N-04 | 1 |
| N-06 | S15 | Remaining `@eval` loops | | 1 |
| N-07 | M1 | `devicecheck` extension | | 1 |
| N-08 | M1 | Survey file, P-F32 harness, tripwire in the suite | N-07 | 1 |
| N-09 | M3 | Word suite for the total operations, both underflow modes | | 1 |
| N-44 | ruled | Exact `mod` and `rem` | N-09 | 1 |
| N-10 | S15 | Corpus diff since Gate 0 against predictions | N-01–N-09, N-44 | 1 |
| N-11 | S15 | Benchmark audit; `Double32` linear algebra | N-10 | 1 |
| N-12 | S15 | **Gate 1**, tag `2.0.0-alpha.1` | N-01–N-11 | 1 |
| N-13 | S16 | Shortest round-trip digits | N-12 | 2 |
| N-14 | S17 | `string`, `print` | N-13 | 2 |
| N-15 | S18 | `show`: `repr`, typed containers, compact | N-14 | 2 |
| N-16 | S19 | `Printf` | N-14 | 2 |
| N-17 | S20 | `showtyped`; **Gate 2**, tag `2.0.0-alpha.2` | N-15, N-16 | 2 |
| N-18 | S21 | Route records and their suite | N-17 | 3 |
| N-19 | M4b | Contraction-closed cores | N-18 | 3 |
| N-20 | M5b | `sqrt`, `inv`, `cbrt`, `hypot`, `fma`, `ldexp`, `frexp`, integer `^` total | N-19 | 3 |
| N-21 | S22 | Arithmetic audit: citations, tiers, docstrings | N-20 | 3 |
| N-22 | S23 | `floatmin_full`; reflection in one place | N-18 | 3 |
| N-23 | M6 | `GPUDouble32` | N-20, N-08 | 3 |
| N-24 | M7 | Constant generator; worst-case search; certificates | | 3 |
| N-25 | S24, M8 | Families as routes; exponentials and logarithms on words | N-18, N-23, N-24 | 3 |
| N-45 | ruled | `acoth` held to its bound | N-25 (the `archyperbolic` sub-step) | 3 |
| N-26 | S25, M13 | Batch kernels as routes | N-25 | 3 |
| N-27 | S26 | `public` | N-26 | 3 |
| N-28 | Gate 3 | First `devicecheck` with Float32-only device code | N-07, hardware | 3 |
| N-29 | S27 | Docstrings; doubtful exports; **Gate 3**, tag `2.0.0-beta.1` | N-21–N-28 | 3 |
| N-30 | S28 | Gate harness for `Float128` replacements | N-29 | 4 |
| N-31 | S29 | `sinpi`, `cospi` by exact reduction | N-30 | 4 |
| N-32 | S30–34 | Gated `Float128` replacements | N-30 | 4 |
| N-33 | M9 | Trigonometric reducer and functions on words | N-24, N-25, N-30 | 4 |
| N-34 | M11 | π forms, inverse, hyperbolic families on words | N-31, N-33 | 4 |
| N-35 | M12 | Real powers on words | N-25, N-34 | 4 |
| N-36 | S35 | Linear algebra and special functions to extensions | N-29 | 4 |
| N-37 | S36 | Quadmath to an extension, if R3's list is empty | N-31, N-32 | 4 |
| N-38 | S37 | Precompile workloads | N-36 | 4 |
| N-39 | S38 | Reduced exports; `deprecated.jl` | N-29, N-36 | 4 |
| N-40 | S39 | Transparent broadcast; **Gate 4**, tag `2.0.0-beta.2` | N-26, N-33–N-39 | 4 |
| N-41 | M10 | Device qualification without using `Float64` | N-40, hardware | 5 |
| N-42 | M14 | Device manual page; generated support table | N-41 | 5 |
| N-43 | S40 | Release candidate | N-41, N-42 | 5 |

Three items were unscheduled and were ruled on 2026-11-27: `mod` and
`rem` are to be exact (`[N-44]`), `acoth` is to be supported like any
other function (`[N-45]`), and the test helper `exactbig` is provided
(done).

---

## Gate 1 — correctness

### [N-01] Method ambiguities

- **Needs:** nothing.
- **Do:**
  1. `Test.detect_ambiguities(DoubleFloats)` lists five (twelve at the
     start). Print them.
  2. For each pair, remove the less specific method; do not add a third.
  3. Likely members: the tuple arithmetic at `arith/operators.jl`
     (`x + (hi, lo)`, eight methods, D18 in spirit), `clamp`, `fld`/`cld`
     with a word.
- **Commits:** `drop` or `fix`, one per group.
- **Done when:** the count is zero and a test in `test/quality.jl`
  asserts it.

### [N-02] `clamp` and `lerpi`

- **Needs:** nothing.
- **Do:**
  - `clamp`: compare each package method with `Base`'s generic `clamp`
    after promotion on the conformance values. Delete those that agree.
  - `lerpi`: keep, with a test that fails if `Base` stops calling it:
    `range(Double64(0), Double64(1), length = 11)[4]` exact to the last
    bit.
  - What is left of `contract/approx.jl` (`lerpi`, `floatmin2`) moves to
    files named for what they hold.
- **Commits:** `drop`, `add`, `move`.
- **Done when:** `contract/approx.jl` is gone or holds only what its
  name says.

### [N-03] Non-public names of `Base`

- **Needs:** nothing.
- **Do:**
  1. `_uinttype(::Type{F})`, three methods, in `eft/`. Replace
     `Base.uinttype` in `core/constructors.jl` (`_dropped_bits`,
     `_half_dropped`), in `elementary/` and `batch/`, and in
     `test/words/eft_cases.jl`.
  2. A comment block in `test/quality.jl` listing each remaining
     non-public name with the test that pins it:

     | Name | Pinned by |
     |:--|:--|
     | `Base.decompose` | `construct/decompose is exact/*` |
     | `Base.lerpi` | the `range` test of N-02 |
     | `Base._cpow` | a complex power on the corpus |
     | `Base.mightalias` | the overlap test of `simdmap!` |
     | `Base.MPFR.libmpfr`, the rounding enum | `explog` boundary tests |
     | `Base.exponent_bias` | `explog.jl:41` |

  3. Enable `check_all_qualified_accesses_are_public` and
     `check_all_explicit_imports_are_public` with those names in `ignore`.
- **Commits:** `move`, `add`.
- **Done when:** both checks pass with the listed exceptions only.

### [N-04] Aqua

- **Needs:** N-01.
- **Do:** add Aqua to `test/Project.toml`; `Aqua.test_all(DoubleFloats)`
  in `test/quality.jl`. Expect: undefined exports, unbound type
  parameters (`where {T}` on `lerpi`, `clamp`), the weak dependency
  `KernelAbstractions` with no extension yet (N-07 closes it; until then
  either do N-07 first or exclude that one check with a note).
- **Commits:** one `fix` per finding, then `add`.
- **Done when:** `test_all` passes without exclusions.

### [N-05] JET

- **Needs:** N-04.
- **Do:** `JET.report_package` or `@test_call` on the exported entry
  points for the three types. Its second purpose: step 2 dropped the
  tuple constructors, and a call with a tuple held in a variable cannot
  be found by text search. Three were found by tests. JET finds the rest.
- **Commits:** `fix` per finding, `add`.
- **Done when:** no report on the entry points; any accepted report is
  listed with its reason.

### [N-06] Remaining `@eval` loops

- **Needs:** nothing.
- **Do:** `grep -n '@eval' src/core src/contract src/arith`. Each loop
  over the three types becomes one parametric method. Known: `eltype`
  (delete, `Base` supplies it), `precision`, `fld`/`cld`/`tld`/`sld` in
  `arith/rounding.jl`, the `Complex` constructors.
- **Commits:** `move`, corpus unchanged.
- **Done when:** no `@eval` over the types in those three directories.

### [N-07] `devicecheck`

- **Needs:** nothing. No device is needed to write it: `KernelAbstractions`
  has a CPU back end.
- **Do:**
  1. `Project.toml`: `[extensions] DoubleFloatsKernelAbstractionsExt = "KernelAbstractions"`.
  2. `src/`: `function devicecheck end`, public, with its docstring.
  3. `ext/DoubleFloatsKernelAbstractionsExt.jl`: `devicecheck(backend)`
     runs one kernel over inputs loaded at run time and returns a named
     tuple:

     | Field | Test |
     |:--|:--|
     | `rounding` | Half-way sums and products in both directions |
     | `fma` | `fma(a, b, -(a*b))` equals the exact error, a thousand pairs |
     | `contraction` | A product written with separate operations, against the host |
     | `eft` | `two_sum_`, `two_prod_` exact on a thousand pairs |
     | `sqrt`, `div` | Correctly rounded on a sample |
     | `underflow` | `:gradual` or `:flush`, operand and result separately |
     | `transport` | Bits round-trip: `-0f0`, a subnormal, NaN |
     | `int64` | Whether 64-bit integers run |
     | `tables` | A `const` tuple lookup |

  4. Tests: on the CPU back end in the main suite; on CUDA in
     `test/gpu32/`.
- **Commits:** `add`.
- **Done when:** it reports the RTX 5090 as gradual with every field
  true, and the CPU back end likewise.

### [N-08] Survey file, P-F32 harness, tripwire

- **Needs:** N-07.
- **Do:**
  - `test/gpu32/Project.toml`: CUDA, GPUCompiler, LLVM.
  - `test/gpu32/status.txt`: one line per public method of `Double32`,
    one of *native*, *uses Float64*, *does not compile*, produced by
    compiling each for the device and searching the IR for `double`. A
    line may only move toward *native*. First content: the table of
    `apothic_gpu32.md` §1.1, updated for what Stage 1 changed
    (`round`, `trunc(Int32, x)` are now candidates for *native*).
  - `test/tripwire.jl`, in the main suite: the scratch tripwire. Asserts
    that no `Double32` or `Double16` corpus subject multiplies, adds,
    subtracts, or divides by a wider float.
- **Commits:** `add`.
- **Done when:** the file is reproduced by its test and the tripwire is
  empty.

### [N-09] Word suite for the total operations

- **Needs:** nothing.
- **Do:** `test/pair32.jl` and `test/words/pair_cases.jl`, in the shape of
  `test/eft32.jl`:
  - `add_w`, `mul_w`, `div_w`, the rounding functions, on the grid of
    `test/conformance/arith.jl` and on random operands, against exact
    rationals built from the bits of the words;
  - `add_g`, `mul_g`, `div_g` equal to the `_w` forms in every bit;
  - the same cases in a child process with subnormals flushed, the lower
    end of the full-precision range moved to `floatmin * 2^(2p)`.
- **Expect:** the flushed run to fail for `div_w` near the lift
  threshold, which is set for gradual underflow. That failure is the
  specification of the device parameter (`_small`, `_lift` for a flushing
  device); record it, key it, and leave the fix to N-23.
- **Commits:** `add`.
- **Done when:** the gradual run passes; the flushed run passes or its
  failures are keyed with the reason.

### [N-44] Exact `mod` and `rem`

Ruled 2026-11-27: exact, not a stated limit. Ledger row N11 of
apothecary §12.

- **Ruling, 2026-12-02:** Preserve native compilation. The fixed-width
  lattice division for Double32 and Double16 and the host integer paths
  for Double64 implement this requirement. The proposed trial quotient
  and three-word product are superseded by exact integer division.
- **Needs:** N-09 (the exact oracle and the pair cases it builds).
- **Defect:** `mod` and `rem` are `x - fld(x, y) * y` and
  `x - div(x, y) * y`. Where `x / y` rounds to an integer the quotient is
  off by one and the result by one multiple of `y`: 95 of 20,000 ordinary
  operands for `Double64`, outside `[0, y)`.
- **Contract:** `rem(x, y)` is the pair nearest the exact
  `x - y * trunc(x / y)`, with the sign of `x` and magnitude below `|y|`.
  `mod(x, y)` is the pair nearest the exact `x - y * floor(x / y)`, zero
  or with the sign of `y`, magnitude below `|y|`. `div`, `fld`, `cld`,
  `divrem`, `fldmod` are the exact integer quotients as pairs, or the
  nearest pair where the quotient exceeds `2^2p`. Special values use
  Julia 1.13's `Float64` behavior on all supported versions.
- **Do:**
  1. **Test first.** `arith/mod and rem are exact/*`, `arith/div, fld,
     cld are exact/*` in `test/conformance/arith.jl`, against exact
     rationals: random operands, exact multiples, operands one unit
     either side of a multiple, quotients beyond `2^p` and beyond `2^2p`,
     a divisor near `floatmin`, signs in all four combinations, zeros.
     Key what fails.
  2. **Quotient with a remainder, on words.** In `arith/totals.jl`:
     - `q = trunc_w(div_g(x, y))`: an integer-valued pair, right or off
       by one;
     - `r = x - q*y` formed without rounding: `q*y` as a three-word
       product (the triple arithmetic of `constants/triple.jl`), then the
       exact difference, compressed to a pair;
     - one correction: if `r` has the wrong sign or `|r| >= |y|`, add or
       subtract `y` once and adjust `q` by one. Assert in the tests that
       one correction always suffices for `|q| < 2^2p`.
  3. **Large quotients.** For `|x / y| >= 2^2p` the quotient is not an
     integer the pair can hold exactly. On the host take the exact route
     through `Base.decompose` and `BigInt` (it allocates; state the cost
     in the docstring). The device form is a ruling for N-23, not for
     this task.
  4. `rem`, `mod`, `div`, `fld`, `cld`, `divrem`, `fldmod`, and the forms
     with a machine word, all on the one function. `rem2pi` and `mod2pi`
     are not these and are untouched.
- **Corpus:** `mod`, `rem` and their mixed forms, where the old result
  was off by a multiple of `y` or differed in the last bit.
- **Benchmark:** `mod(x, y)` is 12 ns now; state the new cost.
- **NEWS:** "`mod` and `rem` are exact: the result is always the
  remainder of the true quotient. `mod(x, y)` was outside `[0, y)` on
  about one operand in 200."
- **Done when:** the properties hold for the three types.

### [N-10] Corpus audit

- **Needs:** N-01 to N-09, N-44.
- **Do:** `julia test/golden/diff.jl rev:release-1.13 path:.` with a high
  limit; classify every differing input. The classes this session
  produced, to check the total against:

  | Class | From |
  |:--|:--|
  | Comparison results at NaN, zeros, infinities | step 4 |
  | `fromint`; `-0.0` through widening; normalized narrow results; `+0` low words | step 2 |
  | Fifty `Double32` subjects in the last bit | step 3 |
  | `floor`, `ceil`, `trunc`, `round`, `mod`, `rem` | step 8 |
  | Signs of zero, non-finite forms, NaN to a value, class corrections, lifted division | M4a and the word operators |
  | `BigFloat` at `-0.0` | the `BigFloat` fix |
  | `acoth` for `Double64` in the last bit | word-over-pair division |

- **Done when:** every differing input falls in a listed class, and the
  list with counts is in `checkpoint.md`.

### [N-11] Benchmark audit

- **Needs:** N-10.
- **Do:**
  1. `julia benchmark/compare.jl rev:release-1.13 path:.`; list every
     ratio above 1.2 beside the correction that costs it.
  2. Examine the unexplained ones: `Double32` `A * v` (1.27), `lu` (1.19),
     `A \ v` (1.18) at size 16. First suspect: division, now 38% slower
     as a single operation; second: `x * Float64` through promotion in
     LinearAlgebra's generic kernels.
  3. `floor` over an array is 1.9 times slower because the guarded form
     does not vectorize. Try the select form for the broadcast case only
     if a benchmark of real use asks for it.
- **Done when:** each slower subject has a stated cause in the upgrade
  guide or a fix.

### [N-12] Gate 1

- **Needs:** N-01 to N-11.
- **Check:** no key in `broken.txt` (true now); Aqua without exclusions;
  word suites in both underflow modes; `status.txt` enforced; corpus
  audit done.
- **Do:** tag `2.0.0-alpha.1`; update the stacked pull request.

---

## Gate 2 — text

Design: `apoth_completing.md` §6. No doctest is written before this gate.

### [N-13] Shortest round-trip digits (S16)

- **Do:** `io/digits.jl`: `_shortest(x)` returns digits and an exponent
  such that the text parses back to `x`, by increasing the digit count
  from 17 (`Double64`) until `parse` returns the same words. Promise
  round trip and a length bound, not minimality.
- **Test first:** P-TXT, `parse(T, string(x)) === x`, on the conformance
  values, remote low words, subnormals, both zeros.
- **Done when:** P-TXT holds for the three types.

### [N-14] `string` and `print` (S17)

- **Needs:** N-13.
- **Do:** `io/string.jl` formats what `_shortest` returns. `Double32`
  stops printing 35 digits.
- **Corpus:** every text subject changes; predicted.

### [N-15] `show` (S18)

- **Needs:** N-14.
- **Do:** `repr` of a scalar is `df64"…"` (D4); bare digits inside a
  typed container (`:typeinfo`); compact form is six significant digits
  of the value (D5).

### [N-16] `Printf` (S19)

- **Needs:** N-14.
- **Do:** `Printf.tofloat` so that `@sprintf("%.30f", x)` prints the
  pair's digits, not a `Float64`'s.

### [N-17] `showtyped`; Gate 2 (S20)

- **Needs:** N-15, N-16.
- **Do:** `showtyped`, `stringtyped`; regenerate every doctest once;
  tag `2.0.0-alpha.2`.

---

## Gate 3 — contract

### [N-18] Route records (S21)

- **Needs:** N-17.
- **Do:** `routes/types.jl`, `evaluate.jl`, `guarantee.jl` as
  `apothic.md` §4.4; `test/routes.jl` with the six properties on a toy
  chain; discovery of subjects by `methods(routes)`, with a registry
  tuple as the fallback.
- **Done when:** a three-route toy chain inlines with no allocation.

### [N-19] Contraction-closed cores (M4b)

- **Needs:** N-18.
- **Do:**
  1. P-CONTRACT first: no `fmul` whose only use is an `fadd` or `fsub`
     in a kernel's optimized IR, present offenders listed.
  2. Drop the `_` suffix from the cores (`move`).
  3. Rewrite, one kernel per pull request: `mul_dddd_dd` first
     (`fma(xl, yh, xh*yl)` for the cross terms), then `unsafe_inv_dd_dd_`,
     `cube`, `_horner_step_dd`, `hypot`.
- **Remember:** every batch kernel that mirrors a scalar expression is a
  second copy (`test/unit/simd_elementary.jl` compares bit for bit).
- **Corpus:** last bit, all three types, one cause per diff.
- **Done when:** P-CONTRACT is empty and host words equal device words on
  CUDA for arithmetic.

### [N-20] The rest of arithmetic, total (M5b)

- **Needs:** N-19.
- **Do:** grid properties first, as `test/conformance/arith.jl`, for
  `sqrt`, `inv`, `square`, `cube`, `cbrt`, `hypot`, `fma`, `ldexp`,
  `frexp`, integer `^`. Then each as a total word function in
  `arith/totals.jl` with a guarded form. `cbrt` loses its `Float64`
  constant. `inv` is `div_g` with numerator one unless a benchmark keeps
  the reciprocal kernel.
- **Done when:** the grid properties hold; no result of these stores its
  high word in the low word of a non-finite value.

### [N-21] Arithmetic audit (S22)

- **Needs:** N-20.
- **Do:** each kernel beside the algorithm of Joldes, Muller, Popescu it
  claims; a docstring with citation, bound, preconditions; tier
  `bounded` where it matches, `sampled` where it differs; dead code out.
  Close the `5u²` *confirm* item.

### [N-22] `floatmin_full` (S23)

- **Needs:** N-18.
- **Do:** `core/reflection.jl`: `floatmin_full(T)` and
  `floatmin_full(T, :flush)`; move `precision` and the like there.

### [N-23] `GPUDouble32` (M6)

- **Needs:** N-20, N-08.
- **Do:**
  - `core/gpudouble32.jl`: the sealed struct, `unsafe_gpudouble`,
    `words`, `pack`; construction, conversion to and from `Double32`,
    comparison (the branch-free forms), promotion closed to `Float32`,
    `Bool`, fixed-width integers; reflection.
  - Arithmetic methods, one line each, on the `_w` forms; device
    thresholds for `_small` and `_lift` chosen by the underflow mode
    (N-09's keyed failures).
  - Integer conversion from the words, saturating, no exception.
  - `@gpu32_str`, exported (D31); text through `Double32`'s.
  - `test/conformance/carriers.jl`: equal words from both carriers.
- **Done when:** P-F32 for every arithmetic method; device broadcast and
  a typed reduction run; criterion 9 (f) holds.

### [N-24] Constants, search, certificates (M7)

- **Needs:** nothing; can start any time.
- **Do:** `gen/constants32.jl` writes `constants/generated32.jl` as bit
  patterns, with a regeneration test. In the generator, as assertions:
  the worst-case search for the Cody–Waite band (continued fractions of
  `π/2` over the 48-bit lattice), the quadrant certificate and the class
  certificate of the 576-bit table.
- **Done when:** regeneration is byte-identical and the band limit, word
  count, and table length are fixed numbers.

### [N-25] Families as routes; `exp` and `log` on words (S24, M8)

- **Needs:** N-18, N-23, N-24.
- **Do:** one pull request per family: `exp`, `log`, `pow`, `hyperbolic`,
  `trig`, `arctrig`, `archyperbolic`, `double32` and `widened`,
  `complex`. For `exp` and `log`, also the word kernels for
  `GPUDouble32`: no MPFR reachable; `log2` near 1 through the `log1p`
  evaluator (it measures 1.97 units today).
- **Write first:** `test/gpu32/specials.toml`, the special-value table.
- **Done when:** no entry point holds a range literal; every route within
  2.225 units under both underflow modes.

### [N-45] `acoth` held to its bound

Ruled 2026-11-27: `acoth` is supported as every other elementary
function is, with a route, a bound, and a test that holds it.

- **Needs:** the `archyperbolic` sub-step of N-25.
- **State:** `acoth(x) = log1p(2 / (x - 1)) / 2`. The 2026-12-02 sweep
  observed a maximum of 2.220671 units of `2^-104` on Double64 in both
  underflow modes, against a ceiling of 2.225. The structured inputs
  `1 + 2^-k` for `1023 <= k <= 1074` overflow the intermediate
  quotient in gradual Double64 arithmetic. Their exact results are
  finite. Double32 and Double16 compute the function in Double64.
- **Do:**
  1. Measure at 10⁶ points per band (`x` near 1, moderate, large), and
     each stage against `BigFloat`: the difference `x - 1`, the quotient,
     `log1p`, the halving. The quotient measured 0.29 units alone, so
     the loss is in `log1p` or in how the errors add.
  2. If `log1p` is the cause, the remedy belongs to `log1p` and helps
     `atanh`, `asinh`, `acosh` with it. If the composition is the cause,
     carry the quotient's remainder into `log1p` as a third word, or use
     `atanh(1 / x)` where `x` is large.
  3. Declare the routes with the bound that is met, add the structured
     points (`x = 1 + 2^-k`, both sides of each route boundary), and
     bring the batch kernel `_batch_acoth` with it: it mirrors the
     scalar expression and must return the scalar's bits.
- **Done when:** the route's bound is at most 2.225 units and the report
  shows the sampled maximum under it with margin, for the three types.

### [N-26] Batch kernels as routes (S25, M13)

- **Needs:** N-25.
- **Do:** `routes(f, T, Batch())`; `Double32`'s `Float64` route declared
  with `identical = false`. Corpus unchanged.

### [N-27] `public` (S26)

- **Needs:** N-26. The list of apothecary §9, second row.

### [N-28] First Float32 device probe

- **Needs:** N-07 and the hardware. **Nothing else: do it as soon as a
  device is at hand**, even before Gate 1.
- **Do:** run `devicecheck` and commit the report under
  `docs/reports/device/`. On 2026-12-02 the maintainer accepted the RTX
  5090 for Gate 3 when the captured device code uses Float32 throughout.
- **If it departs from the model** (fuses, flushes, a `sqrt` that is not
  correctly rounded): the cores and the floor change, and N-19, N-20,
  N-23 absorb it. That is why this sits in Gate 3 and not at the release
  candidate.

### [N-29] Docstrings; Gate 3 (S27)

- **Needs:** N-21 to N-28.
- **Do:** a docstring with a doctest for every exported and public name;
  rule on the doubtful exports by searching dependents; tag
  `2.0.0-beta.1`.

---

## Gate 4 — structure

### [N-30] Gate harness (S28)

- **Do:** `test/gate.jl`: R3's four conditions, both input classes,
  endpoint-biased sampling, timing against the `Float128` route.

### [N-31] `sinpi`, `cospi` (S29)

- **Needs:** N-30. Exact reduction (`apothic.md` §4.6); unconditional.
  The unit test that allows `1e-30` at integers (`test/unit/functions.jl`)
  then goes back to exact zeros.

### [N-32] Gated `Float128` replacements (S30–34)

- **Needs:** N-30. `sinh`/`cosh` top band; `asin`, `acos`; two-argument
  `atan`; large-argument `sin`, `cos`; complex `sqrt`; `tan` on a wide
  argument. Each passes the gate or stays on `Float128`, labelled.

### [N-33] Trigonometric functions on words (M9)

- **Needs:** N-24, N-25, N-30.
- **Do:** a `BigFloat` reducer in the tests first; then the Cody–Waite
  band and the Payne–Hanek reducer to the sizes N-24 fixed; then `sin`,
  `cos`, `sincos`, `tan`.
- **Done when:** quadrant and remainder each agree with the reference on
  the worst cases and 10⁶ points per band.

### [N-34] Remaining families on words (M11)

- **Needs:** N-31, N-33. One pull request each: π forms; inverse
  trigonometric (`asin` as `atan(y, sqrt((1 − y)(1 + y)))`); hyperbolic
  through `expm1`; inverse hyperbolic through `log1p`; reciprocal forms.

### [N-35] Real powers on words (M12)

- **Needs:** N-25, N-34.
- **Do:** derive the bound first and write it into the route; then the
  three-word `log2`, the product, `exp2`.
- **If the proved bound exceeds 2.225 near the range limits:** that needs
  the maintainer's acceptance, not a narrower test.

### [N-36] Extensions (S35)

- **Needs:** N-29. Schur-based linear algebra and special functions to
  extensions, with error hints.

### [N-37] Quadmath extension (S36)

- **Needs:** N-31, N-32. Only if no core route still calls `Float128`.

### [N-38] Precompile workloads (S37)

- **Needs:** N-36.

### [N-39] Exports and deprecations (S38)

- **Needs:** N-29, N-36. `deprecated.jl`; `normalize` gets its
  `depwarn` here.

### [N-40] Transparent broadcast; Gate 4 (S39)

- **Needs:** N-26, N-33 to N-39.
- **Check for the gate:** release criteria 5, 6, 7; criterion 9 (a) to
  (c) for every family; the four gating performance floors of
  `gpu32_meld.md` §5.2 on CUDA. Tag `2.0.0-beta.2`.

---

## Release candidate

### [N-41] Device qualification without using `Float64` (M10)

- **Needs:** N-40 and the hardware.
- **Do:** on the candidate commit, verify P-F32 on the device code and
  run `devicecheck`, P-DEVICE, the accuracy suite, and the performance
  measurements. Commit the record under `docs/reports/device/`.
  A device with `Float64` support is eligible when the qualification
  device code meets P-F32.

### [N-42] Device manual page (M14)

- **Needs:** N-41. The carrier, typed upload, the literal rule, `sinpi`
  for angles in turns, the floor per underflow mode, the generated
  support table.

### [N-43] Release candidate (S40)

- **Needs:** N-41, N-42. Upgrade guide from `NEWS.md`; dependents tested;
  every *confirm* item closed; rulings checked against behaviour; the
  scaffolding documents, this one among them, leave `docs/`.
- **Status:** [Release-readiness audit](../docs/reports/release-readiness.md).
  The guides passed Documenter and the planning move is complete.
