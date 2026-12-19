# Resume point: implementing `docs/reassessed.md`

Written 2026-12-09, updated 2026-12-19. It says where the
implementation of `docs/reassessed.md` stands and what to do next. The
working tree is clean. Rulings D1 to D9 of
that plan are in force. Nothing has been pushed.

## Branches

| Branch | Head | Holds |
|:--|:--|:--|
| `reassess-2.0.1` | `c776cfec` | Phases 0, 2a, 1, 2, 3, 5 |
| `reassess-2.1.0` | this commit | The above, then phases 4, 6, 7 and part of 8 (checked out) |

`reassess-2.1.0` is `reassess-2.0.1` plus its own commits, among them a
`checkpoint` commit and its revert, which cancel. A fix made
on `reassess-2.0.1` is brought over by rebasing `reassess-2.1.0` on it.

## Done and committed

### For 2.0.1

Phases 0, 2a, 1, 2, 3, and of phase 5 the steps 5.1, 5.2, 5.3 and
`NEWS.md`. The full suite passed on Julia 1.12.7 and 1.13.3 at
`ce97ec49`. On 1.10.14 one test failed, the imports check, on
`Base.TTY`; `c776cfec` fixes it and **the suite has not been run on
1.10 since**.

### For 2.1.0

| Step | Commit | Result |
|:--|:--|:--|
| 4.4 `coth` | `b83b9c3b` | Adopted. Batch `coth` moved with it |
| 6.2 stepping | `57c9f3a9` | Symmetry adopted. `prevfloat(nextfloat(x)) === x` does not hold in the present design and is not adopted |
| 6.3 device rules, queries | `9308261c` | Adopted |
| 4.1 one mechanism | `d2168de2` | Identical results |
| 4.2 tool | `e0aeaa09` | `test/tools/qualify32.jl`, report `docs/reports/double32-float64.md` |
| 4.3 ranges | `318b2b1e` to `5bbe42cb`, doc `ec8d9fb8` | 26 functions, 36 ranges, largest error 0.140 unit |
| 6.1 native `sin`, `cos`, `acos` | `021d9fec` | Not adopted: kernels measure 0.80 to 0.89 unit. `docs/reports/native-trig.md` |
| 7.1 device route helper | `f7567174` | Records and results identical |
| 7.5 comment | `ba6a8e40` | |
| 7.2 device `^` | `a77136cb` | Taper adopted, bit-identical, 3.17 to 1.94 μs. Shorter product **not** adopted (see decisions) |
| 7.3 device `sin`, `cos` | `fa044f50` | Bit-identical, 34.6 to 23.8 ns |
| 7.4 device `sinh`, `cosh`, `tanh` | `97d54f11` | Bit-identical, about 80 to 47 ns. Inverse circular kernels not attempted |

## Phase 8 and step 7.6, committed

Tested at `a9b32c15` on the default Julia: full suite, conformance
(109,361), corpus unchanged, no ambiguity. The suite cannot run under
`--depwarn=error`, since it tests the deprecated macros; the log of a
plain run shows the new warnings only from `test/unit/deprecated.jl`.

| Step | Commit | Result |
|:--|:--|:--|
| 8.1, 8.2 | `8a1dcc5d` | `FloatWithFMA` is `IEEEFloat`; dead code out of `errorfree.jl` |
| 8.3 `floatmax` | `8c896868` | `===` the three former literal pairs |
| 8.3 tuple accessors | `3f1bfdd1` | |
| 8.3 `muladd` | `2d6716af` | |
| 8.5 deprecations | `5b843c62` | Tuple-word arithmetic; array with undotted scalar |
| matrix square check | `3253a499` | `sqrt`, `log` throw `DimensionMismatch`; in `NEWS.md`, tested |
| 7.6 | `a9b32c15` | Script and report. Not adopted: `@simd` form 2 of 104 slower, hybrid 0 slower but 7 of 26 faster. Item 2.21 dropped. The machine was not idle; rerun before relying on a ratio near 1.05. The benchmarks are not in `benchmark/benchmarks.jl` |
| reports | this commit | `docs/reports/accuracy_report.md` regenerated at `3253a499`; it predated the `Double32` ranges |

## Not started

- 8.3, the rest: two constructors in `core/type.jl` that restate Base;
  `_round_to` and `_narrow_pair_fast` through `_rounds_alone`; `mul323`
  from `mul322`; helpers for `up` and `rneg` in `contract/divrem.jl`;
  restated `convert` methods in `contract/convert.jl` and
  `core/gpudouble32.jl`.
- 8.4 signatures.
- 8.5, the rest: docstrings for the seven deprecated exports without
  one; the SpecialFunctions extension methods as a loop; the shared
  part of the two `eigen` bodies.
- 5.4 document structure, for 2.0.1.
- Full suite on Julia 1.10, 1.12, 1.13 at the final head of each branch.
- `benchmark/compare.jl` against a worktree of `v2.0.0` (gate G5).
- `Project.toml` and `CITATION.cff` versions; corpus header.
- The status paragraph of phase 5 in `docs/reassessed.md` is stale.

## Decisions waiting for the maintainer

1. **Device `^`, shorter three-word product.** 0.55 μs against 1.94.
   Passes all 241 checks of `test/gpu32/power.jl` in both underflow
   modes with the same largest errors, and meets the `512u³` bound.
   But 30 of 562,944 host results differ in the last place of the low
   word, so it is a change of results. Kernel and numbers are in
   `docs/reports/device-power.md`. My recommendation: adopt it as a
   `fix`, after a device run.
2. **Device qualification (D7).** `test/gpu32/runtests.jl` on the device
   for commits `f7567174`, `a77136cb`, `fa044f50`, `97d54f11`, then
   `test/gpu32/status.txt` and
   `docs/reports/device/qualification.toml`.
3. **Open items the work found.** `acot` and `acoth` for
   `Complex{Double16}` measure 2.546 and 3.497 unit against a declared
   2.225 (`docs/reports/routes.md`). `Double32` powers with a
   `Double32` exponent measure 6.2 unit on 200,000 arguments, before
   and after this work. `ellipk` for `Double32`
   measures 3.0 unit on 100,000 arguments of `(0, 1)`, before and after
   this work; the 250 samples of the accuracy report show 1.17.

## Deviations from the plan already made

- Commits are per sequence, not per step, in phases 1 to 3.
- 1A.6 skipped. The add-then-drop test of 2.1 skipped; equality was
  checked in the session.
- 4.3: the `Double32` batch word kernels keep their narrow ranges and
  are not asserted equal to the scalar call there; equality is asserted
  outside those ranges. `acsch` and `acoth` are left out with `asec`
  and `asech`.
- 6.3: `threaded = true` throws only when a call can never run in
  parallel, not for a short vector or one thread.
- 7.6: benchmarks are in a study script, not yet in the suite.

## Tools

The scratch directory of the session is temporary and may be gone.
Make an environment once, then:

    julia test/tools/setup.jl ENV
    julia --project=ENV test/tools/suite.jl          # full suite, about 6 minutes
    julia --project=ENV test/tools/conformance.jl
    julia --project=ENV test/tools/corpusdiff.jl     # add --write to accept
    julia --project=ENV test/tools/qualify32.jl --report
    julia --project=ENV test/gpu32/power.jl 100000   # host run of a device test

`julia +1.10` and `julia +release` select the other two versions.
Commit kinds are `move`, `fix`, `add`, `drop`, `config`, `doc`.
