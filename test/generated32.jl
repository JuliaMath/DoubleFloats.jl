include(joinpath(@__DIR__, "..", "gen", "constants32.jl"))

@testset "generated Float32 constants" begin
    @testset "signed Euclidean floor sums" begin
        for n in 0:7, m in 1:5, a in -8:8, b in -5:5
            @test Constants32.floor_sum(n, m, a, b) == sum(i -> fld(a*i+b, m), 0:n-1; init = 0)
        end
    end
    mktemp() do path, io
        close(io)
        report = Constants32.generate(path)
        @test read(path) == read(Constants32.OUTPUT)
        @test report.limit == DoubleFloats._GPU32_CODY_WAITE_LIMIT == 2048
        @test report.words == length(DoubleFloats._GPU32_CODY_WAITE_PI2) == 6
        @test report.limbs == length(DoubleFloats._GPU32_TWO_OVER_PI) == 18
        @test report.separation > 0
    end
end
