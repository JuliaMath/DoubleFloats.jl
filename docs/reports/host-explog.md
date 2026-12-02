# Host exponential and logarithmic routes

These routes describe the host implementations of `exp`, `exp2`,
`exp10`, `expm1`, `log`, `log2`, `log10` and `log1p`.
The Float32-only carrier has its own [report](native-explog.md).

| Type and operation | Admission and kernel |
|:--|:--|
| Double64 `exp`, `exp2` | Nonzero inputs whose heads lie in the fine table band use the fine kernel. Remaining inputs use the scaled or clamped result. The clamp refines with MPFR if the two interval endpoints round to different words. |
| Double64 `exp10` | Split conversion to base two and the scaled or clamped kernel, with the same MPFR refinement. |
| Double64 `log`, `log2` | The fine table and near-one evaluator cover heads from `2^-500` to `2^500`. The fallback scales the input and evaluates the table or handles a special value. |
| Double64 `log10` | Scale the base-two result by a split constant, with the kernel's domain and special-value handling. |
| Double64 `expm1` | The linear term for heads of magnitude at most `2^-104`, the offset kernel through magnitude 1, then subtraction from the exponential. NaN passes through the first route. |
| Double64 `log1p` | Nonzero heads of magnitude at most 1/8 use the near-zero evaluator. Otherwise shift the input and take the logarithm or return the input for zero and NaN. |
| Double32 `exp`, `exp2`, `expm1`, `log`, `log2`, `log1p` | Float64 is allowed when the head and tail meet the function's existing band and their sum in Float64 recovers the tail exactly. The fallback widens to Double64, except `exp2` uses Float32 and `exp` keeps its Float32 lower edge. |
| Double32 `exp10`, `log10` | The Float32 kernel and the Double64 widened route respectively. |
| Double16 | Evaluate in Double64 and narrow once. |

The route tests use exact BigFloat inputs. They sample 10,000 pairs per
operation and width, primarily heads of magnitude 0.5 to 2, with
positive logarithm samples. Separate points exercise the small-input
and scaled routes and a sparse Double32 tail. The 2.2 working-unit
ceiling is sampled evidence on those fixtures. Each route's predicate
describes admission and its measured interval describes the fixture.
The forward metric uses the full-precision floor for small results.

The focused route run passed in gradual mode on Julia 1.12.0 and
1.13.3, and in flushed mode on Julia 1.13.3. The 40 exponential and
logarithmic corpus subjects retained their recorded words. In Julia
1.13.3, a 256-input sweep of each changed method took 0.81 to 1.03 times
its previous median time, with zero allocations in each sweep.
