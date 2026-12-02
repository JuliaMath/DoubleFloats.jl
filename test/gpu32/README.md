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

## Gate 4 carrier evidence

Use the carrier-only compilation check for the Gate 4 device scope.
The full survey above also tracks legacy host-carrier signatures.

    julia --project=test/gpu32 test/gpu32/survey.jl --carrier

The on-device run checks the carrier profile, probes the machine
model, and compares device words with host words. Run it on the same
CUDA control used for the ratios below.

    julia --project=test/gpu32 test/gpu32/runtests.jl
    julia benchmark/studies/gpu32/gate4.jl RELEASE_ENV test/gpu32

`RELEASE_ENV` needs CUDA and the `release-1.13` revision of DoubleFloats
(1.13.3). The ratio runner compares separate processes on the same
device with resident buffers. It prints the run metadata and measures
the three device floors for add, multiply, and fused multiply-add
chains. The host floor is measured by `benchmark/compare.jl`.
