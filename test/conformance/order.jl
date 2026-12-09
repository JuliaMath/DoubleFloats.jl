# P-ORD: ==, <, <=, isequal, isless, and hash agree with exact values.

@testset "order" begin
    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)
        xs = ordervalues(T)
        pairs = [(a, b) for a in xs for b in xs]

        property("order/==/" * name) do
            all(((a, b),) -> (a == b) === refeq(a, b), pairs)
        end
        property("order/!=/" * name) do
            all(((a, b),) -> (a != b) === !refeq(a, b), pairs)
        end
        property("order/</" * name) do
            all(((a, b),) -> (a < b) === reflt(a, b), pairs)
        end
        property("order/<=/" * name) do
            all(((a, b),) -> (a <= b) === (reflt(a, b) || refeq(a, b)), pairs)
        end
        property("order/isequal/" * name) do
            all(((a, b),) -> isequal(a, b) === refisequal(a, b), pairs)
        end
        property("order/isless/" * name) do
            all(((a, b),) -> isless(a, b) === refisless(a, b), pairs)
        end
        property("order/NaN is not equal to itself/" * name) do
            T(F(NaN)) != T(F(NaN))
        end
        property("order/sort/" * name) do
            v = T[1, F(NaN), 0, -1, F(Inf), F(-0.0), F(-Inf)]
            s = sort(v)
            issorted(s; lt = isless) &&
                isnan(last(s)) &&
                HI(first(s)) == F(-Inf) &&
                signbit(HI(s[3])) &&
                !signbit(HI(s[4]))
        end
        property("order/minimum and maximum/" * name) do
            v = T[3, 1, 2]
            minimum(v) == 1 && maximum(v) == 3
        end
        property("order/hash follows isequal/" * name) do
            all(((a, b),) -> !isequal(a, b) || hash(a) == hash(b), pairs)
        end

        # Against other number types, on exact values.
        others = Any[
            0.0,
            -0.0,
            1.0,
            -1.0,
            0.5,
            1 / 3,
            Inf,
            -Inf,
            NaN,
            1.0f0,
            Float32(1) / 3,
            0,
            1,
            -1,
            2,
            typemax(Int64),
            big(1),
            big(1) / 3,
            big(1.0) + big(2.0) ^ -100,
            1 // 3,
            1 // 2,
            -1 // 1,
            big(1) // big(3),
        ]
        mixed = [(a, y) for a in xs for y in others]
        property("order/mixed ==/" * name) do
            all(((a, y),) -> (a == y) === refeq(a, y) && (y == a) === refeq(y, a), mixed)
        end
        property("order/mixed </" * name) do
            all(((a, y),) -> (a < y) === reflt(a, y) && (y < a) === reflt(y, a), mixed)
        end
        property("order/mixed <=/" * name) do
            all(((a, y),) -> (a <= y) === (reflt(a, y) || refeq(a, y)), mixed)
        end
        property("order/pairs of different widths compare exactly/" * name) do
            all(CONFORMANCE_TYPES) do S
                ys = ordervalues(S)
                all(Iterators.product(xs, ys)) do (a, y)
                    actual = (a == y, a < y, a <= y, isequal(a, y), isless(a, y))
                    expected = (refeq(a, y), reflt(a, y), reflt(a, y) || refeq(a, y), refisequal(a, y), refisless(a, y))
                    actual == expected && return true
                    @info "Different-width pair comparison failed" T S left = HILO(a) right = HILO(y) actual expected
                    return false
                end
            end
        end
        property("order/a machine number no pair of this type holds/" * name) do
            ys = Any[0.1, 1 / 3, prevfloat(1.0), nextfloat(1.0), Float32(1) / 3, typemax(Int64), typemin(Int64), typemax(UInt64),
                     Int128(2)^106 + 1, -(Int128(2)^100), big(2)^300 + 1, 5.0e-324, floatmax(Float64), true]
            all((a == y) === refeq(a, y) && (y == a) === refeq(y, a) && (a < y) === reflt(a, y) && (y < a) === reflt(y, a) &&
                (a <= y) === (reflt(a, y) || refeq(a, y)) && (y <= a) === (reflt(y, a) || refeq(y, a)) for a in xs for y in ys)
        end
        property("order/comparison with a machine number does not allocate/" * name) do
            x = words(T, 1, eps(F) / 4)
            f1(x) = x == 1
            f2(x) = x < 0.5
            f3(x, y) = x <= y
            f1(x); f2(x); f3(x, 0.1); f3(x, 7)
            (@allocated f1(x)) == 0 && (@allocated f2(x)) == 0 && (@allocated f3(x, 0.1)) == 0 && (@allocated f3(x, 7)) == 0
        end
        property("order/a third is not 1//3/" * name) do
            T(1) / 3 != 1 // 3
        end
        property("order/hash equals that of an equal Float64/" * name) do
            all(y -> hash(T(y)) == hash(y), F[0, 1, -1, 0.5, 3, F(1) / 3, F(Inf), F(-Inf)])
        end
        property("order/hash equals that of an equal BigFloat/" * name) do
            x = words(T, 1, eps(F) / 4)
            b = BigFloat(HI(x); precision = 256) + BigFloat(LO(x); precision = 256)
            x == b && hash(x) == hash(b)
        end
        property("order/Dict lookup by an equal Float64/" * name) do
            d = Dict(F(0.5) => 1)
            haskey(d, T(F(0.5))) && get(Dict(T(F(0.5)) => 2), F(0.5), 0) == 2
        end
        property("order/Set merges equal values of two types/" * name) do
            length(Set(Any[F(0.5), T(F(0.5))])) == 1
        end
        property("order/unique/" * name) do
            length(unique(T[1, 1, 2, F(NaN), F(NaN)])) == 3
        end
    end
end

@testset "Ordering with tied heads and special values" begin
    for (T, F, U) in ((Double32, Float32, UInt32), (Double64, Float64, UInt64))
        step = eps(F) / 4
        nan = reinterpret(U, F(NaN))
        nan1, nan2 = T(reinterpret(F, nan | U(1))), T(-reinterpret(F, nan | U(2)))
        lowneg, lozero, lowpos = T(one(F), -step), T(one(F)), T(one(F), step)
        cases = [T(-Inf), T(-one(F)), T(-zero(F)), T(zero(F)),
            lowneg, lozero, lowpos, T(Inf), nan2, nan1]
        for i in eachindex(cases), j in eachindex(cases)
            expected = i < j && !isnan(cases[i])
            @test isless(cases[i], cases[j]) == expected
            @test Base.Order.lt(Base.Order.Forward, cases[i], cases[j]) == expected
        end
        input = cases[[9, 5, 8, 3, 10, 7, 1, 6, 4, 2]]
        @test reinterpret(U, sort(input)) == reinterpret(U, cases)
        @test reinterpret(U, sort!(copy(input))) == reinterpret(U, cases)
        @test reinterpret(U, input[sortperm(input)]) == reinterpret(U, cases)
    end
end

@testset "Hash of a pair with a nonzero low word" begin
    for F in (Float16, Float32)
        x = DoubleFloat(one(F), eps(F) / F(8))
        for equal in (Float64(x), Double64(x), BigFloat(x), Rational(x))
            @test isequal(x, equal)
            @test hash(x) == hash(equal)
            @test Dict(x => :found)[equal] === :found
        end
    end
    sparse = Double32(1.0f0, nextfloat(0.0f0))
    @test sparse != Float64(sparse)
    @test hash(sparse) == hash(BigFloat(sparse)) == hash(Rational(sparse))
end
