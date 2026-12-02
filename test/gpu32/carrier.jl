module CUDACarrierTests

using CUDA, DoubleFloats, Test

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
    for f in (-, abs, abs2, inv, square, cube, sqrt, cbrt, floor, ceil, trunc, round)
        @testset "$f words" begin
            @test HILO.(Array(f.(a))) == HILO.(f.(x))
        end
    end
    for f in (+, -, *, /, hypot)
        @testset "$f words" begin
            @test HILO.(Array(f.(a, b))) == HILO.(f.(x, y))
        end
    end
    for f in (==, <, <=, isequal, isless)
        @test Array(f.(a, b)) == f.(x, y)
    end
    @test Array(Int32.(a)) == Int32.(x)
    @test Array(Float32.(a)) == Float32.(x)
    @test Array(T.(Int32.(a))) == T.(Int32.(x))
    for f in (^, ldexp)
        @test HILO.(Array(f.(a, Int32(3)))) == HILO.(f.(x, Int32(3)))
    end
    for f in (fma, muladd)
        @test HILO.(Array(f.(a, b, a))) == HILO.(f.(x, y, x))
    end
    @test map(((w, e),) -> (HILO(w), e), Array(frexp.(a))) ==
          map(((w, e),) -> (HILO(w), e), frexp.(x))
end

@testset "GPUDouble32 CUDA FMA rounding and range" begin
    T = GPUDouble32
    x = T(1.125f0, Float32(0x1p-27))
    y = T(1.75f0, -Float32(0x1p-26))
    largest = T(floatmax(Float32))
    small = T(Float32(0x1p-70))
    ordinary = ((x, y, T(0.125f0)), (-x, y, T(0.125f0)),
                (x, y, T(4f0, Float32(0x1p-24))))
    exceptional = ((x, y, -(x * y)), (largest, T(2f0), -largest),
                   (small, small, T(0f0)), (T(Inf32), T(0f0), T(1f0)))
    zeros = Tuple((T(a), T(b), T(c)) for a in (-2f0, -0f0, 0f0, 2f0)
                  for b in (-2f0, -0f0, 0f0, 2f0) for c in (-0f0, 0f0) if iszero(a * b))
    cases = (ordinary..., exceptional..., zeros...)
    inputs = ntuple(i -> [args[i] for args in cases], 3)
    gpu = Array(fma.(CuArray.(inputs)...))
    @test isequal(HILO.(gpu), HILO.(fma.(inputs...)))
    @test isequal(HILO.(gpu), HILO.(fma.(map(v -> Double32.(v), inputs)...)))
    @test HILO(gpu[length(ordinary) + 2]) === HILO(largest)
    @test all(zip(gpu[end-length(zeros)+1:end], zeros)) do (result, args)
        HILO(result) === (fma(map(HI, args)...), 0f0)
    end
    setprecision(BigFloat, 512) do
        for (result, args) in zip(gpu, (ordinary..., first(exceptional)))
            a, b, c = BigFloat.(args)
            ref = a * b + c
            @test abs(BigFloat(result) - ref) <= abs(ref) * ldexp(BigFloat(8), -46)
        end
    end
end

end # module
