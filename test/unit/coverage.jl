@testset "convert" begin
    one = 1
    bf = BigFloat(pi)
    df = Double64(bf)
    sqrt2 = sqrt(2.0)

    @test BigFloat(df) == convert(BigFloat, df)
    @test Double64(bf) == convert(Double64, bf)

    @test Double32(sqrt2) == convert(Double32, sqrt2)
    @test Double64(sqrt2) == convert(Double64, sqrt2)

    @test one == convert(Int, Double64(1))
    @test BigInt(one) == convert(BigInt, Double32(1))
    @test Double16(1) == convert(Double16, BigInt(1))

    # Measured inside a function: before Julia 1.12 `@allocated` at top
    # level counts the box that holds the result.
    convert_allocations(::Type{T}, x) where {T} = @allocated convert(T, x)
    x = rand()
    @test convert(Double64, x) isa Double64
    convert_allocations(Double64, x)
    @test convert_allocations(Double64, x) == 0

    x32 = rand(Float32)
    convert_allocations(Double64, x32)
    @test convert_allocations(Double64, x32) == 0

    z = rand(ComplexF64)
    @test convert(ComplexDF64, z) isa ComplexDF64
    convert_allocations(ComplexDF64, z)
    @test convert_allocations(ComplexDF64, z) == 0
end # convert

@testset "construct $T" for T in (Double16, Double32, Double64)
    i5 = 5
    five = T(5)

    @test Int64(i5) == Int64(five)
    @test Int32(i5) == Int32(five)
    @test Int16(i5) == Int16(five)
    @test Float64(i5) == Float64(five)
    @test Float32(i5) == Float32(five)
    @test Float16(i5) == Float16(five)
    @test five == T(BigFloat(i5))
    @test five == T(BigInt(i5))

    @test five == T(five)
    @test five == T(T(five))
end

@testset "maxintfloat $T" for T in (Double16, Double32, Double64)
    @test isinteger(maxintfloat(T))

    # Previous integer is representable, next integer is not
    @test maxintfloat(T) == (maxintfloat(T) - one(T)) + one(T)
    @test maxintfloat(T) != (maxintfloat(T) + one(T)) - one(T)
end

@testset "predicates $T" for T in (Double16, Double32, Double64)
    @test iszero(zero(T))
    @test isone(one(T))
    @test ispositive(one(T))
    @test isnegative(-one(T))

    @test isinf(T(Inf))
    @test isposinf(T(Inf))
    @test isneginf(T(-Inf))
    @test isnan(T(NaN))

    @test isinteger(one(T))
end # predicates

@testset "double $T" for T in (Double16, Double32, Double64)
    @test HI(one(T)) == one(T)
    @test LO(one(T)) == zero(T)
    @test HILO(one(T)) == (one(T), zero(T))

    sqrt2 = sqrt(T(2))
    hi, lo = sqrt2.hi, sqrt2.lo
    hilo = HILO(sqrt2)

    @test HI(sqrt2) == hi
    @test LO(sqrt2) == lo
    @test HILO(sqrt2) == (hi, lo)

    @test HI(hilo) == hi
    @test LO(hilo) == lo
    @test HILO(hilo) == hilo
end # Double

@testset "compare $T" for T in (Double16, Double32, Double64)
    one = 1
    fp1 = T(1)
    two = 2.0
    fp2 = T(2)
    sqrt2 = sqrt(T(2))
    sqrt5 = sqrt(T(5))

    @test isequal(sqrt2, sqrt2)
    @test isless(sqrt2, sqrt5)

    @test sqrt5 != two
    @test two != sqrt5
    @test two == fp2
    @test fp2 == two
    @test two < sqrt5
    @test !(sqrt5 < two)
    @test two <= sqrt5
    @test !(sqrt5 <= two)
    @test !(two > sqrt5)
    @test sqrt5 > two
    @test !(two >= sqrt5)
    @test sqrt5 >= two

    @test sqrt5 != one
    @test one != sqrt5
    @test fp1 == one
    @test one == fp1
    @test one < sqrt5
    @test !(sqrt5 < one)
    @test one <= sqrt5
    @test !(sqrt5 <= one)
    @test !(one > sqrt5)
    @test sqrt5 > one
    @test !(one >= sqrt5)
    @test sqrt5 >= one

    @test sqrt2 == sqrt2
    @test sqrt2 >= sqrt2
    @test sqrt2 <= sqrt2
    @test !(sqrt2 != sqrt2)
    @test !(sqrt2 > sqrt2)
    @test !(sqrt2 < sqrt2)

    @test !(sqrt2 == sqrt5)
    @test !(sqrt2 >= sqrt5)
    @test sqrt2 <= sqrt5
    @test sqrt2 != sqrt5
    @test !(sqrt2 > sqrt5)
    @test sqrt2 < sqrt5

    @test !(fp2 == sqrt5)
    @test !(fp2 >= sqrt5)
    @test fp2 <= sqrt5
    @test fp2 != sqrt5
    @test !(fp2 > sqrt5)
    @test fp2 < sqrt5

    @test !(sqrt5 == fp2)
    @test !(sqrt5 <= fp2)
    @test sqrt5 >= fp2
    @test sqrt5 != fp2
    @test !(sqrt5 < fp2)
    @test sqrt5 > fp2

    @test !(two == sqrt5)
    @test !(two >= sqrt5)
    @test two <= sqrt5
    @test two != sqrt5
    @test !(two > sqrt5)
    @test two < sqrt5

    @test !(sqrt5 == two)
    @test !(sqrt5 <= two)
    @test sqrt5 >= two
    @test sqrt5 != two
    @test !(sqrt5 < two)
    @test sqrt5 > two
end # compare

@testset "eps $T" for T in (Double16, Double32, Double64)
    fp2 = T(2)
    sqrt2 = sqrt(T(2))

    @test eps(fp2) >= DoubleFloats.ulp(fp2)
    @test eps(sqrt2) >= DoubleFloats.ulp(sqrt2)

    @test nextfloat(fp2) > fp2
    @test nextfloat(sqrt2) > sqrt2

    @test prevfloat(fp2) < fp2
    @test prevfloat(sqrt2) < sqrt2

    @test nextfloat(-fp2) > -fp2
    @test nextfloat(-sqrt2) > -sqrt2

    @test prevfloat(-fp2) < -fp2
    @test prevfloat(-sqrt2) < -sqrt2

    @test nextfloat(fp2, 2) > fp2
    @test nextfloat(sqrt2, 2) > sqrt2

    @test nextfloat(fp2, 3) > nextfloat(fp2, 2)
    @test prevfloat(fp2, 3) < prevfloat(fp2, 2)
end

#=
@testset "random Double16" begin
    rng = Random.MersenneTwister()
    Random.seed!(rng, 1103)
    T = Float16
    DT = DoubleFloat{T}
    # first make sure we don't throw when sample(T) is 0
    a = rand(rng,DT,2^(precision(T)+2))

    # This takes a few seconds.
    # a = rand(rng,DT,2^(precision(DT)+2))
    # @test_broken count(a .== zero(T)) > 0
end
=#
@testset "Float stepping at boundaries" begin
    for (T, F) in ((Double16, Float16), (Double32, Float32), (Double64, Float64))
        @test nextfloat(T(-Inf)) === -floatmax(T)
        @test prevfloat(T(Inf), 1) === floatmax(T)
        @test nextfloat(T(-Inf), 1) === -floatmax(T)
        @test nextfloat(T(Inf), -1) === floatmax(T)
        @test nextfloat(T(Inf), typemax(Int)) === T(Inf)
        @test nextfloat(T(-Inf), typemin(Int)) === T(-Inf)
        low = eps(F) / F(8)
        tiny = nextfloat(zero(F))
        boundary = ldexp(floatmin(F), 1)
        @test nextfloat(T(-tiny)) === -zero(T)
        @test prevfloat(T(tiny)) === zero(T)
        cases = (
            T(-Inf),
            T(Inf),
            T(-0.0),
            T(0),
            T(-tiny),
            T(tiny),
            T(floatmin(F)),
            T(-floatmin(F)),
            T(prevfloat(boundary)),
            T(boundary),
            T(-prevfloat(boundary)),
            T(-boundary),
            T(1),
            T(1, prevfloat(low)),
            T(1, -nextfloat(low)),
            T(1, -nextfloat(zero(F))),
        )
        for x in cases, n in (0, 1, 2, 5, 33), step in (nextfloat, prevfloat)
            y = x
            for _ in 1:n
                y = step(y)
            end
            @test step(x, n) === y
            opposite = step === nextfloat ? prevfloat : nextfloat
            @test opposite(x, -n) === y
        end
    end
    x = Double64(1.0, 0x1p-55)
    @test HILO(nextfloat(x, 1_000_000)) === (1.0, nextfloat(LO(x), 1_000_000))
    @test nextfloat(zero(Double64), 1_000_000) === Double64(nextfloat(0.0, 1_000_000))
    @test prevfloat(zero(Double64), 1_000_000) === Double64(prevfloat(0.0, 1_000_000))
    @test DoubleFloats._high_word_step_count(0.0, Int64(1) << 53, true) == Int64(1) << 53
    for n in (Int16(2), UInt32(2), big(2))
        @test nextfloat(x, n) === nextfloat(nextfloat(x))
        @test prevfloat(x, n) === prevfloat(prevfloat(x))
    end
    above_int = big(typemax(Int)) + 1
    @test nextfloat(Double64(Inf), above_int) === Double64(Inf)
    @test nextfloat(Double64(-Inf), -above_int) === Double64(-Inf)
end

@testset "Counted stepping agrees with the first step in flush mode" begin
    x = Double32(1.0f0, nextfloat(0.0f0))
    n = Int(reinterpret(UInt32, floatmin(Float32)))
    old_mode = Base.get_zero_subnormals()
    try
        if Base.set_zero_subnormals(true)
            @test nextfloat(x, n) === nextfloat(nextfloat(x), n - 1)
        end
    finally
        Base.set_zero_subnormals(old_mode)
    end
end

@testset "Significand at special values and binade boundaries" begin
    for F in (Float16, Float32, Float64)
        for w in (zero(F), -zero(F), F(Inf), F(-Inf), F(NaN))
            x = DoubleFloat(w)
            @test isequal(significand(x), x)
            @test_throws DomainError exponent(x)
        end
        x = DoubleFloat(one(F), -eps(F) / F(8))
        @test exponent(x) == -1
        @test significand(x) === ldexp(x, 1)
    end
end
