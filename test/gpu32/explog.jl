module CUDAExpLogTests

using CUDA, DoubleFloats, GPUCompiler, Test
using ..Main: device_status

@testset "Native Float32 exponential and logarithmic kernels" begin
    target = GPUCompiler.PTXCompilerTarget(; cap = v"7.5", ptx = v"7.0")
    params = CUDA.CUDACore.CUDACompilerParams(; sm = CUDA.CUDACore.SMVersion(v"7.5"), ptx = v"7.0")
    config = GPUCompiler.CompilerConfig(target, params; kernel = true, validate = true)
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
