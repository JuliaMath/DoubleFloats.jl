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

Run the machine-model probe and arithmetic tests on a CUDA device.

    julia --project=test/gpu32 test/gpu32/runtests.jl

## Gate 4 carrier evidence

CI runs the Gate 4 carrier compilation checks without a GPU. It also
checks that three of the CUDA-specific `Double32` methods (`acosh`,
`asech`, and complex `atan`) compile without `Float64` and that loading CUDA preserves CPU domain errors. The full
survey above records the compilation status of additional signatures.
The other CUDA methods of the extension (`inv`, `hypot`, and the exact
quotient and remainder functions) are not part of this check.

    julia --project=test/gpu32 test/gpu32/survey.jl --carrier

The separate Julia 1.10 job checks the overrides with CUDA.jl 5.11.
It compiles the same three kernels without a GPU and checks extension
activation and host dispatch with CUDA loaded after DoubleFloats.
Run the following from the repository root with Julia 1.10.

    julia --project=test/cuda5 -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
    julia --project=test/cuda5 test/gpu32/survey.jl --overrides
    julia --project=test/cuda5 test/gpu32/load_order.jl

The on-device run checks the carrier profile, probes the machine
model, and compares device words with host words. Run it on the release
candidate before release, including the complex `atan` cases. Record the
commit, GPU, driver, Julia and CUDA versions, and underflow mode. Use the
same CUDA control for the ratios below.

    julia --project=test/gpu32 test/gpu32/runtests.jl
    julia benchmark/studies/gpu32/gate4.jl RELEASE_ENV test/gpu32

`RELEASE_ENV` needs CUDA and the `release-1.13` revision of DoubleFloats
(1.13.3). The ratio runner compares separate processes on the same
device with resident buffers. It prints the run metadata and measures
the three device floors for add, multiply, and fused multiply-add
chains. The host floor is measured by `benchmark/compare.jl`.
