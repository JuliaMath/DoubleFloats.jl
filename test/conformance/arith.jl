# Arithmetic on the whole range, judged by exact rational arithmetic.
#
# The grid holds special values, values in the top binade, pairs whose
# product or quotient crosses the overflow threshold, and ordinary values.
# For each pair of operands the exact result decides what must come back:
#
#   an operand is not finite        what the word type's arithmetic gives on
#                                   the high words: an infinity or NaN
#   the result is beyond the overflow threshold    a signed infinity
#   the result is within 8 units of the threshold  the largest pair or infinity
#   the result is finite and in the full-precision range
#                                   a normalized pair within 4 units of it
#   the result is zero              a zero with the sign the word type gives
#
# NaN must never come back for operands whose exact result exists.

unitof(::Type{T}) where {T} = (big(2) // 1)^(2 - 2 * precision(wordof(T)))          # 4u^2
overflowthreshold(::Type{F}) where {F} = Rational{BigInt}(floatmax(F)) + Rational{BigInt}(eps(floatmax(F))) / 2
fullfloor(::Type{F}) where {F} = Rational{BigInt}(HI(DoubleFloats.floatmin_full(DoubleFloat{F})))

include("../support/arithgrid.jl")

# Whether `z` is an acceptable result where the exact result is `r`.
function acceptable(z::T, r::Rational{BigInt}, zerosign::Bool) where {T}
    F = wordof(T)
    B = overflowthreshold(F)
    U = unitof(T)
    isnan(HI(z)) && return false
    if abs(r) >= B * (1 + 8U)
        return isinf(HI(z)) && signbit(HI(z)) == (r < 0)
    elseif abs(r) > B * (1 - 8U)
        return (isinf(HI(z)) || sameword(z, r < 0 ? -floatmax(T) : floatmax(T)) || abs(exact(z) - r) <= 4U * abs(r)) &&
               signbit(HI(z)) == (r < 0)
    elseif iszero(r)
        return iszero(HI(z)) && signbit(HI(z)) == zerosign
    elseif isinf(HI(z))
        return false
    elseif abs(r) >= fullfloor(F)
        return (HI(z) + LO(z) == HI(z)) && abs(exact(z) - r) <= 4U * abs(r)
    else
        # Below the full-precision range: within 4 units and a few of the least subnormal.
        return abs(exact(z) - r) <= 4U * abs(r) + 4 * Rational{BigInt}(nextfloat(zero(F)))
    end
end

function arithproperty(op, ::Type{T}) where {T}
    F = wordof(T)
    xs = arithgrid(T)
    return all(xs) do a
        all(xs) do b
            z = op(a, b)
            w = op(HI(a), HI(b))                             # the word type's answer, for class and for the sign of zero
            if !isfinite(HI(a)) || !isfinite(HI(b)) || (op === (/) && iszero(HI(b)))
                return isnan(w) ? isnan(HI(z)) : (HI(z) === w)
            end
            r = op(exact(a), exact(b))
            acceptable(z, r, signbit(w))
        end
    end
end

@testset "arithmetic on the whole range" begin
    @testset "Double64 division at the fused-path boundaries" begin
        for (xe, ye) in ((-901, -900), (-900, -900), (1000, 1000), (1001, 1000),
                         (600, -400), (600, -401), (-400, 600), (-401, 600))
            x = Double64(ldexp(1.25, xe), ldexp(0x1p-54, xe))
            y = Double64(ldexp(-1.75, ye), ldexp(0x1p-55, ye))
            expected = DoubleFloats.unsafe_double(Float64, DoubleFloats.div_g(HILO(x)..., HILO(y)...)...)
            @test sameword(x / y, expected)
        end
    end

    property("arith/Double64 multiplication order and sign symmetry") do
        x = Double64(0.3989422804014327, -2.49232720227773e-17)
        y = Double64(0.9393727128473789, 3.215573075624323e-17)
        tie = Double64(HI(x), -LO(x))
        symmetric = all((y, tie)) do b
            product = x * b
            product === b * x && product === (-x) * (-b) &&
                -product === (-x) * b && -product === b * (-x) &&
                product === imag(complex(zero(Double64), x) * b)
        end
        grid = filter(isfinite, arithgrid(Double64))
        return symmetric && all(a * b === b * a for a in grid for b in grid)
    end
    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)
        p = precision(F)
        for (opname, op) in (("+", +), ("-", -), ("*", *), ("/", /))
            property("arith/" * opname * " on the whole range/" * name) do
                arithproperty(op, T)
            end
        end
        for (opname, op) in (("+", +), ("-", -), ("*", *), ("/", /))
            property("arith/" * opname * " of a pair and a word on the whole range/" * name) do
                xs = arithgrid(T)
                judge(z, a, b, w) =
                    (!isfinite(HI(a)) || !isfinite(HI(b)) || (op === (/) && iszero(HI(b)))) ?
                    (isnan(w) ? isnan(HI(z)) : HI(z) === w) : acceptable(z, op(exact(a), exact(b)), signbit(w))
                all(xs) do a
                    all(xs) do b
                        hb = T(HI(b))
                        ha = T(HI(a))
                        judge(op(a, HI(b)), a, hb, op(HI(a), HI(b))) && judge(op(HI(a), b), ha, b, op(HI(a), HI(b)))
                    end
                end
            end
        end
        property("arith/an overflowing product is an infinity/" * name) do
            x = T(floatmax(F))
            (x * x) == Inf && (x * -x) == -Inf && isinf(floatmax(T) * T(F(2)))
        end
        property("arith/a finite sum at the top of the range is finite/" * name) do
            a = T(-prevfloat(floatmax(F) / 5), ldexp(F(1), exponent(floatmax(F)) - 2p))
            z = a + T(floatmax(F))
            isfinite(z) && exact(z) == exact(a) + exact(T(floatmax(F)))
        end
        property("arith/floor, ceil, trunc are exact for large values/" * name) do
            F === Float16 && return true                      # its pairs hold no fraction at 2^p
            g = SplitMix64(0xf100 + sizeof(F))
            all(1:400) do _
                e = p + Int(next!(g) % (p - 2))                                  # head in [2^p, 2^(2p-2))
                h = ldexp(F(1 + unitfloat!(g)), e) * (isodd(next!(g)) ? 1 : -1)   # an integer
                l = F((unitfloat!(g) - 0.5) * min(eps(h), F(2)^6))               # with a fraction, either sign
                x = T(h, l)
                r = exact(x)
                all(((f, want),) -> (y = f(x); HI(y) + LO(y) == HI(y) && exact(y) == want),
                    ((floor, floor(BigInt, r)), (ceil, ceil(BigInt, r)), (trunc, trunc(BigInt, r))))
            end
        end
        property("arith/floor, ceil, trunc, round on small values/" * name) do
            vals = F[2.5, -2.5, 3.5, 0.5, -0.5, 1.5, 0.25, -0.75, 7, -7, 0, 1000.5]
            lows = (F(0), eps(F) / 8, -eps(F) / 8)
            all(vals) do v
                all(lows) do l
                    x = T(v, l * max(abs(v), 1))
                    r = exact(x)
                    exact(floor(x)) == floor(BigInt, r) && exact(ceil(x)) == ceil(BigInt, r) &&
                        exact(trunc(x)) == trunc(BigInt, r) && exact(round(x)) == round(BigInt, r, RoundNearest)
                end
            end
        end
        property("arith/rounding keeps the sign of zero/" * name) do
            signbit(HI(floor(T(F(-0.0))))) && signbit(HI(ceil(T(F(-0.5))))) && signbit(HI(trunc(T(F(-0.7))))) &&
                signbit(HI(round(T(F(-0.3))))) && !signbit(HI(round(T(F(0.3)))))
        end
    end
end
