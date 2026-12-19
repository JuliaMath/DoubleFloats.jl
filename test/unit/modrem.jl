@testset "modpi" begin
    @test big(mod2pi(Double64(-13))) ≈ mod2pi(big(-13.0)) atol = 1e-31

    x=cbrt(41)*sqrt(Double64(pi))

    @test DoubleFloats.mod2pi(x) == Double64(6.111805926475162, -1.667563077572613e-16)
    @test DoubleFloats.mod1pi(x) == Double64(2.9702132728853683, 1.54868222178066e-16)
    # these tests are unusable, sometimes they pass and othertimes they fail
    # @test DoubleFloats.modhalfpi(x) == Double64(1.3994169460904717, 9.362948122802731e-17)
    # @test DoubleFloats.modqrtrpi(x) == Double64(0.6140187826930236, -4.8008991213172176e-17)
end

@testset "rempi" begin
    x=cbrt(41)*sqrt(Double64(pi))

    @test DoubleFloats.rem2pi(x) == Double64(6.111805926475162, -1.667563077572613e-16)
    @test relerr(DoubleFloats.rem2pi(-x), -(2big(pi) - exactbig(x))) <= 1

    v = Double64.(-7:7)
    bigv = big.(v)
    for rounding in (RoundUp, RoundDown, RoundNearest, RoundToZero)
        drem = rem2pi.(v, Ref(rounding))
        bigrem = rem2pi.(bigv, Ref(rounding))
        @test all(abs.(bigrem .- big.(drem)) .< 1e-31)
    end
end

@testset "reduction by multiples of pi" begin
    setprecision(BigFloat, 1024) do
        g = SplitMix64(20261209)
        draw(lo, hi) = Double64(lo + (hi - lo) * unitfloat!(g)) + Double64(unitfloat!(g) - 0.5) * 0x1p-53 * max(abs(lo), abs(hi))
        periods = ((mod2pi, 2big(pi)), (DoubleFloats.mod1pi, big(pi)), (DoubleFloats.modhalfpi, big(pi) / 2),
            (DoubleFloats.modqrtrpi, big(pi) / 4))
        for (lo, hi) in ((-1000.0, -7.0), (-7.0, 7.0), (7.0, 1000.0), (-1.0e9, -1.0e6), (1.0e6, 1.0e9))
            xs = [draw(lo, hi) for _ in 1:2000]
            for (f, p) in periods
                @test all(x -> 0 <= f(x) && exactbig(f(x)) < p, xs)
                @test maxerr(f, v -> mod(v, p), xs)[1] <= 1
            end
            for mode in (RoundNearest, RoundDown, RoundUp, RoundToZero)
                @test maximum(x -> relerr(rem2pi(x, mode), rem(exactbig(x), 2big(pi), mode)), xs) <= 2
            end
        end
        # Reported defects.
        @test 0 <= DoubleFloats.mod1pi(Double64(-10.0)) < Double64(pi)
        @test relerr(rem2pi(Double64(1.0e22), RoundNearest), rem(big(1.0e22), 2big(pi), RoundNearest)) <= 1
        @test relerr(mod2pi(Double64(-735.1324696959245)), mod(big(-735.1324696959245), 2big(pi))) <= 1
        # Beyond the three-word reduction the result is still correct.
        @test relerr(mod2pi(Double64(1.0e30)), mod(big(1.0e30), 2big(pi))) <= 1
        @test relerr(mod2pi(Double64(-1.0e30)), mod(big(-1.0e30), 2big(pi))) <= 1
        # A tiny negative argument stays below the period.
        @test mod2pi(Double64(-1.0e-40)) < 2 * Double64(pi)
        @test isnan(mod2pi(Double64(Inf))) && isnan(mod2pi(Double64(NaN)))
        @test iszero(mod2pi(Double64(0.0)))
        for T in (Double32, Double16)
            @test 0 <= mod2pi(T(-10)) < 2 * T(pi)
            @test abs(BigFloat(mod2pi(T(-10))) - mod(big(-10.0), 2big(pi))) <= 4 * eps(T(6.0))
        end
    end
    # Measured inside a function: before Julia 1.12 `@allocated` at top
    # level counts the box that holds the result.
    mod2pi_allocations(x) = @allocated mod2pi(x)
    x, y = Double64(735.13), Double64(-735.13)
    mod2pi_allocations(x); mod2pi_allocations(y)
    @test mod2pi_allocations(x) == 0
    @test mod2pi_allocations(y) == 0
end

@testset "Double16 quotient and remainder from exact Float64 values" begin
    g = SplitMix64(123)
    exactvalue(x) = Rational{BigInt}(HI(x)) + Rational{BigInt}(LO(x))
    pair() = Double16(Float16(ldexp(2 * unitfloat!(g) - 1, round(Int, 20 * unitfloat!(g)) - 10))) +
             Double16(Float16(2 * unitfloat!(g) - 1)) * Float16(2.0^-12)
    wrong = 0
    for _ in 1:20_000
        x, y = pair(), pair()
        iszero(y) && continue
        a, b = exactvalue(x), exactvalue(y)
        q = fld(a, b)
        abs(q) < 30_000 || continue
        wrong += fld(x, y) != Double16(Float64(q))
        wrong += mod(x, y) != Double16(a - q * b) && abs(mod(x, y)) < abs(y)
        t = div(a, b)
        wrong += div(x, y) != Double16(Float64(t))
        r = rem(x, y)
        wrong += !(abs(r) < abs(y)) || (!iszero(r) && signbit(r) != signbit(x))
    end
    @test wrong == 0
    @test isnan(rem(Double16(1), Double16(0))) && rem(Double16(5), Double16(Inf)) == 5
    @test divrem(Double16(7), Double16(2)) == (3, 1) && fldmod(Double16(-7), Double16(2)) == (-4, 1)
end
