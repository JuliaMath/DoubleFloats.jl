# The value: one invariant, exact construction, exact views.

function integer_constructor_allocations(::Type{T}, n::Int64) where {T}
    T(n)
    return @allocated T(n)
end

@testset "construction" begin
    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)
        normalized(x) = !isfinite(HI(x)) || HI(x) + LO(x) == HI(x)

        property("construct/pair constructor normalizes/" * name) do
            x = T(F(1), F(1))
            normalized(x) && x == 2
        end
        property("construct/pair constructor keeps a normalized pair/" * name) do
            x = T(F(1), eps(F) / 4)
            HI(x) === F(1) && LO(x) === eps(F) / 4
        end
        property("construct/untyped pair constructor normalizes/" * name) do
            normalized(DoubleFloat(F(1), F(1)))
        end
        property("construct/non-finite pair has a zero low word/" * name) do
            x = T(F(Inf), F(Inf))
            isinf(x) &&
                iszero(LO(x)) &&
                T(F(Inf), F(-Inf)) == Inf &&
                T(F(Inf), F(NaN)) == Inf &&
                isnan(T(F(NaN), F(1))) &&
                isinf(T(floatmax(F), floatmax(F)))
        end
        property("construct/pair constructor keeps signed zeros/" * name) do
            x = T(F(-0.0), F(0.0))
            y = T(F(1), F(-0.0))
            signbit(HI(x)) && HI(y) === F(1) && signbit(LO(y)) && signbit(HI(DoubleFloat(F(-0.0), F(0.0))))
        end
        property("construct/isnormalized exists/" * name) do
            DoubleFloats.isnormalized(T(F(1), eps(F) / 4)) && DoubleFloats.isnormalized(T(F(Inf)))
        end
        property("construct/results are normalized/" * name) do
            xs = filter(x -> isfinite(HI(x)), ordervalues(T))
            all(normalized, [f(a, b) for f in (+, -, *) for a in xs for b in xs])
        end
        property("construct/from the word type/" * name) do
            x = T(F(1) / 3)
            HI(x) === F(1) / 3 && iszero(LO(x))
        end
        property("construct/from Float64 is exact where it fits/" * name) do
            F === Float16 || T(1 / 3) == (F === Float64 ? 1 / 3 : exact(T(1 / 3)) == exact(1 / 3) ? 1 / 3 : T(1 / 3))
        end
        property("construct/small integers are exact/" * name) do
            all(n -> exact(T(n)) == n, (-7, 0, 1, 255, 1000))
        end
        property("construct/integers wider than a word are exact/" * name) do
            n = Int64(2)^(precision(F) + 5) + 1
            F === Float16 ? exact(T(Int64(2)^15 + 1)) == 2^15 + 1 : exact(T(n)) == n
        end
        property("construct/typemax(Int64) is exact/" * name) do
            F !== Float64 || exact(T(typemax(Int64))) == typemax(Int64)
        end
        property("construct/2^62 + 1 is exact/" * name) do
            F !== Float64 || exact(T(2^62 + 1)) == big(2)^62 + 1
        end
        property("construct/from BigFloat is correctly rounded/" * name) do
            b = big(1) / 3
            x = T(b)
            normalized(x) &&
                HI(x) == F(b) &&
                abs(exact(x) - Rational{BigInt}(b)) <= Rational{BigInt}(eps(HI(x))) * eps(F)
        end
        property("construct/from Rational/" * name) do
            x = T(1 // 3)
            normalized(x) && HI(x) == F(1) / 3 && !iszero(LO(x))
        end
        property("construct/from an Irrational/" * name) do
            x = T(pi)
            normalized(x) && HI(x) == F(pi) && !iszero(LO(x))
        end
        property("construct/from a wide Rational is the nearest pair/" * name) do
            all(r -> sameword(T(r), nearestpair(T, r)), widerationals(200, 200))
        end
        property("construct/from a Rational of machine integers is the nearest pair/" * name) do
            rs = (Int64(2)^62 + 1) // (Int64(2)^61 + 3), 1 // 3, -(Int64(2)^55 + 1) // 7, (Int64(2)^60 + 1) // Int64(2)^58
            all(r -> sameword(T(r), nearestpair(T, Rational{BigInt}(r))), rs)
        end
        property("construct/from a wide BigFloat is the nearest pair/" * name) do
            bs = [BigFloat(r; precision = 300) for r in widerationals(200, 200; seed = 0xb16)]
            all(b -> sameword(T(b), nearestpair(T, Rational{BigInt}(b))), bs)
        end
        property("construct/from an Irrational is the nearest pair/" * name) do
            all(c -> sameword(T(c), nearestpair(T, Rational{BigInt}(BigFloat(c; precision = 1024)))), (pi, MathConstants.e, MathConstants.golden))
        end
        property("construct/from another AbstractIrrational is the nearest pair/" * name) do
            c = SquareRootOfTwo()
            r = nearestpair(T, Rational{BigInt}(sqrt(BigFloat(2; precision = 1024))))
            sameword(T(c), r) &&
                sameword(convert(T, c), r) &&
                sameword(real(Complex{T}(c)), r) &&
                sameword(T(1) * c, r)
        end
        property("construct/from a wide integer is the nearest pair/" * name) do
            ns = (big(2)^200 + 1, -(big(3)^70), Int128(2)^100 + 12345, typemax(Int64), typemin(Int64), typemax(UInt64), Int64(2)^62 + 1)
            F === Float16 || all(n -> sameword(T(n), nearestpair(T, Rational{BigInt}(n))), ns)
        end
        property("construct/from a wider machine float is the nearest pair/" * name) do
            g = SplitMix64(0xf10a7)
            xs = [(unitfloat!(g) - 0.5) * 2.0^(Int(next!(g) % 21) - 10) for _ in 1:500]
            F === Float64 || all(x -> sameword(T(x), nearestpair(T, Rational{BigInt}(x))), xs)
        end
        property("construct/from a narrower pair is exact/" * name) do
            all(CONFORMANCE_TYPES) do S
                sizeof(S) > sizeof(T) && return true
                x = words(S, wordof(S)(1) / 3, eps(wordof(S)(1) / 3) / 4)
                y = T(x)
                normalized(y) && exact(y) == exact(x)
            end
        end
        property("construct/constructed values are normalized/" * name) do
            all(x -> normalized(T(x)), (1 // 3, big(1) / 3, pi, 2^40 + 1, 0.1, 0.1f0, Float16(0.1), big(10)^30, -7 // 11))
        end
        property("construct/from Int64 does not allocate/" * name) do
            integer_constructor_allocations(T, Int64(2)^40 + 1) == 0
        end
        property("construct/just below the overflow threshold is the largest pair/" * name) do
            top = Rational{BigInt}(floatmax(F)) + Rational{BigInt}(eps(floatmax(F))) / 2    # rounds to Inf
            r = top - top / big(2)^200
            want = (floatmax(F), prevfloat(eps(floatmax(F)) / 2))
            HILO(T(r)) === want &&
                HILO(T(-r)) === (-want[1], -want[2]) &&
                HILO(T(BigFloat(r; precision = 400))) === want &&
                isinf(T(top)) &&
                (F === Float64 || HILO(T(prevfloat(Float64(top)))) === want) &&
                HILO(floatmax(T)) === want
        end
        property("construct/nested pair type cannot be named/" * name) do
            throws(() -> DoubleFloat{T}, TypeError)
        end
        property("construct/zero and one/" * name) do
            iszero(zero(T)) && isone(one(T)) && zero(T) + one(T) == 1
        end
        property("construct/BigFloat of a pair is exact/" * name) do
            x = words(T, 1, eps(F) / 4)
            Rational{BigInt}(BigFloat(x)) == exact(x)
        end
        property("construct/Rational of a pair is exact/" * name) do
            x = words(T, F(1) / 3, eps(F(1) / 3) / 4)
            Rational(x) == exact(x)
        end
        property("construct/decompose is exact/" * name) do
            x = words(T, F(1) / 3, eps(F(1) / 3) / 4)
            n, p, s = Base.decompose(x)
            s * n * Rational{BigInt}(2)^p == exact(x)
        end
        property("construct/words round trip through reinterpret/" * name) do
            v = T[words(T, 1, eps(F) / 4), words(T, 2, 0)]
            w = reinterpret(F, v)
            length(w) == 4 && collect(reinterpret(T, collect(w))) == v
        end
    end
end
