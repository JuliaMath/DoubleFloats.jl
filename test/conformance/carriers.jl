@testset "GPUDouble32 carrier" begin
    T = GPUDouble32
    @test isbitstype(T) && sizeof(T) == 8
    @test fieldoffset(T, 1) == 0 && fieldoffset(T, 2) == 4
    @test precision(T) == 48 && eps(T) === T(Float32(0x1p-46))
    @test DoubleFloats.floatmin_full(T) === T(Float32(0x1p-102))
    @test DoubleFloats.floatmin_full(T, :flush) === T(Float32(0x1p-78))
    @test promote_type(T, Float32, Int32, Bool) === T
    @test promote_type(T, Float64) === T && promote_type(T, Double32) === T
    @test promote_type(T, Double64) === Double64
    @test HILO(T(1f0, 0.75f0)) === (1.75f0, 0f0)
    @test HILO(T(-0f0)) === (-0f0, 0f0)
    @test HILO(T(Inf32, 1f0)) === (Inf32, 0f0)
    @test HILO(T(Float32(0x1p23), -0.25f0)) === HILO(Double32(Float32(0x1p23), -0.25f0))
    @test HILO(gpu32"0.1") === HILO(df32"0.1")
    @test HILO(T(pi)) === HILO(Double32(pi))

    for I in (Int8, UInt8, Int16, UInt16, Int32, UInt32, Int64, UInt64, Int128, UInt128)
        for n in (typemin(I), typemax(I), typemax(I) - one(I), one(I), zero(I))
            @test isequal(HILO(T(n)), HILO(Double32(n)))
        end
    end
    @test Int32(T(Float32(0x1p31), -1f0)) === typemax(Int32)
    @test Int32(T(Float32(0x1p31), -2f0)) === typemax(Int32) - Int32(1)
    @test Int32(T(-Float32(0x1p31), 1f0)) === typemin(Int32) + Int32(1)
    @test Int32(T(-Float32(0x1p31), -1f0)) === typemin(Int32)
    @test Int32(T(-1.25f0)) === Int32(-1)
    @test Int32(T(Inf32)) === typemax(Int32)
    @test Int32(T(NaN32)) === Int32(0)
    @test UInt32(T(-0.75f0)) === UInt32(0)
    @test (T(3) + 1f0) === T(4)
    @test (T(3) * Int32(2)) === T(6)
    @test HILO(eval(Meta.parse(repr(T(Double32(0.1)))))) === HILO(Double32(0.1))
    @test tryparse(T, "invalid") === nothing
    @test divrem(T(-7), T(3)) === (T(-2), T(-1))
    @test fldmod(T(-7), T(3)) === (T(-3), T(2))
    @test isequal(T(1), Double32(1)) && hash(T(1)) == hash(Double32(1))

    xs = arithgrid(Double32)
    for x in xs
        g = T(x)
        @test isequal(HI(g), HI(x)) && LO(g) === (isfinite(x) ? LO(x) : 0f0)
        @test isequal(HILO(Double32(g)), HILO(g))
        @test isequal(HILO(-g), HILO(T(-x)))
        # Keep checking the original word schedule for carrier operations
        # whose public CPU counterparts now have wider fast paths.
        @test isequal(HILO(inv(g)), HILO(T(DoubleFloats.inv_db_db(x))))
        for op in (square, cube, cbrt, floor, ceil, trunc, round)
            @test isequal(HILO(op(g)), HILO(T(op(x))))
        end
        @test HI(x) < 0f0 ? isnan(sqrt(g)) : isequal(HILO(sqrt(g)), HILO(T(sqrt(x))))
        @test isequal(HILO(g^Int32(-3)), HILO(T(x^Int32(-3))))
        @test isequal(HILO(ldexp(g, Int32(2))), HILO(T(ldexp(x, Int32(2)))))
        for y in xs
            q = T(y)
            @test (g == q, g < q, g <= q, isequal(g, q), isless(g, q)) ==
                (x == y, x < y, x <= y, isequal(x, y), isless(x, y))
            for op in (+, -, *, /)
                @test isequal(HILO(op(g, q)), HILO(T(op(x, y))))
            end
            @test isequal(HILO(hypot(g, q)), DoubleFloats.hypot_g(HILO(x)..., HILO(y)...))
            @test isequal(HILO(fma(g, q, g)), HILO(T(fma(x, y, x))))
        end
    end
end
