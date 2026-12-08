s1 = "12.125";
v1 = 12.125
s2 = "-0.125";
v2 = -0.125
s3 = "5";
v3 = 5

@testset "parse $T" for T in (Double16, Double32, Double64)
    @test T(s1) === T(v1)
    @test T(s2) === T(v2)
    @test T(s3) === T(v3)
end

@testset "T_str" begin
    @test df64"12.125" === Double64(s1)
    @test df32"-0.125" === Double32(s2)
    @test df16"5" === Double16(s3)
end

@testset "Text radix" for T in (Double16, Double32, Double64, GPUDouble32)
    @test tryparse(T, "0x10"; base = 0) === T(16)
    @test parse(T, "-0b11"; base = 0) === T(-3)
    @test parse(T, "101.1"; base = 2) === T(5.5f0)
    @test parse(T, "z"; base = 62) === T(61)
    @test parse(T, "12") === T(12)
    @test tryparse(T, "invalid"; base = 0) === nothing
    for base in (-1, 1, 63, big(1) << 64)
        @test_throws ArgumentError tryparse(T, "42"; base)
    end
end
