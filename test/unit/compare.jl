i2 = 2
f2 = 2.0
d2 = Double64(2.0)
b2 = BigFloat(2)
r2 = 2//1
i3 = 3
f3 = 3.0
d3 = Double64(3.0)
b3 = BigFloat(3)
r3 = 3//1
p0 = Double64(0.0)
n0 = Double64(-0.0)

small = Double64(0.25*eps(1.0))
gt1 = one(Double64) + small
lt1 = one(Double64) - small

@testset "compare" begin
    @test d2 == d2
    @test d2 != d3
    @test d2 < d3
    @test d2 <= d3
    @test d3 > d2
    @test d3 >= d2
    @test isless(d2, d3)
    @test isequal(d2, d2)

    @test d2 == i2
    @test d2 != i3
    @test d2 < i3
    @test d2 <= i3
    @test d3 > i2
    @test d3 >= i2
    @test isless(d2, i3)
    @test isequal(d2, i2)

    @test i2 == d2
    @test i2 != d3
    @test i2 < d3
    @test i2 <= d3
    @test i3 > d2
    @test i3 >= d2
    @test isless(i2, d3)
    @test isequal(i2, d2)

    @test d2 == f2
    @test d2 != f3
    @test d2 < f3
    @test d2 <= f3
    @test d3 > f2
    @test d3 >= f2
    @test isless(d2, f3)
    @test isequal(d2, f2)

    @test f2 == d2
    @test f2 != d3
    @test f2 < d3
    @test f2 <= d3
    @test f3 > d2
    @test f3 >= d2
    @test isless(f2, d3)
    @test isequal(f2, d2)

    @test d2 == b2
    @test d2 != b3
    @test d2 < b3
    @test d2 <= b3
    @test d3 > b2
    @test d3 >= b2
    @test isless(d2, b3)
    @test isequal(d2, b2)

    @test b2 == d2
    @test b2 != d3
    @test b2 < d3
    @test b2 <= d3
    @test b3 > d2
    @test b3 >= d2
    @test isless(b2, d3)
    @test isequal(b2, d2)

    @test d2 == r2
    @test d2 != r3
    @test d2 < r3
    @test d2 <= r3
    @test d3 > r2
    @test d3 >= r2
    @test isless(d2, r3)
    @test isequal(d2, r2)

    @test r2 == d2
    @test r2 != d3
    @test r2 < d3
    @test r2 <= d3
    @test r3 > d2
    @test r3 >= d2
    @test isless(r2, d3)
    @test isequal(r2, d2)
end

@testset "a pair is not compared with a tuple of words" begin
    @test d2 != HILO(d2)
    @test_throws MethodError d2 < HILO(d3)
end

@testset "compare issue 49" begin
    @test gt1 > 1.0
    @test !(gt1 < 1.0)
    @test lt1 < 1.0
    @test !(lt1 > 1.0)
end

@testset "compare zeros" begin
    @test !(p0 === n0)
    @test p0 == n0

    @test p0 <= n0
    @test n0 <= p0
    @test !(p0 < n0)
    @test !(n0 < p0)

    @test p0 >= n0
    @test n0 >= p0
    @test !(p0 > n0)
    @test !(n0 > p0)
    @test !(p0 != n0)
end

@testset "hash of a pair with a low word equals the hash of its value" begin
    g = SplitMix64(57)
    setprecision(BigFloat, 2400) do
        for T in (Double64, Double32, Double16)
            F = typeof(HI(one(T)))
            p = precision(F)
            wrong = 0
            for _ in 1:20_000
                hi = F(ldexp(1 + unitfloat!(g), round(Int, 16 * unitfloat!(g)) - 8))
                gap = (p, p + 1, p + 5, 60, 69, 70, 71, 72, 90)[1 + floor(Int, 9 * unitfloat!(g))]
                lo = F(ldexp(1 + unitfloat!(g), exponent(hi) - gap - 1))
                (iszero(lo) || abs(lo) > eps(hi) / 2) && continue
                x = T(hi, unitfloat!(g) < 0.5 ? lo : -lo)
                x = unitfloat!(g) < 0.5 ? x : -x
                h = UInt(floor(unitfloat!(g) * 2.0^40))
                wrong += hash(x, h) != hash(big(x), h) || hash(x, h) != hash(Rational{BigInt}(big(x)), h)
            end
            @test wrong == 0
            tiny = nextfloat(zero(F))
            for x in (T(1) + T(tiny), T(1) - T(tiny), T(floatmin(F)) + T(tiny), T(floatmax(F)) - T(1), T(pi), -T(pi), T(1) / 3)
                @test hash(x) == hash(big(x))
            end
        end
    end
    # Base.decompose reports the sign apart from a non-negative numerator.
    @test Base.decompose(-1.5)[1] > 0 && Base.decompose(-1.5)[3] == -1
    @test hash(Double32(1) / 3) == hash(Double64(Double32(1) / 3))
    # Measured inside a function: before Julia 1.12 `@allocated` at top
    # level counts the box that holds the result.
    hashes(x) = hash(x, UInt(1))
    hash_allocations(x) = @allocated hashes(x)
    x = Double64(pi)
    hash_allocations(x)
    @test hash_allocations(x) == 0
end
