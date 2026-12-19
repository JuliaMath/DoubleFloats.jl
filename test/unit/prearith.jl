@testset "prearith $T" for T in (Double16, Double32, Double64)
    val = T(17)/3
    negval = -val

    @test -val == negval
    @test abs(val) == val
    @test abs(negval) == val
    @test flipsign(val, -1) == negval
    @test flipsign(negval, 1) == negval
    @test copysign(val, -1) == negval
    @test copysign(negval, 1) == val

    @test ldexp(frexp(val)...) == val
    fr, ex = frexp(val)
    @test fr * T(2)^ex == val

    @test fr ≈ frexp(Float64(val))[1]
    @test ex == frexp(Float64(val))[2]

    @test isnan(frexp(T(NaN))[1])
    @test isinf(frexp(T(Inf))[1])
    @test iszero(frexp(T(0))[1])

    @test DoubleFloats.ldexps(DoubleFloats.frexps(val)...) == val
    @test DoubleFloats.ldexps(DoubleFloats.frexps(val)) == val
    @test ulp(T) === T(ulp(one(T)))
    # @test ldexp(significand(val), exponent(val)) == val

    @test sign(val) === T(1)
    @test sign(negval) === T(-1)
end

@testset "trunc $T" for T in (Double16, Double32, Double64)
    for I in (:Int16, :Int32, :Int64, :Int128)
        @test 3 == @eval trunc($I, $T(pi))
    end
end

@testset "floor $T" for T in (Double16, Double32, Double64)
    for I in (:Int16, :Int32, :Int64, :Int128)
        @test 3 == @eval floor($I, $T(pi))
    end
end

@testset "ceil $T" for T in (Double16, Double32, Double64)
    for I in (:Int16, :Int32, :Int64, :Int128)
        @test 4 == @eval ceil($I, $T(pi))
    end
end

@testset "round $T" for T in (Double16, Double32, Double64)
    for I in (:Int16, :Int32, :Int64, :Int128)
        @test 3 == @eval round($I, $T(pi), RoundNearest)
        @test 3 == @eval round($I, $T(pi), RoundNearestTiesAway)
        @test 4 == @eval round($I, $T(pi), RoundUp)
        @test 3 == @eval round($I, $T(pi), RoundDown)
        @test 3 == @eval round($I, $T(pi), RoundToZero)
    end
end

@testset "#176" begin
    @test round(Double16(pi), RoundToZero) == 3
end

@testset "stepping and units are symmetric in sign" begin
    g = SplitMix64(2026)
    for T in (Double64, Double32, Double16)
        F = typeof(HI(one(T)))
        values = T[T(F(ldexp(1.0, k))) for k in -10:10]
        for _ in 1:20_000
            h = F(ldexp(1 + unitfloat!(g), round(Int, 20 * unitfloat!(g)) - 10))
            push!(values, unitfloat!(g) < 0.5 ? T(h) : T(h) + T(F(unitfloat!(g) - 0.5) * eps(h)))
        end
        @test all(x -> HILO(nextfloat(-x)) === HILO(-prevfloat(x)), values)
        @test all(x -> HILO(prevfloat(-x)) === HILO(-nextfloat(x)), values)
        @test all(x -> HILO(eps(-x)) === HILO(eps(x)) && HILO(ulp(-x)) === HILO(ulp(x)), values)
        @test all(x -> prevfloat(x) < x < nextfloat(x), values)
        @test ulp(-one(F)) === eps(one(F)) && ulp(F) === eps(F)
    end
end
