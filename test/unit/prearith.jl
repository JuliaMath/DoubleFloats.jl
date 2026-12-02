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

    @test signs(val) == (sign(HI(val)), sign(LO(val)))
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

@testset "spread $T" for T in (Double16, Double32, Double64)
    @test 4 == @eval spread($T(pi))
end

@testset "sld $T" for T in (Double16, Double32, Double64)
    @test 7.0 == @eval sld($T(pi), 0.5)
end

@testset "tld $T" for T in (Double16, Double32, Double64)
    @test 6.0 == @eval tld($T(pi), 0.5)
end

@testset "#176" begin
    @test round(Double16(pi), RoundToZero) == 3
end
