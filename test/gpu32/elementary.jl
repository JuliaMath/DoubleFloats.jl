module CUDAElementaryTests

using CUDA, DoubleFloats, Test

@testset "Float32 circular and hyperbolic kernels on CUDA" begin
    T = GPUDouble32
    samples(lo, hi) = [T(h, eps(h) / 8f0) for h in range(lo, hi; length = 256)]
    words(x::GPUDouble32) = HILO(x)
    words(x::Tuple) = map(HILO, x)
    for (domain, fs) in (
        ((0.01f0, 0.99f0), (asin, acos, atanh, asech)),
        ((1.01f0, 16f0), (acsc, asec, acosh, acoth)),
        ((0.01f0, 16f0), (sinpi, cospi, tanpi, sincospi, atan, acot, sinh, cosh, tanh,
            asinh, acsch, csch, sech, coth)),
        ((0.01f0, 2048f0), (sin, cos, tan, sincos, csc, sec, cot)),
        ((Float32(0x1p70), Float32(0x1p80)), (sin, cos, tan, sincos, csc, sec, cot)),
    )
        xs = samples(domain...)
        cu = CuArray(xs)
        for f in fs
            @testset "$f/$domain" begin
                @test isequal(words.(Array(f.(cu))), words.(f.(xs)))
            end
        end
    end
    ys = samples(0.01f0, 1f0)
    xs = samples(1f0, 8f0)
    @test isequal(words.(Array(atan.(CuArray(ys), CuArray(xs)))), words.(atan.(ys, xs)))
end

@testset "Float32 real power on CUDA" begin
    T = GPUDouble32
    tiny = reinterpret(Float32, 0x00000001)
    wide = DoubleFloats.unsafe_gpudouble(1f0, tiny)
    xs = T[-2, -1, -0f0, 0, 1, 2, -Inf32, NaN32, wide, wide, 1.25f0, 0.75f0]
    ys = T[3, 16777217, -3, -1, NaN32, 128, -3, 0, Float32(0x1p127),
           Float32(-0x1p127), -100.5f0, 360]
    got = Array(CuArray{T}(xs) .^ CuArray{T}(ys))
    @test isequal(HILO.(got), HILO.(xs .^ ys))
end

end # module
