using CUDA, DoubleFloats, KernelAbstractions, Test

include("survey.jl")
check_survey()

CUDA.functional() || error("The CUDA device probe requires a working NVIDIA device and driver")
include("checks.jl")
check_device(CUDA.CUDABackend())
include("arithmetic.jl")
include("carrier.jl")
include("remainders.jl")
