@testset "Arithmetic" begin
    x = rand(Complex{Double64})
    y = rand(Double64)

    @test x + y isa Complex{Double64}
    @test y + x isa Complex{Double64}
    @test x - y isa Complex{Double64}
    @test y - x isa Complex{Double64}
    @test x * y isa Complex{Double64}
    @test y * x isa Complex{Double64}
    @test x / y isa Complex{Double64}
    @test y / x isa Complex{Double64}
    @test x ^ y isa Complex{Double64}
    @test y ^ x isa Complex{Double64}
    @test x ^ x isa Complex{Double64}
    @test y ^ y isa Double64

    @test y * y * y ≈ cube(y)
    @test y * y ≈ square(y) == abs2(y)
    @test x * x ≈ square(x)
    @test x * conj(x) ≈ abs2(x)

    x, y = rand(2)
    @test add2(x, y) == (Double64(x) + Double64(y))
    @test sub2(x, y) == (Double64(x) - Double64(y))
    @test mul2(x, y) == (Double64(x) * Double64(y))
    @test div2(x, y) == (Double64(x) / Double64(y))

    @test DoubleFloats.:(⊕)(x, y) == (Double64(x) + Double64(y))
    @test DoubleFloats.:(⊖)(x, y) == (Double64(x) - Double64(y))
    @test DoubleFloats.:(⊗)(x, y) == (Double64(x) * Double64(y))
    @test DoubleFloats.:(⊘)(x, y) == (Double64(x) / Double64(y))
end

@testset "rounding to Bool" begin
    @test floor(Bool, Double64(1.75)) === true
    @test ceil(Bool, Double64(0.25)) === true
    @test trunc(Bool, Double64(-0.75)) === false
    @test round(Bool, Double64(0.5)) === false
    @test_throws InexactError floor(Bool, Double64(2.5))
end

@testset "div,rem,.." begin
    a = 17.0
    b = 5.0
    da = Double64(a)
    db = Double64(b)

    @test div(da, db) == div(a, b)
    @test cld(da, db) == cld(a, b)
    @test fld(da, db) == fld(a, b)
    @test rem(da, db) == rem(a, b)
    @test mod(da, db) == mod(a, b)
    @test divrem(da, db) == divrem(a, b)

    @test fldmod(da, db) == fldmod(a, b)
end

@testset "inv corner cases" begin
    @test inv(Double64(0.0)) == Double64(Inf)
    @test inv(Double64(Inf)) == Double64(0.0)
    @test inv(Double64(1.0e-310)) == Double64(Inf)
end

@testset "Trig functions" begin
    x = randn(Double64)
    sinx, cosx = sincos(x)
    @test sinx ≈ sin(x)
    @test cosx ≈ cos(x)
    sinpix, cospix = sincospi(x)
    @test sinpix ≈ sinpi(x)
    @test cospix ≈ cospi(x)
end

@testset "promotion" begin
    @test df64"123" - df64"123" * df64"0.1" * df64"10.0" == 0.0
    @test df64"123" - 123 * df64"0.1" * df64"10.0" == 0.0
end

@testset "modpi" begin
    # The Double32 cases halve and quarter by an integer: a Float64 literal
    # times a Double32 is a Double64 (no promotion narrows).
    # The period is pi itself, as in Base (`mod2pi(Float64(2pi))` is not
    # zero): a pair just above a multiple of pi reduces to a tiny value, and
    # one just below it to a value just below the period.
    setprecision(BigFloat, 512) do
        for T in (Double64, Double32, Double16),
            (f, q) in ((DoubleFloats.mod1pi, 1), (DoubleFloats.mod2pi, 2), (DoubleFloats.modhalfpi, 1 // 2), (DoubleFloats.modqrtrpi, 1 // 4))

            x = T(pi) * q
            period = q * big(pi)
            r = f(x)
            @test 0 <= r && BigFloat(r) < period
            want = mod(BigFloat(x), period)
            @test abs(BigFloat(r) - want) <= 4 * eps(T(period))
        end
    end

    @test 0 < DoubleFloats.mod1pi(Double64(pi)*10) < eps(Double64(pi)*10)
    @test 0 < DoubleFloats.mod2pi(Double64(pi)*10) < eps(2*Double64(pi)*10)
    @test 0 < DoubleFloats.modhalfpi(Double64(pi)*10) < eps(0.5*Double64(pi)*10)
    @test 0 < DoubleFloats.modqrtrpi(0.25*Double64(pi)*10) < eps(0.25*Double64(pi)*10)

    @test 0 < DoubleFloats.mod1pi(Double32(pi)*10) < eps(Double32(pi)*10)
    @test 0 < DoubleFloats.mod2pi(Double32(pi)*10) < eps(2*Double32(pi)*10)
    @test 0 < DoubleFloats.modhalfpi(Double32(pi)*10) < eps(Double32(pi)*10/2)
    @test 0 < DoubleFloats.modqrtrpi(Double32(pi)*10/4) < eps(Double32(pi)*10/4)
end

@testset "rempi" begin
    @test 0 <= DoubleFloats.rem2pi(2*Double64(pi)) < 1e-30
    @test 0 <= DoubleFloats.rem2pi(2*Double32(pi)) < 1e-13
end

@testset "hypot" begin
    @test abs(DoubleFloats.hypot(Double64(1), Double64(1))^2 - 2) <= eps(eps(2.0))
    @test abs(sum(DoubleFloats.normalize(Double64(1), Double64(1)))^2 - 2) <= eps(eps(2.0))
end

@testset "mixed widths, Int128, and Double16 subtraction" begin
    g = SplitMix64(321)
    for _ in 1:2000
        x = Double32(Float32(8 * unitfloat!(g) - 4)) + Double32(Float32(unitfloat!(g))) * 1.0f-8
        y = 64 * unitfloat!(g) - 32
        @test HILO(x - y) === HILO(x - Double32(y))
        @test HILO(y - x) === HILO(Double32(y) - x)
    end
    @test (Double32(1) - 2.0) isa Double32 && (2.0 - Double32(1)) isa Double32
    for x in (Double64(2.0^100) + 1, -(Double64(2.0^100) + 1), Double64(2.0^125), Double64(0x1p126), Double64(3), Double64(-0.0))
        @test Int128(x) == BigInt(x)
        signbit(x) && !iszero(x) ? (@test_throws InexactError UInt128(x)) : (@test UInt128(x) == BigInt(x))
    end
    @test UInt128(Double64(0x1p127) + Double64(0x1p80)) == BigInt(2)^127 + BigInt(2)^80
    @test_throws InexactError Int128(Double64(0x1p127))
    @test_throws InexactError Int128(Double64(1.5))
    @test_throws InexactError Int128(Double64(NaN))
    setprecision(BigFloat, 200) do
        worst = 0.0
        for _ in 1:20_000
            x = Double16(Float16(4 * unitfloat!(g) - 2)) + Double16(Float16(unitfloat!(g))) * Float16(2.0^-11)
            y = Double16(Float16(4 * unitfloat!(g) - 2)) + Double16(Float16(unitfloat!(g))) * Float16(2.0^-11)
            exact = big(x) - big(y)
            iszero(exact) && continue
            worst = max(worst, Float64(abs(big(x - y) - exact) / abs(exact)))
        end
        @test worst <= 2.0^-21
    end
end
