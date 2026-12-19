f0 = Complex(0.0, 0.0)
f1 = Complex(1.0, 0.0)
f1i = Complex(0.0, 1.0)
f11 = Complex(1.0, 1.0)
f2h = Complex(2.0, 0.5)

d0 = Complex(Double64(0), Double64(0))
d1 = Complex(Double64(1), Double64(0))
d1i = Complex(Double64(0), Double64(1))
d11 = Complex(Double64(1), Double64(1))
d2h = Complex(Double64(2), Double64(0.5))

@testset "Complex" begin
    @test isapprox(log(f11), Complex{Float64}(log(d11)))
    @test isapprox(exp(f11), Complex{Float64}(exp(d11)))

    @test isapprox(sin(f11), Complex{Float64}(sin(d11)))
    @test isapprox(cos(f11), Complex{Float64}(cos(d11)))
    @test isapprox(tan(f11), Complex{Float64}(tan(d11)))
    @test isapprox(csc(f11), Complex{Float64}(csc(d11)))
    @test isapprox(sec(f11), Complex{Float64}(sec(d11)))
    @test isapprox(cot(f11), Complex{Float64}(cot(d11)))

    @test isapprox(sinh(f11), Complex{Float64}(sinh(d11)))
    @test isapprox(cosh(f11), Complex{Float64}(cosh(d11)))
    @test isapprox(tanh(f11), Complex{Float64}(tanh(d11)))
    @test isapprox(csch(f11), Complex{Float64}(csch(d11)))
    @test isapprox(sech(f11), Complex{Float64}(sech(d11)))
    @test isapprox(coth(f11), Complex{Float64}(coth(d11)))

    @test isapprox(asin(f11), Complex{Float64}(asin(d11)))
    @test isapprox(acos(f11), Complex{Float64}(acos(d11)))
    @test isapprox(atan(f2h), Complex{Float64}(atan(d2h)))
    @test isapprox(acsc(f11), Complex{Float64}(acsc(d11)))
    @test isapprox(asec(f11), Complex{Float64}(asec(d11)))
    @test isapprox(acot(f2h), Complex{Float64}(acot(d2h)))

    @test isapprox(asinh(f11), Complex{Float64}(asinh(d11)))
    @test isapprox(acosh(f11), Complex{Float64}(acosh(d11)))
    @test isapprox(atanh(f11), Complex{Float64}(atanh(d11)))
    @test isapprox(acsch(f11), Complex{Float64}(acsch(d11)))
    @test isapprox(asech(f11), Complex{Float64}(asech(d11)))
    @test isapprox(acoth(f11), Complex{Float64}(acoth(d11)))
end

@testset "Complex Accuracy" begin
    x = ComplexDF64(sqrt(df64"2"), cbrt(df64"3"))
    y = Complex{BigFloat}(x)
    # The pair result is converted, so that the difference is a BigFloat.

    @test abs(sin(y) - Complex{BigFloat}(sin(x))) < 1.0e-31
    @test abs(cos(y) - Complex{BigFloat}(cos(x))) < 1.0e-31
    @test abs(tan(y) - Complex{BigFloat}(tan(x))) < 1.0e-31
    @test abs(csc(y) - Complex{BigFloat}(csc(x))) < 1.0e-31
    @test abs(sec(y) - Complex{BigFloat}(sec(x))) < 1.0e-31
    @test abs(tan(y) - Complex{BigFloat}(tan(x))) < 1.0e-31

    # 2e-31 is ~4 ulps at these magnitudes; the exact rounding of the
    # underlying exp changed when its base-conversion gained a third limb
    @test abs(sinh(y) - Complex{BigFloat}(sinh(x))) < 2.0e-31
    @test abs(cosh(y) - Complex{BigFloat}(cosh(x))) < 2.0e-31
    @test abs(tanh(y) - Complex{BigFloat}(tanh(x))) < 2.0e-31
    @test abs(csch(y) - Complex{BigFloat}(csch(x))) < 2.0e-31
    @test abs(sech(y) - Complex{BigFloat}(sech(x))) < 2.0e-31
    @test abs(tanh(y) - Complex{BigFloat}(tanh(x))) < 2.0e-31

    @test abs(asin(y) - Complex{BigFloat}(asin(x))) < 1.0e-31
    @test abs(acos(y) - Complex{BigFloat}(acos(x))) < 1.0e-31
    @test abs(atan(y) - Complex{BigFloat}(atan(x))) < 1.0e-31
    @test abs(acsc(y) - Complex{BigFloat}(acsc(x))) < 1.0e-31
    @test abs(asec(y) - Complex{BigFloat}(asec(x))) < 1.0e-31
    @test abs(atan(y) - Complex{BigFloat}(atan(x))) < 1.0e-31

    @test abs(asinh(y) - Complex{BigFloat}(asinh(x))) < 1.0e-31
    @test abs(acosh(y) - Complex{BigFloat}(acosh(x))) < 1.0e-31
    @test abs(atanh(y) - Complex{BigFloat}(atanh(x))) < 1.0e-31
    @test abs(acsch(y) - Complex{BigFloat}(acsch(x))) < 1.0e-31
    @test abs(asech(y) - Complex{BigFloat}(asech(x))) < 1.0e-31
    @test abs(atanh(y) - Complex{BigFloat}(atanh(x))) < 1.0e-31
end

@testset "Complex exp(huge)" begin
    x = Double64(-1.168869267851442e79) + Double64(4.140780141319954e87)*im
    @test ComplexDF64(exp(x)) == exp(ComplexDF64(x))
end

@testset "Complex special values agree with Base" begin
    functions = (exp, log, sqrt, sin, cos, tan, csc, sec, cot, sinh, cosh, tanh, csch, sech, coth, asin,
        acos, atan, acsc, asec, acot, asinh, acosh, atanh, acsch, asech, acoth)
    class(x) = isnan(x) ? :nan : isinf(x) ? (x > 0 ? :pinf : :ninf) :
               iszero(x) ? (signbit(x) ? :nzero : :pzero) : (x > 0 ? :pos : :neg)
    values = (0.0, -0.0, 1.0, -1.0, Inf, -Inf, NaN, 0.3, -2.5, 300.0)
    quarter = big(pi) / 4
    for T in (Double64, Double32, Double16)
        F = typeof(HI(one(T)))
        wrong = String[]
        for f in functions, a in values, b in values
            f === sqrt && T !== Double64 && continue
            special = !(isfinite(a) && isfinite(b))
            special || (abs(a) <= 1 && abs(b) <= 1) || continue
            # Base throws for an infinite circular part of tan, cot, tanh, coth.
            want = try f(Complex{F}(F(a), F(b))) catch err; err end
            got = try f(Complex{T}(T(F(a)), T(F(b)))) catch err; err end
            if want isa Exception || got isa Exception
                typeof(want) === typeof(got) || push!(wrong, "$f($a, $b)")
                continue
            end
            ok = true
            for (g, w) in ((real(got), real(want)), (imag(got), imag(want)))
                ok &= class(HI(g)) === class(w) && iscanonical(g)
                if special && isfinite(w) && !iszero(w)
                    exact = isinteger(w) ? big(w) : round(big(w) / quarter) * quarter
                    ok &= abs(BigFloat(g) - exact) <= eps(HI(g)) * eps(F)
                end
            end
            ok || push!(wrong, "$f($a, $b)")
        end
        @test isempty(wrong)
    end
end

@testset "Complex log across the exponent range" begin
    setprecision(BigFloat, 400) do
        for z in (1e200 * (1 + im), 1e-200 * (1 + im), 1e300 + 3e-300im, 5e-324 + 0im,
            1e-170 - 1e-171im, 1e120 - 1e150im, 2.0 + 3im)
            w = log(ComplexDF64(z))
            exact = log(Complex{BigFloat}(z))
            @test abs(Complex{BigFloat}(w) - exact) <= abs(exact) * eps(Double64(1))
        end
        w = log(Complex{Double32}(1.0f30, 1.0f-30))
        @test abs(BigFloat(real(w)) - log(big(1.0f30))) <= 70 * eps(Double32(1))
    end
    @test isequal(log(ComplexDF64(0.0, 0.0)), Complex(Double64(-Inf), Double64(0.0)))
end

@testset "Complex atan on the unit circle" begin
    for T in (Double64, Double32, Double16)
        @test real(atan(Complex(T(1), T(-0.0)))) == DoubleFloats.pi1o4(T)
        @test real(atan(Complex(T(-1), T(0.0)))) == -DoubleFloats.pi1o4(T)
        w = atan(Complex(T(0), T(1)))
        @test iszero(real(w)) && imag(w) == T(Inf)
    end
end

@testset "Complex atan, acot, acoth near zero and near their poles" begin
    g = SplitMix64(808)
    setprecision(BigFloat, 512) do
        for (f, scales) in ((atan, (1e-12, 1e-6, 1e-3, 0.1, 0.7)), (acot, (0.3, 3.0, 1e3, 1e6)), (acoth, (0.3, 3.0, 1e3, 1e6)))
            worst = 0.0
            for s in scales, _ in 1:500
                z = ComplexDF64(s * (2 * unitfloat!(g) - 1), s * (2 * unitfloat!(g) - 1))
                exact = f(Complex{BigFloat}(z))
                worst = max(worst, Float64(abs(Complex{BigFloat}(f(z)) - exact) / abs(exact)))
            end
            @test worst <= 8 * eps(Double64(1))
        end
    end
    @test imag(atan(ComplexDF64(0.0, 1.0))) == Inf && imag(atan(ComplexDF64(0.0, -1.0))) == -Inf
end
