# Promotion: a pair with any other real gives the pair; two pairs give the wider.

@testset "promotion" begin
    table = [
        (Double64, Float64, Double64),
        (Double64, Float32, Double64),
        (Double64, Float16, Double64),
        (Double64, Int64, Double64),
        (Double64, Rational{Int}, Double64),
        (Double64, BigFloat, Double64),
        (Double64, BigInt, Double64),
        (Double64, Bool, Double64),
        (Double32, Float32, Double32),
        (Double32, Float16, Double32),
        (Double32, Float64, Double32),
        (Double32, Int64, Double32),
        (Double32, BigFloat, Double32),
        (Double16, Float16, Double16),
        (Double16, Float32, Double16),
        (Double16, Float64, Double16),
        (Double16, Int64, Double16),
        (Double16, BigFloat, Double16),
        (Double64, Double32, Double64),
        (Double64, Double16, Double64),
        (Double32, Double16, Double32),
    ]
    for (A, B, R) in table
        property(string("promote/", A, " with ", B, " gives ", R)) do
            promote_type(A, B) === R && promote_type(B, A) === R
        end
    end
    property("promote/Double64 with an Irrational") do
        typeof(Double64(1) + pi) === Double64 && typeof(pi * Double32(1)) === Double32
    end
    property("promote/a pair with Float128 gives the pair") do
        all(T -> promote_type(T, Quadmath.Float128) === T && promote_type(Quadmath.Float128, T) === T, (Double64, Double32, Double16))
    end
    property("promote/the other operand is converted to the pair") do
        all((Double64, Double32, Double16)) do T
            x = T(1) / 3
            all((0.1, big"0.1", Quadmath.Float128(1) / 10)) do v
                sameword(x + v, x + T(v)) && sameword(v + x, T(v) + x) && sameword(x * v, x * T(v)) &&
                    sameword(v / x, T(v) / x) && sameword(x - v, x - T(v))
            end
        end
    end
    property("promote/comparison with another float is exact") do
        all((Double64, Double32, Double16)) do T
            all((0.1, big"0.1", Quadmath.Float128(1) / 10)) do v
                x = T(v)
                (x == v) == (big(x) == big(v)) && (x < v) == (big(x) < big(v)) &&
                    (v <= x) == (big(v) <= big(x)) && T(0.5) == typeof(v)(0.5)
            end
        end
    end
    property("promote/arithmetic follows the table") do
        typeof(Double32(1) + 1.0) === Double32 &&
            typeof(Double16(1) * 1.0f0) === Double16 &&
            typeof(big"1.0" * Double32(1)) === Double32 &&
            typeof(Double64(1) + 1.0f0) === Double64
    end
    property("promote/complex") do
        typeof(ComplexDF64(1, 2) + 1.0) === ComplexDF64 && typeof(Double64(1) + (1.0 + 2.0im)) === ComplexDF64
    end
end
