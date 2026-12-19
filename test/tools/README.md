# Tools for working on the package

Not part of the test suite: `runtests.jl` includes none of these. They
are what a step of the 2.0 work is checked with, between full runs of
the suite.

All take an environment that has this checkout of DoubleFloats and its
test dependencies. Make one once:

    julia test/tools/setup.jl /path/to/env

and pass it as `--project`. The repository's own root environment cannot
be used while its ignored `Manifest.toml` is stale.

| Script | Does | Time |
|:--|:--|:--|
| `setup.jl ENV` | Creates `ENV` with this checkout developed and the test dependencies added | a minute, once |
| `suite.jl` | `Pkg.test`; exits with the suite's status, so a chain of commands stops on failure | 80 s |
| `conformance.jl` | The conformance suite alone; prints each property that fails, and each listed in `broken.txt` that now holds | 17 s |
| `corpusdiff.jl` | Generates the golden corpus to a temporary file and lists the subjects that differ from the committed one, by type. `--write` then replaces the committed corpus | 15 s |
| `classify.jl FILE` | Reads the output of `test/golden/diff.jl` and counts the differing inputs by kind: sign of zero, stored form of a non-finite value, NaN to a value, class change, finite value | |
| `qualify32.jl F LO HI` | For `F(x::Double32)` with the high word in a range: the share of arguments exact in a `Float64`, the error of the present route and of the `Float64` route against `BigFloat`, and any result the route must not produce. `--report` does this for every adopted range and writes `docs/reports/double32-float64.md` | 2 s; 40 s |
| `tripwire.jl` | Finds where a `Double32` or `Double16` meets a wider machine float in arithmetic, by defining methods that record the calling line and running the corpus | 30 s |

To see the inputs behind a corpus difference:

    git worktree add --detach /tmp/old HEAD
    julia test/golden/diff.jl path:/tmp/old path:. 3000 > /tmp/diff.out
    julia test/tools/classify.jl /tmp/diff.out

A lesson these carry: a script that reports a suite must return the
suite's status. The first form of `suite` printed the result and
returned success, and a commit was made on a failing run.
