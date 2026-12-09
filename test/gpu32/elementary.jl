module CUDAElementaryTests

using CUDA, DoubleFloats, Test

include("complex_atan.jl")

@testset "Double32 CUDA overrides preserve storage types" begin
    offset = eps(1.0f0) / 8.0f0
    near_one = (Double32(1.0f0, -offset), Double32(1.0f0, offset))
    for (f, input) in (
        (acosh, (0.0f0, 1.0f0, 2.0f0, Inf32, NaN32)),
        (asech, (-1.0f0, -0.0f0, 0.5f0, 1.0f0, 2.0f0, nextfloat(0.0f0), Inf32, NaN32)),
    )
        x = Double32[input..., near_one...]
        out = Array(f.(CuArray(x)))
        @test eltype(out) === Double32
        @test isnan(first(out))
        @test isequal(HILO.(out), HILO.(Double32.(f.(GPUDouble32.(x)))))
    end

    function write_domain_results!(out)
        @inbounds out[1] = acosh(Double32(0.0f0))
        @inbounds out[2] = asech(Double32(-1.0f0))
        return nothing
    end
    domain_results = CuArray{Double32}(undef, 2)
    @cuda write_domain_results!(domain_results)
    @test all(isnan, Array(domain_results))

    cases = GPUComplexAtanTests.atan_cases()
    x = [complex(Double32(real(z)), Double32(imag(z))) for z in cases]
    out = Array(atan.(CuArray(x)))
    words(w) = (HILO(real(w)), HILO(imag(w)))
    @test eltype(out) === Complex{Double32}
    @test isequal(words.(out), words.(atan.(cases)))
end

@testset "Complex GPUDouble32 atan on CUDA" begin
    cases = GPUComplexAtanTests.atan_cases()
    out = Array(atan.(CuArray(cases)))
    words(w) = (HILO(real(w)), HILO(imag(w)))
    @test isequal(words.(out), words.(atan.(cases)))
    GPUComplexAtanTests.check_atan(cases, out)
end

@testset "Float32 elementary reciprocal boundaries on CUDA" begin
    T = GPUDouble32
    witness = T(reinterpret(Float32, 0x3c23d70a), reinterpret(Float32, 0x2f000000))
    poles = (T(pi), T(pi) / T(2))
    xs = T[witness, -witness, 0f0, -0f0, nextfloat(0f0), -nextfloat(0f0),
           floatmin(Float32), -floatmin(Float32), Inf32, -Inf32, NaN32,
           prevfloat(18f0), 18f0, nextfloat(18f0), -18f0, 88f0, -104f0,
           poles[1], poles[2]]
    cu = CuArray(xs)
    for f in (csc, sec, cot, csch, sech, coth)
        @testset "$f" begin
            @test isequal(HILO.(Array(f.(cu))), HILO.(f.(xs)))
        end
    end
end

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
