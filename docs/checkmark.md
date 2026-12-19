# Resume point: implementing `docs/reassessed.md`

Written 2026-12-09, updated 2026-12-19. It says where the
implementation of `docs/reassessed.md` stands and what to do next. The
working tree is clean. Rulings D1 to D9 of
that plan are in force. Nothing has been pushed.

## Branches

| Branch | Head | Holds |
|:--|:--|:--|
| `reassess-2.0.1` | `3baab542` | Phases 0, 2a, 1, 2, 3, 5; version 2.0.1 |
| `reassess-2.1.0` | this commit | The above, then phases 4, 6, 7, 8; version 2.1.0 (checked out) |

`reassess-2.1.0` is `reassess-2.0.1` plus its own commits. A fix made
on `reassess-2.0.1` is brought over by rebasing `reassess-2.1.0` on it;
that was done twice on 2026-12-19, so the commit names here are those
after the rebase. `backup-2.1.0-prerebase` and `backup-2.1.0-prerebase2`
hold the heads before each rebase and can be deleted. `docs-5.4` is
merged into `reassess-2.0.1`.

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
| 4.4 `coth` | `1d83ecc2` | Adopted. Batch `coth` moved with it |
| 6.2 stepping | `52c79b38` | Symmetry adopted. `prevfloat(nextfloat(x)) === x` does not hold in the present design and is not adopted |
| 6.3 device rules, queries | `7b32191d` | Adopted |
| 4.1 one mechanism | `beafd5bb` | Identical results |
| 4.2 tool | `642da610` | `test/tools/qualify32.jl`, report `docs/reports/double32-float64.md` |
| 4.3 ranges | `fdc28a42` to `c402a512`, doc `9844cfc5` | 26 functions, 36 ranges, largest error 0.140 unit |
| 6.1 native `sin`, `cos`, `acos` | `c0e0d2fa` | Not adopted: kernels measure 0.80 to 0.89 unit. `docs/reports/native-trig.md` |
| 7.1 device route helper | `63549432` | Records and results identical |
| 7.5 comment | `a9b01824` | |
| 7.2 device `^` | `bfa310ed` | Taper adopted, bit-identical, 3.17 to 1.94 μs. Shorter product **not** adopted (see decisions) |
| 7.3 device `sin`, `cos` | `823410a8` | Bit-identical, 34.6 to 23.8 ns |
| 7.4 device `sinh`, `cosh`, `tanh` | `aa40cd62` | Bit-identical, about 80 to 47 ns. Inverse circular kernels not attempted |

## Phase 8 and step 7.6, committed

Tested at `178290a5` on the default Julia: full suite, conformance
(109,361), corpus unchanged, no ambiguity. The suite cannot run under
`--depwarn=error`, since it tests the deprecated macros; the log of a
plain run shows the new warnings only from `test/unit/deprecated.jl`.

| Step | Commit | Result |
|:--|:--|:--|
| 8.1, 8.2 | `c878e373` | `FloatWithFMA` is `IEEEFloat`; dead code out of `errorfree.jl` |
| 8.3 `floatmax` | `050257a7` | `===` the three former literal pairs |
| 8.3 tuple accessors | `f94ccb98` | |
| 8.3 `muladd` | `a4901c85` | |
| 8.5 deprecations | `b8a765ed` | Tuple-word arithmetic; array with undotted scalar |
| matrix square check | `383ae09c` | `sqrt`, `log` throw `DimensionMismatch`; in `NEWS.md`, tested |
| 7.6 | `178290a5` | Script and report. Not adopted: `@simd` form 2 of 104 slower, hybrid 0 slower but 7 of 26 faster. Item 2.21 dropped. The machine was not idle; rerun before relying on a ratio near 1.05. The benchmarks are not in `benchmark/benchmarks.jl` |
| reports | this commit | `docs/reports/accuracy_report.md` regenerated at `383ae09c`; it predated the `Double32` ranges |

## Finished on 2026-12-19

All on Julia 1.12.7 only, by instruction. The full suite passes at both
heads, and the manual builds with its doctests at the head of
`reassess-2.1.0`.

| Step | Commit | Result |
|:--|:--|:--|
| 8.3, the rest | `dc26c652` to `82ea5763` | One commit per file. Times and results identical; every conversion among 13 types and 22 values unchanged |
| 8.4 | `2fa577a7` | Eighteen unused parameters removed. Parameters that force specialization on a function argument are kept |
| 8.5, the rest | `953e430d`, `e0f8e418`, `b7ec5d56` | |
| 5.4 | seven `doc` commits ending at `bee8dead`, on `reassess-2.0.1` | `WhatIsNew.md` and `LowLevelChanges.md` are in `NEWS.md` under 2.0.0; three reviews moved to `docs/archive/` |
| Versions | `b68dc3c4` (2.0.1), `5d281244` (2.1.0) | `Project.toml`, `CITATION.cff`, `NEWS.md` headings; the corpus header names its version. The date in `CITATION.cff` is 2026-12-19: set it to the day of release |
| `ellipk` | `3baab542`, on `reassess-2.0.1` | Found by the accuracy comparison: 3.0 unit for `Double32` since 1C.2. Evaluated in `Double64` and rounded, 0.25 unit |
| Speed against 2.0.0 | this commit | `docs/reports/benchmark-2.0.0.md`: 219 benchmarks, 67 faster, none above 1.2, largest ratio 1.05 |
| Accuracy against 2.0.0 | this commit | `docs/reports/accuracy-2.0.0.md`, by `docs/reports/accuracy-compare.jl`: 105 rows, 95 the same; nine `Double32` rows higher by 0.01 on the `Float64` ranges, `ellipk` lower |

## Not done

- The suite on Julia 1.10 and 1.13 at the final heads (gate G7).
- 5.4: fifteen glossary entries are still unlinked, kept and not
  removed (eleven `glossary-model-*` used only by `docs/multifulcrum.md`;
  `glossary-iqr`, `glossary-percentile`, `glossary-throughput`,
  `glossary-function-notation`). `docs/newfixes.md`,
  `docs/multifulcrum.md`, and `docs/benchtable.md` are not archived:
  each is still cited.
- The 7.6 benchmarks are not in `benchmark/benchmarks.jl`.
- `NEWS.md` gives `coth` as 1.88 to 1.11 units and 73 to 35 ns, the
  figures of the plan; the commit measured 1.68 to 1.07 and 73 to 31.
  One measurement settles which to print.

## Decisions waiting for the maintainer

1. **Device `^`, shorter three-word product.** 0.55 μs against 1.94.
   Passes all 241 checks of `test/gpu32/power.jl` in both underflow
   modes with the same largest errors, and meets the `512u³` bound.
   But 30 of 562,944 host results differ in the last place of the low
   word, so it is a change of results. Kernel and numbers are in
   `docs/reports/device-power.md`. My recommendation: adopt it as a
   `fix`, after a device run.
2. **Device qualification (D7).** `test/gpu32/runtests.jl` on the device
   for commits `63549432`, `bfa310ed`, `823410a8`, `aa40cd62`, and `4866dd9e`
   (device `convert` methods left to Base), then
   `test/gpu32/status.txt` and
   `docs/reports/device/qualification.toml`.
3. **Open items the work found.** `acot` and `acoth` for
   `Complex{Double16}` measure 2.546 and 3.497 unit against a declared
   2.225 (`docs/reports/routes.md`). `Double32` powers with a
   `Double32` exponent measure 6.2 unit on 200,000 arguments, before
   and after this work.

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
