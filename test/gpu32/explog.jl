module CUDAExpLogTests

using CUDA, DoubleFloats, Test
using ..Main: device_status, survey_config

@testset "Native Float32 exponential and logarithmic kernels" begin
    config = survey_config()
    T = GPUDouble32
    xs = [T(0.125f0 + Float32(i) / 128f0, eps(Float32) / 16f0) for i in 1:256]
    cu = CuArray{T}(xs)
    for f in (exp, exp2, exp10, expm1, log, log2, log10, log1p)
        @testset "$f" begin
            @test device_status(f, Tuple{T}, config) == "native"
            @test HILO.(Array(f.(cu))) == HILO.(f.(xs))
        end
    end
end

end # module
