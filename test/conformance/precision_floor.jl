@testset "full-precision floors" begin
    for (T, F, gradual, flush) in ((Double16, Float16, -3, 8),
            (Double32, Float32, -102, -78), (Double64, Float64, -969, -916))
        @testset "$T" begin
            @test DoubleFloats.floatmin_full(T) === T(ldexp(one(F), gradual))
            @test DoubleFloats.floatmin_full(T, :gradual) === DoubleFloats.floatmin_full(T)
            @test DoubleFloats.floatmin_full(T, :flush) === T(ldexp(one(F), flush))
            @test precision(T) == precision(T(1)) == 2 * precision(F)
            @test eltype(T) === T
            @test_throws ArgumentError DoubleFloats.floatmin_full(T, :unknown)
        end
    end
end
