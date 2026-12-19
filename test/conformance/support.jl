# Properties of the Base contract (planning/apothecary.md §3 to §5, §9).
#
# Each property has a key. A key listed in broken.txt names a property the
# package does not yet satisfy: its test is recorded as broken, not failed. A
# fix removes the key in the same commit; a listed property that starts to
# pass is reported as an error, so the list cannot go stale. A stage of the
# 2.0 plan is complete when its keys are gone from the list.
#
# To rebuild the list from the present behaviour:
#
#     CONFORMANCE_RECORD=1 julia --project=. test/runtests.jl

const CONFORMANCE_BROKEN = Set(filter(!isempty, readlines(joinpath(@__DIR__, "broken.txt"))))
const CONFORMANCE_RECORD = get(ENV, "CONFORMANCE_RECORD", "") == "1"
const CONFORMANCE_FAILED = String[]

function property(f, key::AbstractString)
    # Some of the defects under test change the global BigFloat precision.
    # Restore it, so that one property cannot disturb the tests that follow.
    saved = precision(BigFloat)
    result = try
        f()
    catch err
        err
    finally
        setprecision(BigFloat, saved)
    end
    if CONFORMANCE_RECORD
        result === true || push!(CONFORMANCE_FAILED, key)
        return @test true
    end
    broken = key in CONFORMANCE_BROKEN
    (result === true) == broken &&
        println("conformance: ", key, broken ? " now holds; remove it from broken.txt" : " fails")
    return @test result === true broken = broken
end

# Whether calling `f` throws an exception of type `E`.
function throws(f, E)
    try
        f()
    catch err
        return err isa E
    end
    return false
end

const CONFORMANCE_TYPES = (Double64, Double32, Double16)
typename(::Type{DoubleFloat{F}}) where {F} = string("Double", 8 * sizeof(F))
wordof(::Type{DoubleFloat{F}}) where {F} = F

# A pair built from its words and satisfying hi == RN(hi + lo), whatever the
# public constructor does with its arguments.
function words(::Type{T}, hi, lo) where {T}
    F = wordof(T)
    x = T(F(hi))
    iszero(lo) && return x
    y = T(F(hi), F(lo))
    @assert HI(y) + LO(y) == HI(y) "not a normalized pair"
    return y
end

# The exact value of a finite pair.
exact(x::DoubleFloat) = Rational{BigInt}(HI(x)) + Rational{BigInt}(LO(x))
exact(x::Union{AbstractFloat,Integer,Rational}) = Rational{BigInt}(x)

# What ==, <, isequal, isless must return, from exact values.
isnanlike(x) = x isa DoubleFloat ? isnan(HI(x)) : (x isa AbstractFloat && isnan(x))
isinflike(x) = x isa DoubleFloat ? isinf(HI(x)) : (x isa AbstractFloat && isinf(x))
negative(x) = x isa DoubleFloat ? signbit(HI(x)) : signbit(x)
# Position on the extended real line: -Inf, finite, +Inf.
rank(x) = isinflike(x) ? (negative(x) ? -1 : 1) : 0

function refeq(a, b)
    (isnanlike(a) || isnanlike(b)) && return false
    rank(a) == rank(b) || return false
    return rank(a) != 0 || exact(a) == exact(b)
end
function reflt(a, b)
    (isnanlike(a) || isnanlike(b)) && return false
    rank(a) != rank(b) && return rank(a) < rank(b)
    return rank(a) == 0 && exact(a) < exact(b)
end
refisequal(a, b) =
    isnanlike(a) || isnanlike(b) ? (isnanlike(a) && isnanlike(b)) : (refeq(a, b) && negative(a) == negative(b))
function refisless(a, b)
    isnanlike(a) && return false
    isnanlike(b) && return true
    reflt(a, b) && return true
    return refeq(a, b) && negative(a) && !negative(b)      # -0.0 before 0.0
end

# Values that exercise the order: zeros, neighbours, extremes, non-finite.
function ordervalues(::Type{T}) where {T}
    F = wordof(T)
    third = words(T, F(1) / 3, 0)
    xs = T[
        words(T, 0, 0),
        words(T, -0.0, 0),
        words(T, 1, 0),
        words(T, -1, 0),
        words(T, 1, eps(F) / 4),
        words(T, 1, -eps(F) / 8),
        words(T, 1, eps(F) / 8),
        words(T, F(1) / 3, eps(F(1) / 3) / 4),
        third,
        words(T, 2, 0),
        words(T, 0.5, 0),
        words(T, floatmax(F), 0),
        words(T, -floatmax(F), 0),
        words(T, floatmin(F), 0),
        words(T, nextfloat(zero(F)), 0),
        T(F(Inf)),
        T(F(-Inf)),
        T(F(NaN)),
    ]
    push!(xs, floatmax(T) * 2)           # the other stored form of infinity
    return xs
end

# The normalized pair nearest to an exact value: the high word is the value
# rounded to nearest, the low word is the remainder rounded to nearest, and
# the two words pass through the normalizing constructor. 4096 bits are far
# more than any value used here needs to round as the exact value does.
function nearestpair(::Type{T}, r::Rational{BigInt}) where {T}
    F = wordof(T)
    hi = nearestword(F, r)
    isfinite(hi) || return T(hi)
    lo = nearestword(F, r - Rational{BigInt}(hi))
    iszero(lo) && return T(hi)             # a remainder that underflows is a zero low word, stored as +0
    # Below the overflow threshold the remainder can round up to half a unit
    # of the largest word; the nearest pair then has the low word next below.
    isfinite(hi + lo) || return T(hi, copysign(prevfloat(abs(lo)), lo))
    return T(hi, lo)
end
sameword(x::T, y::T) where {T<:DoubleFloat} = HI(x) === HI(y) && LO(x) === LO(y)

# An irrational that implements only what Base asks of an AbstractIrrational:
# conversion to BigFloat at the precision in effect.
struct SquareRootOfTwo <: AbstractIrrational end
Base.BigFloat(::SquareRootOfTwo) = sqrt(BigFloat(2))

# Rationals with numerator and denominator of about `bits` bits, spread over
# a few binades around one, from the suite's own generator.
function widerationals(n, bits; seed = 0x5eed)
    g = SplitMix64(seed)
    wide() = (v = big(1); for _ in 1:cld(bits, 64); v = (v << 64) | next!(g); end; v)
    return [(-1)^(next!(g) & 1) * (wide() // wide()) * (big(2) // 1)^(Int(next!(g) % 21) - 10) for _ in 1:n]
end

# A value correctly rounded to a machine float.
nearestword(::Type{F}, r::Rational{BigInt}) where {F} = F(BigFloat(r; precision = 4096))

# Compare exact distances to adjacent half words on Julia versions whose
# BigFloat conversion can misround. Positive half words are ordered by bits.
@static if VERSION < v"1.11"
    function nearestword(::Type{Float16}, r::Rational{BigInt})
        a = abs(r)
        a >= 65520 && return r < 0 ? Float16(-Inf) : Float16(Inf)
        lo, hi = 0, Int(reinterpret(UInt16, floatmax(Float16)))
        while lo < hi
            mid = (lo + hi + 1) ÷ 2
            word = reinterpret(Float16, UInt16(mid))
            if Rational{BigInt}(word) <= a
                lo = mid
            else
                hi = mid - 1
            end
        end
        word = reinterpret(Float16, UInt16(lo))
        if word < floatmax(Float16)
            upper = nextfloat(word)
            down = a - Rational{BigInt}(word)
            up = Rational{BigInt}(upper) - a
            (up < down || (up == down && isodd(lo))) && (word = upper)
        end
        return r < 0 ? -word : word
    end
end

# Pairs of a wider type chosen to try a narrower word type `F`: high words
# on and beside the midpoints of `F`, low words of both signs and zero;
# both sides of the overflow threshold of `F`; values that round to
# subnormal words of `F` and to zero; and random values.
function narrowingcases(::Type{S}, ::Type{F}) where {S,F}
    W = wordof(S)
    g = SplitMix64(0x9a770)
    xs = S[]
    lows(h) = (zero(W), eps(h) / 4, -eps(h) / 4, eps(h) / 2^20, -eps(h) / 2^20, eps(h) / 2, -eps(h) / 2)
    add(h) = isfinite(h) && for l in lows(h); push!(xs, S(h, l)); end
    for _ in 1:150
        f = F((unitfloat!(g) + 0.5) * 2.0^(Int(next!(g) % 17) - 8)) * (isodd(next!(g)) ? 1 : -1)
        mid = W(f) + W(eps(f)) / 2                       # exact in W: a midpoint of F
        for h in (mid, nextfloat(mid), prevfloat(mid), W(f), W(unitfloat!(g) + 0.5) * W(f))
            add(h)
        end
    end
    top = W(floatmax(F)) + W(eps(floatmax(F))) / 2        # at and above this, F overflows
    tiny = W(nextfloat(zero(F)))
    for h in (top, prevfloat(top), nextfloat(top), -top, W(floatmax(F)), 2top,
              tiny, tiny / 2, nextfloat(tiny / 2), prevfloat(tiny / 2), 3tiny / 2, tiny / 4, -tiny / 2, 1000tiny + tiny / 2)
        add(h)
    end
    return xs
end
