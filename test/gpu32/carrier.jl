module CUDACarrierTests

using CUDA, DoubleFloats, GPUCompiler, Test
using ..Main: device_status

@testset "P-F32 GPUDouble32 arithmetic" begin
    T = GPUDouble32
    target = GPUCompiler.PTXCompilerTarget(; cap = v"7.5", ptx = v"7.0")
    params = CUDA.CUDACore.CUDACompilerParams(; sm = CUDA.CUDACore.SMVersion(v"7.5"), ptx = v"7.0")
    config = GPUCompiler.CompilerConfig(target, params; kernel = true, validate = true)
    unary = ((f, Tuple{T}) for f in (-, abs, inv, sqrt, square, cube, cbrt, floor, ceil, trunc, round, frexp, Int32, Float32))
    binary = ((f, Tuple{T,T}) for f in (+, -, *, /, hypot, ==, <, <=, isequal, isless, divrem, fldmod))
    other = ((fma, Tuple{T,T,T}), (muladd, Tuple{T,T,T}), (^, Tuple{T,Int32}), (ldexp, Tuple{T,Int32}),
        (T, Tuple{Int32}), (T, Tuple{Float32,Float32}), (T, Tuple{typeof(pi)}))
    for (f, signature) in Iterators.flatten((unary, binary, other))
        @testset "$f/$signature" begin
            @test device_status(f, signature, config) == "native"
        end
    end
end

@testset "GPUDouble32 CUDA transport, broadcast and reduction" begin
    T = GPUDouble32
    host = T[1, 2, 3, 4, 5, 6, 7, 8]
    dev = CuArray{T}(host)
    @test eltype(dev) === T
    @test HILO.(Array(dev)) == HILO.(host)
    @test HILO.(Array(dev .* T(4) .+ T(1))) == HILO.(host .* T(4) .+ T(1))
    @test mapreduce(identity, +, dev; init = zero(T)) === T(36)
    signed = T[-0f0, T(1f0, Float32(0x1p-130)), NaN32]
    @test reinterpret(UInt64, Array(CuArray{T}(signed))) == reinterpret(UInt64, signed)

    x = [T(1f0 + Float32(i) / 64f0, copysign(eps(Float32) / 4f0, Float32((-1)^i))) for i in 1:64]
    y = reverse(x)
    a, b = CuArray{T}(x), CuArray{T}(y)
    for f in (inv, square, cube, sqrt, cbrt, floor, ceil, trunc, round)
        @testset "$f words" begin
            @test HILO.(Array(f.(a))) == HILO.(f.(x))
        end
    end
    for f in (+, -, *, /, hypot)
        @testset "$f words" begin
            @test HILO.(Array(f.(a, b))) == HILO.(f.(x, y))
        end
    end
    @test HILO.(Array(fma.(a, b, a))) == HILO.(fma.(x, y, x))
end

end # module
