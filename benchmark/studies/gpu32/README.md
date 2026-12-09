# GPU32 study scripts

The prototypes behind `planning/gpu32_meld.md`. They are measurements, not
package code or tests: nothing here is loaded by the package or by CI.

| File | What it does | Needs |
|:--|:--|:--|
| `words.jl` | The word functions under study: error-free transformations, cores, total `+ * /`, rounding on the exact pair. `add_w2` and `mul_w` are the forms the document adopts; `add_w` and `mul_w2` are the variants it rejected and are kept for comparison | Nothing |
| `check_cpu.jl` | Totals against `BigFloat` in ten exponent settings, 507 special pairs, rounding, and the effect of flushing subnormals (`set_zero_subnormals`) | Julia only |
| `check_device.jl` | Guarded against select-only schedules, bit for bit; host words against device words; throughput on the device and on one CPU thread | CUDA.jl and an NVIDIA GPU |
| `carrier_overhead.jl` | A struct carrier against the same word functions on tuples | CUDA.jl and an NVIDIA GPU |

Run each from this directory with an environment that has what the last
column names, for example:

    julia --project=<env with CUDA> -O2 check_device.jl

Results recorded on 2026-11-27 (Julia 1.13.3, CUDA.jl 6.5.1, RTX 5090,
i9-14900K) are in `planning/gpu32_meld.md` §5.1 and §9. When step M4a lands,
`words.jl` is superseded by `src/arith/totals.jl` and these checks by
`test/pair32.jl`; the throughput scripts stay.
