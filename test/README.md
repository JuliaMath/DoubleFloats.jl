# Testing DoubleFloats

Run the whole suite from the repository root:

    julia --project=. -e 'using Pkg; Pkg.test()'

`runtests.jl` is the list of what runs, in order. `CONTRIBUTING.md` has
a table of the suites and what each asserts. Coverage is reported at
<https://codecov.io/gh/JuliaMath/DoubleFloats.jl>.

## Layout

| Path | Holds |
|:--|:--|
| `runtests.jl` | The include list for the suite |
| `golden.jl`, `golden/` | The golden corpus: subjects and inputs (`subjects.jl`), recorded checksums (`corpus.toml`), and scripts to regenerate it (`generate.jl`) and to list differing inputs (`diff.jl`) |
| `layering.jl`, `layering_allowed.txt` | The source layering lint and its list of permitted exceptions |
| `quality.jl` | Aqua, JET, and import checks |
| `conformance.jl`, `conformance/` | Property tests by topic; `broken.txt` lists the properties known to fail |
| `routes.jl` | Route records and their guarantees |
| `contraction.jl` | Checks of compiled kernels for contractible products |
| `generated32.jl` | The generator of the `Float32` constants |
| `eft32.jl`, `pair32.jl`, `words/` | Word-level suites, run with subnormals kept and, in a child process, flushed |
| `devicecheck.jl` | The device checks on the CPU backend |
| `tripwire.jl` | Runs `tools/tripwire.jl --check` |
| `unit/` | Behaviour tests, one file per topic |
| `gpu32/` | `GPUDouble32` tests and the device survey; see `gpu32/README.md`. `runtests.jl` includes the complex `atan` and power files; the rest needs a device |
| `cuda5/` | Environment for the Julia 1.10 job with CUDA.jl 5 |
| `diagnostics/` | Scripts for investigation, not included by `runtests.jl` |
| `support/` | Shared helpers: constants, the `BigFloat` reference (`exactbig`, `relerr`), the suite's own random generator (`SplitMix64`), the child-process runner for flushed subnormals, and a self-test of these |
| `tools/` | Scripts for working between full runs; see `tools/README.md` |

## Adding a test

Put a behaviour test in the `unit/` file of its topic and a property
that should hold for every type in `conformance/`. A change that alters
a result regenerates the corpus entries it means to alter, in the same
commit, as `CONTRIBUTING.md` describes.
