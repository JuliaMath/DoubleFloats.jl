# Resume point: implementing `docs/reassessed.md`

Written 2026-12-09, when the work was paused. It says where the
implementation of `docs/reassessed.md` stands, what is in the working
tree and not yet committed, and what to do next. Rulings D1 to D9 of
that plan are in force. Nothing has been pushed.

## Branches

| Branch | Head | Holds |
|:--|:--|:--|
| `reassess-2.0.1` | `c776cfec` | Phases 0, 2a, 1, 2, 3, 5 |
| `reassess-2.1.0` | `97d54f11` | The above, then phases 4, 6, 7 (checked out) |

`reassess-2.1.0` is `reassess-2.0.1` plus eighteen commits. A fix made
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

## In the working tree, not committed and not tested

These edits were made while a benchmark was running, and no test has
been run on them. Run the checks under "Tools" before committing any.

| Step | Files | Edit |
|:--|:--|:--|
| 8.1 | `src/eft/errorfree.jl`, `src/eft/quotients.jl` | `FloatWithFMA` replaced by `IEEEFloat`; alias deleted |
| 8.2 | `src/eft/errorfree.jl` | Commented-out code at the top deleted; one docstring for `two_hilo_sum` |
| 8.3 | `src/core/specialvalues.jl` | `floatmax` as one generic method. Check `===` against the three former literals |
| 8.3 | `src/core/type.jl` | `HI`, `LO`, `HILO` for `Tuple{T,T}` deleted (the `Tuple{T1,T2}` methods cover them) |
| 8.3 | `src/arith/fma.jl` | Three `muladd` methods from one loop |
| 8.3 | `src/linalg/matfun.jl` | Four `ErrorException("matrix must be square")` replaced by `LinearAlgebra.checksquare`. This changes the exception type to `DimensionMismatch`; add a line to `NEWS.md` if kept |
| 8.5 | `src/arith/operators.jl`, `src/arith/mixed.jl`, `src/deprecated.jl`, `test/unit/deprecated.jl`, `docs/src/upgrade.md`, `NEWS.md` | Arithmetic with a tuple of words, and `Vector` or `Matrix` plus an undotted scalar, moved to `deprecated.jl` with `Base.depwarn`. Check that no code in `src/` or `ext/` calls them: run the suite with `--depwarn=error` |
| 7.6 | `benchmark/studies/admission.jl` (new) | The measurement script. See next section |

Suggested commits: 8.1 with 8.2 (`move`), each 8.3 file (`move`; the
`matfun.jl` one is a `fix`), 8.5 (`fix`), 7.6 (`add`, with its report).

## Step 7.6: measured, not adopted, not committed

`benchmark/studies/admission.jl` finished after the pause and wrote
`docs/reports/batch-admission.md` (untracked). On 104 workloads, with
results identical in all three forms:

| Form | Slower beyond 1.05 | All-admitted workloads faster beyond 1.05 |
|:--|--:|--:|
| `@simd` reduction | 2 of 104 | 16 of 26 |
| hybrid | 0 of 104 | 7 of 26 |

Neither meets the rule of the plan (none slower, every all-admitted
workload faster), so `src/batch/blocks.jl` is unchanged and item 2.21
is dropped. One caution: phase 8 files were being edited while it ran,
so it was not an idle machine; rerun it before relying on a ratio near
1.05:

    julia --project=ENV benchmark/studies/admission.jl

Left to do: commit the script and the report (`add`). The plan also
asks for these benchmarks in `benchmark/benchmarks.jl`; that is not
done.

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
