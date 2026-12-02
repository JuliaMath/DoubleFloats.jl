# Host hyperbolic routes

| Function | Kernels |
|:--|:--|
| `sinh`, `cosh` | The central kernel covers heads of magnitude up to 1. The ordinary formula uses the exponential and its reciprocal. At magnitude 37.5 the reciprocal term is dropped. From 709 to the existing overflow cut, a Float128 exponential scaled by one half avoids an overflowing Float64 intermediate. NaN and overflow have an explicit route. |
| `tanh` | The same central band, then a ratio formed from the decaying exponential. |
| `csch`, `sech`, `coth` | A reciprocal or ratio for ordinary inputs and a separate overflow limit. |

The Float128 bound is sampled for arguments whose sum is representable
in Float128. The focused fixture samples the ordinary and central
bands with both signs and checks the boundaries at 1, 37.5 and 709,
along with 710.25 and infinity. The focused checks passed at the
2.225-unit ceiling in gradual and flushed modes on Julia 1.13.3.
The original gradual run also passed Julia 1.12.0. The smaller widths still call
the existing Double64 or Float64 paths.

A 256-input sweep over `[0.5, 1.5]` for each operation and width used
zero allocations. Its median time ranged from 0.98 to 1.07 times
the previous median.
