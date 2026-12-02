@testset "Exact half-integer reduction" begin
    setprecision(BigFloat, 2304) do
        for x in (Double64(0.25, 0x1p-65), Double64(0.25, -0x1p-65),
                Double64(-0.25, -0x1p-65), Double64(0.5, 0x1p-120),
                Double64(1.0, -0x1p-120), Double64(0x1p900, 1.25),
                Double64(-0x1p900, -0.625), Double64(floatmax(Float64), 0x1p-120))
            r, quadrant = DoubleFloats._reduce_half(x)
            shift = 2 * (exactbig(x) - exactbig(r))
            @test abs(exactbig(r)) <= 0.25
            @test isinteger(shift)
            @test quadrant == mod(BigInt(shift), 4)
        end
    end
end

@testset "Pi-scaled special values" begin
    for T in (Double16, Double32, Double64), h in (-0.0, (-12:12) ./ 2...)
        x = T(h)
        for f in (sinpi, cospi, tanpi)
            got = f(x)
            want = f(h)
            @test HI(got) == want
            @test signbit(HI(got)) == signbit(want)
            @test iszero(LO(got))
        end
        @test isequal(sincospi(x), (sinpi(x), cospi(x)))
        @test isequal(cispi(x), complex(cospi(x), sinpi(x)))
    end
    @test all(isnan, sincospi(Double64(NaN)))
    @test_throws DomainError sincospi(Double64(Inf))
end
