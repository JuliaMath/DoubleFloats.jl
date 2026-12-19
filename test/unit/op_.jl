@testset "op_dd_dd" begin
    t = sqrt(Double64(0.5))

    @test sum(abs.(HILO(gamma_df64) .- ReferenceKernels.inv_dd_dd(ReferenceKernels.inv_dd_dd(HILO(gamma_df64))))) < 1.0e-30
end

@testset "leasterror nonfinite corner cases" begin
    @test @df(two_inv, 1.0e-310) == (Inf, 0.0)
    @test @df(two_dvi, 2.0, 1.0e-310) == (Inf, 0.0)
    @test @df(two_sqrt, Inf) == (Inf, 0.0)

    @test @df(two_inv, Inf) == (0.0, 0.0)
    @test @df(two_dvi, 2.0, Inf) == (0.0, 0.0)
    @test @df(two_sqrt, 0.0) == (0.0, 0.0)
end

@testset "two-word operations next to floatmax and next to underflow" begin
    for F in (Float64, Float32, Float16)
        big_ = floatmax(F)
        for (x, y) in ((-big_ / F(3.5), big_), (big_, -big_ / F(3.5)), (prevfloat(big_), -big_ / 3), (-big_, big_ / 7))
            for (op, exact) in ((add2, big(x) + big(y)), (sub2, big(x) - big(-y)))
                z = op === add2 ? add2(x, y) : sub2(x, -y)
                @test isfinite(HI(z)) && isfinite(LO(z)) && big(HI(z)) + big(LO(z)) == exact
                @test iscanonical(z)
            end
            s, e = DoubleFloats.two_sum(x, y)
            @test big(s) + big(e) == big(x) + big(y)
            d, e = DoubleFloats.two_diff(x, -y)
            @test big(d) + big(e) == big(x) + big(y)
        end
        @test HILO(add2(big_, big_)) === (F(Inf), zero(F))
        @test HILO(mul2(big_, F(2))) === (F(Inf), zero(F))
        @test isnan(HI(add2(F(Inf), F(-Inf))))
        small = DoubleFloats._small(F)
        for x in (small, prevfloat(small), floatmin(F), nextfloat(zero(F)), F(3) * floatmin(F)), y in (F(1) / 3, F(0.7), F(1.5))
            @test iscanonical(mul2(x, y)) && iscanonical(div2(x, y))
            @test HI(mul2(x, y)) == x * y && HI(div2(x, y)) == x / y
        end
        @test HILO(mul2(F(3), F(1) / 3)) === DoubleFloats.two_prod(F(3), F(1) / 3)
    end
end
