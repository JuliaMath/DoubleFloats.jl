# Gate 3 device probe on RTX 5090

Run on 2026-12-02 with Julia 1.13.3, CUDA.jl 6.5.1, KernelAbstractions
0.10.9, NVIDIA driver 615.78.08, and compute capability 12.0. The
maintainer accepted the RTX 5090 for N-28 with Float32-only device code.
This ruling applies to the Gate 3 probe.

The run captured the CUDA LLVM IR for both actual probe kernels. The
floating-point kernel used Float32. The integer kernel exercised UInt64.
The capture contained no Float64 or wider floating-point operations. The
host oracle evaluated exact rationals and rounded with MPFR.

| Check | Result |
|:--|:--|
| Midpoint rounding, FMA, contraction witness, error-free transforms | Passed |
| Square root and division | Passed |
| Subnormal input and output | Gradual underflow for both |
| Bit transport, UInt64 arithmetic, constant table indexing | Passed |

One warm probe took 3.7 ms, including host verification and transfers.
The same oracle passed all ten checks on the local PoCL CPU backend.
