@testset "maxintfloat $T" for T in (Double16, Double32, Double64)
    @test isinteger(maxintfloat(T))

    # Previous integer is representable, next integer is not
    @test maxintfloat(T) == (maxintfloat(T) - one(T)) + one(T)
    @test maxintfloat(T) != (maxintfloat(T) + one(T)) - one(T)

    @test maxintfloat(T) < floatmax(T)
end

@testset "corner cases" begin
    @test 2/Double64(1e-310) == Double64(Inf)
    @test Double64(1e300)^2 == Double64(Inf)
    b = floatmax(DoubleFloat{Float64})
    @test b + b == Double64(Inf)
    @test exp(b) == Double64(Inf)
end

@testset "Inf and NaN generation $T" for T in (Double16, Double32, Double64)
    @test isinf(T(Inf)) == isinf(inf(T))
    @test isinf(T(Inf)) == isposinf(posinf(T))
    @test isinf(T(-Inf)) == isneginf(neginf(T))
    @test isinf(T(-Inf)) == !isposinf(neginf(T))
    @test isnan(T(NaN)) == isnan(nan(T))

    @test isinf(T(Inf32)) == isinf(inf(T))
    @test isinf(T(Inf32)) == isposinf(posinf(T))
    @test isinf(T(-Inf32)) == isneginf(neginf(T))
    @test isinf(T(-Inf32)) == !isposinf(neginf(T))
    @test isnan(T(NaN32)) == isnan(nan(T))

    @test isinf(T(Inf16)) == isinf(inf(T))
    @test isinf(T(Inf16)) == isposinf(posinf(T))
    @test isinf(T(-Inf16)) == isneginf(neginf(T))
    @test isinf(T(-Inf16)) == !isposinf(neginf(T))
    @test isnan(T(NaN16)) == isnan(nan(T))
end

@testset "Inf and NaN layout $T" for T in (Double16, Double32, Double64)
    @test isinf(HI(T(Inf)))
    @test isnan(HI(T(NaN)))
    # A constructed value that is not finite has a zero low word (ruling R7).
    @test iszero(LO(T(Inf)))
    @test iszero(LO(T(NaN)))
end

@testset "Inf and NaN conversion" for T in (Double16, Double32, Double64)
    for S in (BigFloat, Float128)
        @test isnan(S(T(NaN)))
        @test isinf(S(T(Inf)))
        @test S(T(Inf)) > 0
        @test isinf(S(T(-Inf)))
        @test S(T(-Inf)) < 0
        @test isnan(T(S(NaN)))
        @test isinf(T(S(Inf)))
        @test T(S(Inf)) > 0
        @test isinf(T(S(-Inf)))
        @test T(S(-Inf)) < 0
    end
end

@testset "NaNs $T" for T in (Double16, Double32, Double64)
    @test isnan(exp(T(NaN)))
    @test isnan(log(T(NaN)))
    @test isnan(sin(T(NaN)))
    @test isnan(cos(T(NaN)))
    @test isnan(tan(T(NaN)))
    @test isnan(csc(T(NaN)))
    @test isnan(sec(T(NaN)))
    @test isnan(cot(T(NaN)))
    @test isnan(asin(T(NaN)))
    @test isnan(acos(T(NaN)))
    @test isnan(atan(T(NaN)))
    @test isnan(acsc(T(NaN)))
    @test isnan(asec(T(NaN)))
    @test isnan(acot(T(NaN)))
    @test isnan(sinh(T(NaN)))
    @test isnan(cosh(T(NaN)))
    @test isnan(tanh(T(NaN)))
    @test isnan(csch(T(NaN)))
    @test isnan(sech(T(NaN)))
    @test isnan(coth(T(NaN)))
    @test isnan(asinh(T(NaN)))
    @test isnan(acosh(T(NaN)))
    @test isnan(atanh(T(NaN)))
    @test isnan(acsch(T(NaN)))
    @test isnan(asech(T(NaN)))
    @test isnan(acoth(T(NaN)))
end

@testset "Inf and NaN function values $T" for T in (Double16, Double32, Double64)
    @test isnan(sqrt(T(0)/T(0)))
    @test isinf(sqrt(T(Inf)))
    @test isinf(exp(T(Inf)))
    @test isinf(log(T(Inf)))
    @test isinf(log2(T(Inf)))
    @test isinf(log10(T(Inf)))
    @test isinf(log1p(T(Inf)))
    @test isinf(T(Inf)*T(1))
    @test isinf(T(1)*T(Inf))
end

@testset "floatmin2 $T" for T in (Double16, Double32, Double64)
    # Both factors are powers of two. Get the exponent before dividing
    # so a rounded logarithm cannot move the result across an integer.
    power = div(exponent(floatmin(T)) - exponent(eps(T)), 2)
    trueval = ldexp(one(T), power)
    @test LinearAlgebra.floatmin2(T) == trueval
end

@testset "Subnormal offsets retain their sign under negation" begin
    original = Base.get_zero_subnormals()
    try
        for flush in (false, true)
            Base.set_zero_subnormals(flush) || continue
            x = DoubleFloats.unsafe_double(Float64, 1.0, reinterpret(Float64, 0x0000000000000001))
            y = DoubleFloats.unsafe_gpudouble(1f0, reinterpret(Float32, 0x00000001))
            @test reinterpret(UInt64, LO(-x)) == 0x8000000000000001
            @test reinterpret(UInt32, LO(-y)) == 0x80000001
            @test isfinite(acoth(x)) && acoth(-x) == -acoth(x)
            @test isfinite(acoth(y)) && acoth(-y) == -acoth(y)
        end
    finally
        Base.set_zero_subnormals(original)
    end
end

@testset "non-finite values store a zero low word" begin
    for T in (Double64, Double32, Double16)
        @test HILO(asech(zero(T))) === HILO(T(Inf))
        @test HILO(log(zero(T))) === HILO(T(-Inf))
        @test HILO(T(Float128(Inf))) === HILO(T(Inf))
        @test HILO(T(Float128(NaN)))[2] === zero(HI(one(T)))
        @test HILO(T(Float128(1e300) * 1e300)) === HILO(T(Inf))
    end
    @test HILO(Double32(Float128(1e300))) === HILO(Double32(Inf))
    @test HILO(SpecialFunctions.gamma(Double32(40.0))) === HILO(Double32(Inf))
end

@testset "Float128 conversion keeps the sign of zero" begin
    for T in (Double64, Double32, Double16)
        @test signbit(Float128(T(-0.0)))
        @test !signbit(Float128(T(0.0)))
        @test signbit(asin(T(-0.0)))
        @test Float128(T(1.5)) == 1.5
    end
    @test atan(Double64(-0.0), Double64(-1.0)) == -Double64(pi)
    @test isequal(sqrt(ComplexDF64(-4.0, -0.0)), ComplexDF64(0.0, -2.0))
end
