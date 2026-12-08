using CUDA, DoubleFloats, KernelAbstractions, Test

include("survey.jl")
check_carrier_survey()
check_cuda_overrides()

CUDA.functional() || error("The CUDA device probe requires a working NVIDIA device and driver")
include("checks.jl")
@testset "Float32 device probe IR" begin
    captured = IOBuffer()
    CUDA.@device_code_llvm io=captured check_device(CUDA.CUDABackend())
    ir = String(take!(captured))
    @test occursin("_float_probe", ir) && occursin("_int_probe", ir)
    @test !occursin(r"\b(double|f64|fp128|x86_fp80|ppc_fp128)\b", ir)
end
include("arithmetic.jl")
include("carrier.jl")
include("explog.jl")
include("remainders.jl")

include("elementary.jl")
