@testset "Strings" begin
    @test LO(sqrt(df64"2")) < LO(nextfloat(sqrt(df64"2")))
end

@testset "Adjacent values" begin
    @test nextfloat(Double64(10)) > Double64(10)
    @test nextfloat(Double32(-10)) > Double32(-10)
    @test prevfloat(Double64(10)) < Double64(10)
    @test prevfloat(Double32(-10)) < Double32(-10)
    @test nextfloat(Double64(10), 3) > nextfloat(Double64(10), 2)
    @test nextfloat(Double32(-10), 3) > nextfloat(Double32(-10), 2)
    @test prevfloat(Double64(10), 3) < prevfloat(Double64(10), 2)
    @test prevfloat(Double32(-10), 3) < prevfloat(Double32(-10), 2)
end

@testset "power functions" begin
    @test Double64(10.0)^0 == Double64(1.0)
    @test Double64(10.0)^1 == Double64(10.0)
    @test Double64(0.0)^0 == Double64(1.0)
    @test 2^Double64(-3) == 0.125
    @test isa(2^Double16(1), Double16)
    @test isa(2^Double16(-1), Double16)
    @test isa(2^Double32(1), Double32)
    @test isa(2^Double32(-1), Double32)
    @test isa(2^Double64(1), Double64)
    @test isa(2^Double64(-1), Double64)
end

f64a = sqrt(2.0)
f64b = sqrt(2.0)/2
d64a = sqrt(Double64(2.0))
d64b = sqrt(Double64(2.0))/2

@testset "log exp functions" begin
    @test isapprox(log(f64a), log(d64a))
    @test isapprox(log2(f64a), log2(d64a))
    @test isapprox(log10(f64a), log10(d64a))
    @test isapprox(log1p(f64a), log1p(d64a))
    @test isapprox(exp(f64a), exp(d64a))
    @test isapprox(exp2(f64a), exp2(d64a))
    @test isapprox(exp10(f64a), exp10(d64a))
    @test isapprox(expm1(f64a), expm1(d64a))
end

@testset "trig functions" begin
    for d64 in (-Double64(4), -Double64(3)/10, Double64(3)/10, d64a, d64b, Double64(4))
        f64 = Float64(d64)
        for f in (sin, sinpi, cos, cospi, cis, cispi, tan, tanpi, csc, sec, cot, atan, acot)
            @test isapprox(f(d64), f(f64); rtol = sqrt(eps(Float64)), atol = 1.0e-30)
        end
    end
    for d64 in (-Double64(3)/10, Double64(3)/10, d64b)
        f64 = Float64(d64)
        for f in (asin, acos)
            @test f(d64) ≈ f(f64)
        end
    end
    for d64 in (-Double64(4), Double64(4), d64a)
        f64 = Float64(d64)
        for f in (acsc, asec)
            @test f(d64) ≈ f(f64)
        end
    end
end

@testset "Double64 acoth near the poles" begin
    previous = Base.get_zero_subnormals()
    try
        for flush in (false, true)
            if !Base.set_zero_subnormals(flush)
                @test_skip Base.get_zero_subnormals() == flush
                continue
            end
            inputs = Double64[]
            expected = BigFloat[]
            # Float64 bit patterns immediately below and above the normal boundary
            # are multiples of 2^-1074 with the bit pattern as the multiplier.
            boundary = reinterpret(UInt64, floatmin(Float64))
            offsets = vcat([UInt64(1) << k for k in 0:51], [boundary - 1, boundary, boundary + 1])
            for sign in (-1.0, 1.0)
                @test acoth(Double64(sign)) == Double64(copysign(Inf, sign))
                for bits in offsets
                    # Construct the stored pair even in flush mode.
                    lo = copysign(reinterpret(Float64, bits), sign)
                    push!(inputs, DoubleFloats.unsafe_double(Float64, sign, lo))
                    push!(expected, sign * log1p(2 / ldexp(BigFloat(bits), -1074)) / 2)
                end
                inside = DoubleFloats.unsafe_double(Float64, sign, copysign(nextfloat(0.0), -sign))
                @test_throws DomainError acoth(inside)
            end
            actual = acoth.(inputs)
            @test all(isfinite, actual)
            @test all(relerr(y, r) <= DoubleFloats._ELEMENTARY_FORWARD_LIMIT for (y, r) in zip(actual, expected))
            batch = DoubleFloats.simdmap!(acoth, similar(inputs), inputs)
            @test isequal(HILO.(batch), HILO.(actual))
        end
    finally
        Base.set_zero_subnormals(previous)
    end
end

@testset "hyperbolic trig functions" begin
    @test isapprox(sinh(f64a), sinh(d64a))
    @test isapprox(cosh(f64a), cosh(d64a))
    @test isapprox(tanh(f64a), tanh(d64a))
    @test isapprox(csch(f64a), csch(d64a))
    @test isapprox(sech(f64a), sech(d64a))
    @test isapprox(coth(f64a), coth(d64a))
    @test isapprox(asinh(f64b), asinh(d64b))
    @test isapprox(acosh(f64a), acosh(d64a))
    @test isapprox(atanh(f64b), atanh(d64b))
    @test isapprox(acsch(f64b), acsch(d64b))
    @test isapprox(asech(f64b), asech(d64b))
    @test isapprox(acoth(f64a), acoth(d64a))
end

@testset "cotangent is the reciprocal of the tangent" begin
    setprecision(BigFloat, 512) do
        for T in (Double64, Double32, Double16)
            F = typeof(HI(one(T)))
            tiny = T(F(F === Float16 ? 1.0e-4 : 1.0e-30))
            @test relerr(cot(tiny), inv(exactbig(tiny))) <= 1
            @test relerr(cot(-tiny), inv(exactbig(-tiny))) <= 1
            @test HILO(cot(T(0.0))) === HILO(T(Inf))
            @test HILO(cot(T(-0.0))) === HILO(T(-Inf))
            @test isnan(cot(T(NaN)))
            @test_throws DomainError cot(T(Inf))
            # The pair nearest a multiple of pi is not a pole. (For Double16
            # the reciprocal there exceeds the range of the type.)
            for k in (T === Double16 ? () : (1, 2, -1, 3))
                x = k * T(pi)
                @test isfinite(cot(x))
            end
        end
        for k in vcat(-100:-1, 1:100)
            x = k * Double64(pi)
            @test relerr(cot(x), cot(exactbig(x))) <= 2
        end
    end
end

@testset "results keep the type of their argument" begin
    for T in (Double64, Double32, Double16)
        @test (@inferred cis(T(0.5))) isa Complex{T}
        @test (@inferred cispi(T(0.5))) isa Complex{T}
        @test cis(T(NaN)) isa Complex{T} && isnan(real(cis(T(NaN)))) && isnan(imag(cis(T(NaN))))
        @test cispi(T(NaN)) isa Complex{T}
        @test_throws DomainError cis(T(Inf))
        @test (@inferred agm(T(1), T(2))) isa T
        @test (@inferred agm1(T(2))) isa T
        @test SpecialFunctions.ellipk(T(0.5)) isa T
        # A narrower pair is the Double64 result rounded once.
        @test all(m -> SpecialFunctions.ellipk(T(m)) === T(SpecialFunctions.ellipk(Double64(T(m)))), (0.0, 0.1, 0.5, 0.934, 0.999))
        @test isinf(SpecialFunctions.ellipk(T(1)))
        @test_throws DomainError SpecialFunctions.ellipk(T(1.5))
        @test abs(BigFloat(agm(T(1), T(2))) - big"1.4567910310469068691864323832650819749738639432213") <= 8 * eps(T(1.5))
    end
    g = SplitMix64(11)
    xs = [Double64(6 * unitfloat!(g) - 3) + Double64(unitfloat!(g)) * 1.0e-17 for _ in 1:20_000]
    @test all(x -> isequal(HILO(real(cis(x))), HILO(cos(x))) && isequal(HILO(imag(cis(x))), HILO(sin(x))), xs)
end

@testset "coth on both sides of one" begin
    g = SplitMix64(606)
    setprecision(BigFloat, 400) do
        worst = 0.0
        for (lo, hi) in ((1e-6, 1e-3), (1e-3, 1.0), (1.0, 1.0000001), (1.0, 3.0), (3.0, 40.0), (40.0, 700.0)), k in 1:2000
            m = lo + (hi - lo) * unitfloat!(g)
            x = Double64(m) + Double64(unitfloat!(g) - 0.5) * eps(m)
            isodd(k) && (x = -x)
            exact = coth(big(x))
            worst = max(worst, Float64(abs(big(coth(x)) - exact) / abs(exact)))
        end
        @test worst <= 1.25 * 2.0^-104
        for x in (Double64(1.0), Double64(1.0, eps(1.0) / 4), Double64(1.0, -eps(1.0) / 4), Double64(nextfloat(1.0)), Double64(prevfloat(1.0)))
            @test abs(big(coth(x)) - coth(big(x))) <= 2.0^-104 * coth(big(x))
            @test coth(-x) == -coth(x)
        end
    end
    @test coth(Double64(0.0)) == Inf && coth(Double64(-0.0)) == -Inf
    @test HILO(coth(Double64(Inf))) === (1.0, 0.0) && HILO(coth(Double64(-Inf))) === (-1.0, 0.0)
    @test HILO(coth(Double64(500.0))) === (1.0, 0.0) && isnan(coth(Double64(NaN)))
end
