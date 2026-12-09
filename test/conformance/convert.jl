# Conversion out: exact, correctly rounded, or an error.

@testset "conversion" begin
    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)

        property("convert/narrower machine float is correctly rounded/" * name) do
            all(CONFORMANCE_TYPES) do S
                precision(wordof(S)) > precision(F) || return true
                all(x -> F(x) === nearestword(F, exact(x)), narrowingcases(S, F))
            end
        end
        property("convert/narrower pair is the nearest pair/" * name) do
            all(CONFORMANCE_TYPES) do S
                precision(wordof(S)) > precision(F) || return true
                all(x -> sameword(T(x), nearestpair(T, exact(x))), narrowingcases(S, F))
            end
        end
        property("convert/own word type is the high word/" * name) do
            x = words(T, F(1) / 3, eps(F(1) / 3) / 4)
            F(x) === HI(x) && convert(F, x) === HI(x)
        end
        property("convert/wider machine float is correctly rounded/" * name) do
            x = words(T, F(1) / 3, eps(F(1) / 3) / 4)
            all(W -> precision(W) <= precision(F) || W(x) === nearestword(W, exact(x)), (Float16, Float32, Float64))
        end
        property("convert/Int64 of an integer value/" * name) do
            Int64(T(3)) === Int64(3) && Int64(T(-4)) === Int64(-4)
        end
        property("convert/abstract integer conversion and colon ranges/" * name) do
            convert(Integer, T(3)) === 3 &&
                throws(() -> Integer(T(F(1.5))), InexactError) &&
                throws(() -> Integer(T(F(Inf))), InexactError) &&
                collect(T(0):T(3)) == T[0, 1, 2, 3] &&
                collect(T(3):T(-2):T(0)) == T[3, 1] &&
                isempty(T(2):T(1)) &&
                (F !== Float64 || (
                    Integer(T(typemax(Int))) === typemax(Int) &&
                    Integer(T(typemin(Int))) === typemin(Int) &&
                    Integer(T(big(2)^90 + 1)) == big(2)^90 + 1
                ))
        end
        property("convert/Int64 of a fraction throws InexactError/" * name) do
            throws(() -> Int64(T(F(2.5))), InexactError)
        end
        property("convert/convert(Int, x) of a fraction throws InexactError/" * name) do
            throws(() -> convert(Int, T(F(2.5))), InexactError)
        end
        property("convert/Int64 out of range throws InexactError/" * name) do
            F === Float16 || throws(() -> Int64(T(F(2))^70), InexactError)
        end
        property("convert/Int64 of NaN and Inf throws InexactError/" * name) do
            throws(() -> Int64(T(F(NaN))), InexactError) && throws(() -> Int64(T(F(Inf))), InexactError)
        end
        property("convert/integer conversion at the limits of the type/" * name) do
            F === Float16 && return throws(() -> UInt8(T(256)), InexactError) && UInt8(T(255)) === 0xff && Int8(T(-128)) === Int8(-128)
            two63 = T(F(2))^63
            throws(() -> Int64(two63), InexactError) &&
                Int64(-two63) === typemin(Int64) &&
                throws(() -> Int64(-two63 - 1), InexactError) &&
                UInt64(two63) === UInt64(2)^63 &&
                throws(() -> UInt64(T(-1)), InexactError) &&
                throws(() -> UInt8(T(256)), InexactError) &&
                Int128(T(F(2))^100) === Int128(2)^100 &&
                throws(() -> Int128(T(F(2))^127), InexactError) &&
                (F !== Float64 || (Int64(two63 - 1) === typemax(Int64) && BigInt(T(F(2))^200 + 1) == big(2)^200 + 1)) &&
                throws(() -> BigInt(T(F(2.5))), InexactError) &&
                Bool(T(1)) === true && Bool(T(0)) === false && throws(() -> Bool(T(2)), InexactError)
        end
        property("convert/rounding to an integer type/" * name) do
            x = T(F(-2.5))
            round(Int, x) === -2 && trunc(Int32, x) === Int32(-2) && floor(Int8, x) === Int8(-3) && ceil(BigInt, x) == -2 &&
                round(Int, x, RoundNearestTiesAway) === -3 && floor(Integer, x) === -3 &&
                throws(() -> round(Int8, T(F(1000))), InexactError)
        end
        property("convert/typemax(Int64) round trip/" * name) do
            F !== Float64 || Int64(T(typemax(Int64))) === typemax(Int64)
        end
        property("convert/trunc, floor, ceil to Int/" * name) do
            x = T(F(2.5))
            trunc(Int, x) == 2 && floor(Int, x) == 2 && ceil(Int, x) == 3
        end
        property("convert/round to Int rounds ties to even/" * name) do
            round(Int, T(F(2.5))) == 2 && round(Int, T(F(3.5))) == 4 && round(Int, T(F(-2.5))) == -2
        end
        property("convert/round rounds ties to even/" * name) do
            round(T(F(2.5))) == 2 && round(T(F(3.5))) == 4 && round(T(F(0.5))) == 0
        end
        property("convert/the word type, correctly rounded/" * name) do
            x = words(T, 1, eps(F) / 4)
            F(x) === F(1) && F(words(T, 1, -eps(F) / 8)) === F(1)
        end
        property("convert/Float64 of a pair/" * name) do
            Float64(T(F(0.5))) === 0.5
        end
        property("convert/BigInt of an integer value/" * name) do
            BigInt(T(12)) == 12
        end
        property("convert/rationalize finds 1//3/" * name) do
            rationalize(T(1) / 3) == 1 // 3
        end
        property("convert/rationalize honours tol/" * name) do
            rationalize(T(F(0.333)); tol = 0.01) == 1 // 3
        end
        property("convert/modf splits exactly, with the signs Base gives/" * name) do
            xs = filter(x -> isfinite(HI(x)), ordervalues(T))
            append!(
                xs,
                [
                    words(T, 3, -eps(F)),
                    words(T, -3, eps(F)),
                    T(F(2.5)),
                    T(F(-2.5)),
                    T(F(-0.25)),
                    words(T, F(2)^precision(F), 0.25),
                ],
            )
            all(xs) do x
                f, i = modf(x)
                exact(f) + exact(i) == exact(x) &&
                    isinteger(exact(i)) &&
                    abs(exact(f)) < 1 &&
                    signbit(HI(f)) == signbit(HI(x)) &&
                    signbit(HI(i)) == signbit(HI(x))
            end
        end
        property("convert/modf of non-finite values/" * name) do
            f, i = modf(T(F(Inf)))
            g, j = modf(T(F(-Inf)))
            iszero(f) &&
                !signbit(HI(f)) &&
                i == Inf &&
                iszero(g) &&
                signbit(HI(g)) &&
                j == -Inf &&
                all(isnan, modf(T(F(NaN))))
        end
        property("convert/Bool/" * name) do
            Bool(T(1)) === true && Bool(T(0)) === false && throws(() -> Bool(T(2)), InexactError)
        end
        property("convert/widen/" * name) do
            widen(T) === (F === Float64 ? BigFloat : F === Float32 ? Double64 : Double32)
        end
    end
end

@testset "Machine conversion preserves signed zeros" begin
    for F in (Float16, Float32, Float64), G in (Float16, Float32, Float64), sign in (1, -1)
        word = copysign(zero(F), sign)
        @test G(DoubleFloat(word)) === copysign(zero(G), sign)
    end
    @test Float64(Double32(nextfloat(0.0f0))) === Float64(nextfloat(0.0f0))
end

@testset "BigFloat conversion preserves stored subnormals of $F" for F in (Float16, Float32, Float64)
    tiny = nextfloat(zero(F))
    pairs = (DoubleFloat(tiny), DoubleFloat(-tiny), DoubleFloat(one(F), tiny), DoubleFloat(one(F), -tiny))
    references = setprecision(BigFloat, 1200) do
        map(pairs) do x
            BigFloat(HI(x)) + BigFloat(LO(x))
        end
    end
    @test map(BigFloat, pairs) == references
    old_mode = Base.get_zero_subnormals()
    try
        if Base.set_zero_subnormals(true)
            @test map(BigFloat, pairs) == references
            @test map(x -> BigFloat(x; precision = 1200), pairs) == references
            if F === Float16
                @test Float32(pairs[1]) === Float32(0x1p-24)
                @test Float64(pairs[3]) === 1.0 + 0x1p-24
            elseif F === Float32
                @test Float64(pairs[1]) === 0x1p-149
                @test map(x -> BigFloat(Double64(x)), pairs) == references
            end
        end
    finally
        Base.set_zero_subnormals(old_mode)
    end
end

@testset "BigFloat conversion at explicit precision" begin
    x = Double64(1.0, 0x1p-53)
    reference = BigFloat(1) + BigFloat(0x1p-53)
    for p in (53, 54, 128)
        result = BigFloat(x; precision = p)
        @test precision(result) == p
        @test result == BigFloat(reference; precision = p)
    end
    setrounding(BigFloat, RoundUp) do
        @test BigFloat(x; precision = 53) == BigFloat(reference; precision = 53)
    end
    @test signbit(BigFloat(-zero(Double64); precision = 32))
    @test BigFloat(Double64(Inf); precision = 32) == Inf
end
