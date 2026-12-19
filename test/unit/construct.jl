@testset "construct" begin
    @test Double64(one(Double64)) === one(Double64)
    @test Double64(one(Double32)) === one(Double64)
    @test Double64(one(Double16)) === one(Double64)
    @test Double32(one(Double64)) === one(Double32)
    @test Double32(one(Double32)) === one(Double32)
    @test Double32(one(Double16)) === one(Double32)
    @test Double16(one(Double64)) === one(Double16)
    @test Double16(one(Double32)) === one(Double16)
    @test Double16(one(Double16)) === one(Double16)

    @test Double64(one(Float64)) === one(Double64)
    @test Double64(one(Float32)) === one(Double64)
    @test Double64(one(Float16)) === one(Double64)
    @test Double32(one(Float64)) === one(Double32)
    @test Double32(one(Float32)) === one(Double32)
    @test Double32(one(Float16)) === one(Double32)
    @test Double16(one(Float64)) === one(Double16)
    @test Double16(one(Float32)) === one(Double16)
    @test Double16(one(Float16)) === one(Double16)

    @test DoubleFloat(one(Double64)) === one(Double64)
    @test DoubleFloat(one(Double32)) === one(Double32)
    @test DoubleFloat(one(Double16)) === one(Double16)

    @test DoubleFloat(1.0) === one(Double64)
    @test DoubleFloat(1.0f0) === one(Double32)
    @test DoubleFloat(Float16(1.0)) === one(Double16)

    @test ComplexDF64(1, 1) === ComplexDF64(1.0, 1.0)
    @test ComplexDF32(1, 1) === ComplexDF32(1.0f0, 1.0f0)
    @test ComplexDF16(1, 1) === ComplexDF16(Float16(1.0), Float16(1.0))
    @test ComplexDF64(1//1, -1//1) === ComplexDF64(1.0, -1.0)
    @test ComplexDF32(1//1, -1//1) === ComplexDF32(1.0f0, -1.0f0)
    @test ComplexDF16(1//1, -1//1) === ComplexDF16(Float16(1.0), -Float16(1.0))
end

@testset "Double16 midpoint inputs" begin
    midpoint = 1 // Int64(2)^25
    offset = 3 // Int64(2)^50
    tiny = nextfloat(Float16(0))
    for source in (identity, BigFloat), sign in (-1, 1)
        @test Double16(source(sign * (midpoint - offset))) === Double16(sign * Float16(0))
        @test Double16(source(sign * midpoint)) === Double16(sign * Float16(0))
        @test Double16(source(sign * (midpoint + offset))) === Double16(sign * tiny)
        @test Double16(source(sign * (1 + midpoint + offset))) === Double16(sign * Float16(1), sign * tiny)
        almost_overflow = source(sign * (65520 - 1 // Int64(2)^39))
        @test HI(Double16(almost_overflow)) === sign * floatmax(Float16)
        @test Double16(source(sign * 65520 // 1)) === Double16(sign * Float16(Inf))
    end
end

@testset "Float precision" begin
    for (T, bits, digits) in ((Double16, 22, 6), (Double32, 48, 14), (Double64, 106, 31), (GPUDouble32, 48, 14))
        @test precision(T) == precision(T(1)) == bits
        @test precision(T; base = 10) == precision(T(1); base = 10) == digits
    end
end

@testset "Double16 with lower ambient precision" begin
    a, b = setprecision(BigFloat, 256) do
        (-BigFloat(65520) + big"0x1p-80", -big"0x1p-25" - big"0x1p-90")
    end
    setprecision(BigFloat, 32) do
        @test isfinite(Double16(a))
        @test HI(Double16(a)) === -floatmax(Float16)
        @test Double16(b) === Double16(-nextfloat(Float16(0)))
    end
end

@testset "Exact BigFloat conversion preserves thread precision" begin
    x = Double64(1, nextfloat(0.0))
    expected = setprecision(BigFloat, 1200) do
        BigFloat(1) + BigFloat(nextfloat(0.0))
    end
    before = precision(BigFloat)
    jobs = map(1:2) do _
        Threads.@spawn begin
            exact = true
            for _ in 1:5000
                exact &= BigFloat(x) == expected
            end
            (exact, precision(BigFloat))
        end
    end
    @test fetch.(jobs) == fill((true, before), 2)
    @test precision(BigFloat) == before
end

@testset "Int128" begin
    a = 3503844571120554610950
    @test Int128(Double64(a)) == a
    @test Int128(Double32(a)) == 3503844571120553426944
end

@testset "intraconstruct" begin
    @test Double64(Double32(1)) === Double64(1)
    @test Double64(Double16(1)) === Double64(1)
    @test Double32(Double16(1)) === Double32(1)

    @test Double64(1.0) === Double64(1)
    @test Double64(1.0f0) === Double64(1)
    @test Double64(Float16(1.0)) === Double64(1)

    @test Double32(1.0) === Double32(1)
    @test Double32(1.0f0) === Double32(1)
    @test Double32(Float16(1.0)) === Double32(1)

    @test Double16(1.0) == Double16(1)
    @test Double16(1.0f0) == Double16(1)
    @test Double16(Float16(1.0)) == Double16(1)

    @test Double64(Int64(1)) === Double64(1.0)
    @test Double32(Int64(1)) === Double32(1.0)
    @test Double16(Int64(1)) === Double16(1.0)

    @test Double64(Int32(1)) === Double64(1.0)
    @test Double32(Int32(1)) === Double32(1.0)
    @test Double16(Int32(1)) === Double16(1.0)
end

@testset "GPUDouble32 host rules (ruling D3)" begin
    x = GPUDouble32(1.5f0)
    # convert is exact or throws, as for Double32; the constructor and the
    # rounding functions saturate and never throw.
    @test convert(Int, GPUDouble32(2f0)) === 2
    @test convert(Int32, GPUDouble32(-7)) === Int32(-7)
    @test convert(Int64, GPUDouble32(Int64(2)^40 + 1)) === Int64(2)^40 + 1
    @test_throws InexactError convert(Int, x)
    @test_throws InexactError convert(Int8, GPUDouble32(300f0))
    @test_throws InexactError convert(UInt8, GPUDouble32(-1f0))
    @test_throws InexactError convert(Int, GPUDouble32(Inf32))
    @test_throws InexactError convert(Int, GPUDouble32(NaN32))
    @test_throws InexactError (v = Int[0]; v[1] = x)
    @test Int(x) === 1 && trunc(Int, x) === 1 && round(Int, x) === 2
    @test Int8(GPUDouble32(300f0)) === Int8(127)
    # Every float converts to the carrier through Double32, and back.
    third = GPUDouble32(Double32(1) / 3)
    for v in (0.1, Float16(0.1), big"0.1", Float128(1) / 10, Double64(1) / 10, Double16(1) / 10)
        @test GPUDouble32(v) === GPUDouble32(Double32(v))
        @test convert(GPUDouble32, v) === GPUDouble32(v)
        @test typeof(v)(third) == typeof(v)(Double32(third))
        @test convert(typeof(v), third) == typeof(v)(third)
    end
    # A Float64 operand is rounded to the carrier, on either side.
    for op in (+, -, *, /)
        @test op(third, 0.1) === op(third, GPUDouble32(0.1))
        @test op(0.1, third) === op(GPUDouble32(0.1), third)
    end
    for v in (big"0.1", Float128(1) / 10)
        @test third + v === third + GPUDouble32(v) && v * third === GPUDouble32(v) * third
    end
    # Comparison is exact, so that it agrees with `hash`.
    @test (third < 0.5) && (0.5 > third) && GPUDouble32(0.5) == 0.5
    for v in (0.1, big"0.1", Float128(1) / 10)
        @test GPUDouble32(v) != v && (GPUDouble32(v) < v) == (Double32(v) < v)
    end
    @test [third, 0.5] isa Vector{GPUDouble32}
    for (S, R) in ((Float16, GPUDouble32), (Float32, GPUDouble32), (Float64, GPUDouble32),
                   (Double16, GPUDouble32), (Double32, GPUDouble32), (Double64, Double64),
                   (Float128, GPUDouble32), (BigFloat, GPUDouble32))
        @test promote_type(GPUDouble32, S) === R && promote_type(S, GPUDouble32) === R
        @test typeof(third + S(1)) === R && typeof(S(1) + third) === R
    end
    # No method of `promote`: one would invalidate its compiled callers.
    @test which(promote, Tuple{GPUDouble32,Float64}).module === Base
    @test x + 1 === GPUDouble32(2.5f0) && x * 2f0 === GPUDouble32(3f0)

    @test Double64(Int16(1)) === Double64(1.0)
    @test Double32(Int16(1)) === Double32(1.0)
    @test Double16(Int16(1)) === Double16(1.0)
end

@testset "words are given as two arguments, not as a tuple" begin
    tup = (1.0e3, 1.0e-2)
    @test_throws MethodError Double64(tup)
    @test_throws MethodError DoubleFloat(tup)
    @test_throws MethodError convert(Double64, tup)
    @test Double64(tup...) == DoubleFloat(Float64(HI(tup)), Float64(LO(tup)))
    @test Double32(tup...) == DoubleFloat(Float32(HI(tup)), Float32(LO(tup)))
    @test Double16(tup...) == DoubleFloat(Float16(HI(tup)), Float16(LO(tup)))
    # Two integers do not choose a word type.
    @test_throws MethodError DoubleFloat(1, 2)
    @test Double64(1, 2) == 3
end

@testset "tuple deconstruct" begin
    tup = (1.0e3, 1.0e-2)
    @test HI(tup) == tup[1]
    @test LO(tup) == tup[2]
    @test HILO(tup) == tup
end

@testset "a complex Float128 with an imaginary part is not a real pair" begin
    for T in (Double64, Double32, Double16)
        @test T(Quadmath.ComplexF128(1.5, 0)) === T(1.5)
        @test_throws InexactError T(Quadmath.ComplexF128(1, 2))
    end
end

@testset "clamp is Base's" begin
    for T in (Double64, Double32, Double16)
        F = typeof(HI(one(T)))
        x = T(0.3)
        @test (@inferred clamp(x, F(0), F(1))) === x
        @test (@inferred clamp(F(0.5), T(0), T(1))) === T(F(0.5))
        @test (@inferred clamp(T(5), 1, 2)) === T(2)
        @test (@inferred clamp(T(-5), T(1), T(2))) === T(1)
        @test isnan(clamp(T(NaN), T(0), T(1))) && isnan(clamp(T(NaN), F(0), F(1))) && isnan(clamp(T(NaN), 0, 1))
        @test eltype(clamp.(T[0.25, 3, -2], F(0), F(1))) === T
        @test clamp.(T[0.25, 3, -2], F(0), F(1)) == T[0.25, 1, 0]
    end
end

@testset "rand draws p bits for each word from the integer stream" begin
    for (T, U, shift) in ((Double64, UInt64, 11), (Double32, UInt32, 8), (Double16, UInt16, 5))
        F = typeof(HI(one(T)))
        p = precision(F)
        a, b = Xoshiro(2024), Xoshiro(2024)
        wrong = 0
        for _ in 1:4096
            x = rand(a, T)
            exact = big(rand(b, U) >>> shift) / big(2)^p + big(rand(b, U) >>> shift) / big(2)^(2p)
            wrong += !(big(x) == exact && iscanonical(x) && 0 <= x < 1)
        end
        @test wrong == 0
        @test rand(Xoshiro(1), T, 5) isa Vector{T}
        @test rand(Xoshiro(1), Complex{T}) isa Complex{T}
    end
end
