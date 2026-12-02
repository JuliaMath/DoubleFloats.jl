# Float32 word exponentials and logarithms

The eight `GPUDouble32` methods use generated range cuts and coefficients,
Float32 range reduction and polynomial arithmetic, and word reconstruction.
The logarithms near one use the `log1p` evaluator after subtracting one
from the pair. Subnormal logarithm inputs are decoded from their bits.

Each operation was checked on 10,000 seeded pairs, plus structured low
words and special values. The oracle used exact decoded input words and
256-bit MPFR. Forward error is reported in units of `2^-46` at or above
the relevant full-precision floor. The lattice tolerance applies below it.
All 80,078 checks passed at the 2.225-unit ceiling in each CPU underflow
mode on Julia 1.13.3. The original gradual run also passed Julia 1.12.0.

| Operation | Largest sampled forward error | Float32 broadcast, μs | GPUDouble32 broadcast, μs |
|:--|--:|--:|--:|
| `exp` | 0.767 | 4.26 | 6.62 |
| `exp2` | 0.961 | 4.03 | 4.74 |
| `exp10` | 0.930 | 4.35 | 6.53 |
| `expm1` | 1.092 | 4.00 | 6.66 |
| `log` | 1.188 | 3.84 | 8.35 |
| `log2` | 1.200 | 4.51 | 8.74 |
| `log10` | 1.227 | 4.48 | 8.42 |
| `log1p` | 1.474 | 4.22 | 8.32 |

The benchmark used a median of 17 warm broadcasts of 524,288 inputs in
resident buffers on the RTX 5090. All eight CUDA signatures compiled with
Float32 operations and returned the CPU's words for 256 sample inputs
each.
