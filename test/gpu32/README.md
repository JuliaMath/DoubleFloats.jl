# CUDA checks for Double32

From the repository root, instantiate the separate test environment.

    julia --project=test/gpu32 -e 'using Pkg; Pkg.instantiate()'

The compilation survey checks concrete scalar signatures from the golden
corpus and the mixed arithmetic, conversions, and rounding signatures in
`survey.jl`. It uses the CUDA toolkit and LLVM NVPTX to compile for
SM 7.5 without launching kernels.

    julia --project=test/gpu32 test/gpu32/survey.jl

`status.txt` records the survey with Julia 1.13.3, CUDA 6.5.1,
GPUCompiler 2.24.0, and LLVM 10.7.0. Regenerate it with `--write` after
verifying that all changed entries improve.

Run the survey followed by the machine-model probe on a CUDA device.

    julia --project=test/gpu32 test/gpu32/runtests.jl
