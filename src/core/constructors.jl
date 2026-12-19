# Construction of a pair from one real value. The result is the normalized
# pair nearest to the value: the high word is the value rounded to nearest
# and the low word is the exact remainder rounded to nearest. There is one
# method for each kind of argument, and each forms the remainder exactly in
# the argument's own arithmetic.

# The pair for a finite high word `hi = RN(x)` and `lo = RN(x - hi)`.
# The two words are normalized already unless the remainder is exactly half
# a unit of `hi`; then the sum rounds to the even neighbour. At the top of
# the range that sum would overflow although `x` is below the overflow
# threshold (the remainder was rounded up to the half unit), and the nearest
# pair has the largest high word and the low word next below.
@inline function _nearest_pair(::Type{F}, hi::F, lo::F) where {F<:IEEEFloat}
    iszero(lo) && return unsafe_double(F, hi, zero(F))
    s = hi + lo
    isfinite(s) || return unsafe_double(F, hi, copysign(prevfloat(abs(lo)), lo))
    return unsafe_double(F, s, lo - (s - hi))
end

"""
    _round_to(F, hi, lo)

The value `hi + lo` of a normalized pair of a wider type, rounded to
nearest in `F`. Rounding `hi` alone is right unless `hi` lies exactly
midway between two values of `F`; the low word then decides.
"""
@inline function _round_to(::Type{F}, hi::W, lo::W) where {F<:IEEEFloat,W<:IEEEFloat}
    r = F(hi)
    # Where `r` is a normal number, `hi` is a midpoint of `F` exactly when
    # the bits of its significand that `F` drops are a one followed by
    # zeros. That is one integer test, and it fails for nearly every input.
    (_rounds_alone(F, hi, r) | iszero(hi)) && return r
    return _round_to_edge(F, hi, lo, r)
end
# Whether rounding `hi` alone is certainly right: `F(hi)` is normal and `hi`
# is not a midpoint of `F`.
@inline function _rounds_alone(::Type{F}, hi::W, r::F) where {F<:IEEEFloat,W<:IEEEFloat}
    dropped = reinterpret(Unsigned, hi) & _dropped_bits(F, W)
    return (dropped != _half_dropped(F, W)) & (abs(r) >= floatmin(F)) & isfinite(r)
end
@inline _dropped_bits(::Type{F}, ::Type{W}) where {F,W} = (one(_uinttype(W)) << (precision(W) - precision(F))) - one(_uinttype(W))
@inline _half_dropped(::Type{F}, ::Type{W}) where {F,W} = one(_uinttype(W)) << (precision(W) - precision(F) - 1)

# Midpoints, the subnormal range of `F`, and the overflow threshold.
@noinline function _round_to_edge(::Type{F}, hi::W, lo::W, r::F) where {F<:IEEEFloat,W<:IEEEFloat}
    iszero(lo) | !isfinite(hi) && return r
    if !isfinite(r)
        # `hi` is at or beyond the overflow threshold of `F`. Exactly at it,
        # a low word of the opposite sign leaves the value below.
        top = W(floatmax(F)) + W(eps(floatmax(F))) / 2
        return (abs(hi) == top) & (signbit(lo) != signbit(hi)) ? copysign(floatmax(F), r) : r
    end
    d = hi - W(r)                                  # exact
    iszero(d) && return r
    n = d > 0 ? nextfloat(r) : prevfloat(r)
    # `hi` is midway between `r` and `n`, and `lo` lies on the side of `n`.
    return (W(n) - hi == d) & (signbit(lo) == signbit(d)) ? n : r
end

DoubleFloat{F}(x::DoubleFloat{F}) where {F<:IEEEFloat} = x
DoubleFloat(x::DoubleFloat) = x

DoubleFloat{F}(x::F) where {F<:IEEEFloat} = unsafe_double(F, x, zero(F))
DoubleFloat(x::F) where {F<:IEEEFloat} = DoubleFloat{F}(x)

# A machine float of another width. A narrower one is a word; a wider one
# leaves a remainder that the wider type holds exactly.
@inline function DoubleFloat{F}(x::W) where {F<:IEEEFloat,W<:IEEEFloat}
    hi = F(x)
    (precision(W) <= precision(F)) | !isfinite(hi) && return unsafe_double(F, hi, zero(F))
    return _nearest_pair(F, hi, F(x - W(hi)))
end

DoubleFloat{F}(x::Bool) where {F<:IEEEFloat} = unsafe_double(F, F(x), zero(F))

@inline function DoubleFloat{F}(x::Integer) where {F<:IEEEFloat}
    hi = F(x)
    # An integer below 2^p in magnitude is a word. The rest is kept out of
    # line so that this common case stays small where it is inlined.
    abs(hi) < maxintfloat(F) && return unsafe_double(F, hi, zero(F))
    return _from_wide_integer(F, x, hi)
end
@noinline function _from_wide_integer(::Type{F}, x::Integer, hi::F) where {F<:IEEEFloat}
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    return _nearest_pair(F, hi, F(_exact_diff(x, hi)))
end
# `x - hi` with no rounding. For an integer of at most 64 bits the high word
# is below 2^127 in magnitude, so both terms are exact in `Int128`.
@inline _exact_diff(x::Base.BitInteger64, hi::IEEEFloat) = Int128(x) - Int128(hi)
_exact_diff(x::Integer, hi::IEEEFloat) = BigInt(x) - BigInt(hi)

# A 64-bit integer is the sum of two 32-bit parts, each a `Float64`, and the
# error-free sum of those is the pair.
@inline function DoubleFloat{Float64}(x::Union{Int64,UInt64})
    hi, lo = two_sum(Float64(x >> 32) * 4294967296.0, Float64(x % UInt32))
    return unsafe_double(Float64, hi, lo)
end

# The integer type whose values the word type of the same size holds.
DoubleFloat(x::Int64) = DoubleFloat{Float64}(x)
DoubleFloat(x::Int32) = DoubleFloat{Float32}(x)
DoubleFloat(x::Int16) = DoubleFloat{Float16}(x)

@inline _nearest_word(::Type{F}, x::BigFloat) where {F<:IEEEFloat} = F(x, RoundNearest)
@inline _nearest_word(::Type{F}, x::Rational{BigInt}) where {F<:IEEEFloat} = F(x)

@static if VERSION < v"1.11"
    # Older Julia can misround BigFloat and Rational inputs to Float16.
    # Every half-precision midpoint is exact in Float64. Only when the
    # Float64 approximation lands on one does the original input decide.
    _nearest_word(::Type{Float16}, x::BigFloat) = _nearest_half(Float64(x, RoundNearest), x)

    function _nearest_word(::Type{Float16}, x::Rational{BigInt})
        # Every midpoint is a multiple of 2^-25. Use the exact quotient
        # on that grid and place any remainder halfway to the next point.
        # The resulting Float64 lies on the correct side of every midpoint.
        negative = x < 0
        abs(x) >= 65520 && return negative ? Float16(-Inf) : Float16(Inf)
        steps, remainder = divrem(abs(numerator(x)) << 25, denominator(x))
        approx = ldexp(Float64(steps) + (iszero(remainder) ? 0.0 : 0.5), -25)
        return _nearest_half(negative ? -approx : approx)
    end

    function _nearest_half(approx::Float64, x = approx)
        a = abs(approx)
        negative = signbit(approx)
        rounded = Float16(a)
        overflow_midpoint = Float64(floatmax(Float16)) + Float64(eps(floatmax(Float16))) / 2
        if a == overflow_midpoint
            below = negative ? x > -overflow_midpoint : x < overflow_midpoint
            rounded = below ? floatmax(Float16) : Float16(Inf)
        elseif !isfinite(rounded) && a < overflow_midpoint
            rounded = floatmax(Float16)
        elseif isfinite(rounded) && a != Float64(rounded)
            lo = a < Float64(rounded) ? prevfloat(rounded) : rounded
            hi = a < Float64(rounded) ? rounded : nextfloat(rounded)
            midpoint = isinf(hi) ? overflow_midpoint : (Float64(lo) + Float64(hi)) / 2
            if a < midpoint
                rounded = lo
            elseif a > midpoint
                rounded = hi
            else
                side = negative ? cmp(-midpoint, x) : cmp(x, midpoint)
                rounded = side < 0 ? lo : side > 0 ? hi : rounded
            end
        end
        return copysign(rounded, Float16(approx))
    end
end

function DoubleFloat{F}(x::BigFloat) where {F<:IEEEFloat}
    hi = _nearest_word(F, x)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    # Subtract at the input precision and round the exact residual to
    # the low word. Allocate one MPFR result with explicit precision.
    remainder = BigFloat(; precision = precision(x))
    ccall((:mpfr_sub_d, Base.MPFR.libmpfr), Cint,
        (Ref{BigFloat}, Ref{BigFloat}, Cdouble, Base.MPFR.MPFRRoundingMode),
        remainder,
        x,
        _mpfr_word(hi),
        Base.MPFR.MPFRRoundNearest,
    )
    lo = _nearest_word(F, remainder)
    return _nearest_pair(F, hi, lo)
end

# Widen subnormal words from their stored bits so flushing hardware
# cannot turn them into zero on the way to MPFR.
@inline _mpfr_word(x::Float64) = x
@inline function _mpfr_word(x::Float16)
    bits = reinterpret(UInt16, x)
    mag = bits & 0x7fff
    raw = Float64(mag & 0x03ff) * 0x1p-24
    signed = reinterpret(Float64, reinterpret(UInt64, raw) | (UInt64(bits & 0x8000) << 48))
    return ifelse(mag < 0x0400, signed, Float64(x))
end
@inline function _mpfr_word(x::Float32)
    bits = reinterpret(UInt32, x)
    mag = bits & 0x7fffffff
    raw = Float64(mag & 0x007fffff) * 0x1p-149
    signed = reinterpret(Float64, reinterpret(UInt64, raw) | (UInt64(bits & 0x80000000) << 32))
    return ifelse(mag < 0x00800000, signed, Float64(x))
end

# Use the same Rational{I} signature as Base's AbstractFloat constructor.
function DoubleFloat{F}(x::Rational{I}) where {F<:IEEEFloat,I}
    r = Rational{BigInt}(x)
    hi = _nearest_word(F, r)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    return _nearest_pair(F, hi, _nearest_word(F, r - Rational{BigInt}(hi)))
end

# 4p + 64 bits: twice the precision of the pair, and a margin against a
# value that lies close to the midpoint of two pairs.
DoubleFloat{F}(x::Irrational) where {F<:IEEEFloat} =
    DoubleFloat{F}(BigFloat(x; precision = 4 * precision(F) + 64))

# Another AbstractIrrational need only convert to BigFloat at the precision
# in effect, so the precision is set around the conversion, as Base does.
DoubleFloat{F}(x::AbstractIrrational) where {F<:IEEEFloat} =
    DoubleFloat{F}(setprecision(() -> BigFloat(x)::BigFloat, BigFloat, 4 * precision(F) + 64))

# Any other real number, through its own conversion and subtraction.
function DoubleFloat{F}(x::Real) where {F<:IEEEFloat}
    hi = F(x)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    return _nearest_pair(F, hi, F(x - hi))
end

# From a pair of another width. A wider type holds both words exactly. A
# narrower one takes the value rounded to its word as the high word, and
# what is left, formed exactly in the wider type and rounded, as the low
# word.
@inline function DoubleFloat{F}(x::DoubleFloat{W}) where {F<:IEEEFloat,W<:IEEEFloat}
    if W === Float32 && F === Float64
        hi, lo = HILO(x)
        # One cold path keeps subnormal words even in flushing mode.
        if ((_word_magnitude_bits(hi) >= 0x00800000) | iszero(_word_magnitude_bits(hi))) &
           ((_word_magnitude_bits(lo) >= 0x00800000) | iszero(_word_magnitude_bits(lo)))
            return unsafe_double(F, _normalize_widened_words(Float64(hi), Float64(lo))...)
        end
        return unsafe_double(F, _normalize_widened_words(_mpfr_word(hi), _mpfr_word(lo))...)
    end
    precision(W) <= precision(F) && return DoubleFloat{F}(F(HI(x)), F(LO(x)))
    if W === Float64 && F === Float32
        z = _narrow_pair_fast(HI(x), LO(x))
        z === nothing || return z
    end
    isfinite(HI(x)) || return unsafe_double(F, F(HI(x)), zero(F))
    hi = _round_to(F, HI(x), LO(x))
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    d = HI(x) - W(hi)                              # exact
    # The remainder `d + LO(x)`. Rounded once in `W`, it rounds again to `F`
    # as the exact remainder does unless it falls on a midpoint of `F`;
    # only then is the part the first rounding lost needed.
    a = d + LO(x)
    lo = F(a)
    (_rounds_alone(F, a, lo) | iszero(a)) && return _nearest_pair(F, hi, lo)
    a, b = two_sum(d, LO(x))
    return _nearest_pair(F, hi, _round_to(F, a, b))
end

# The common narrowing of a Float64 pair to a Float32 pair, without a branch
# before the end. It computes what the general method below computes, and
# returns `nothing` where that method takes a rare path: a high word that is
# a midpoint of Float32, a subnormal or overflowing result, a remainder that
# does not round to the same Float32 word on its own, or a sum that overflows.
@inline function _narrow_pair_fast(h::Float64, l::Float64)
    r = Float32(h)
    ok = _rounds_alone(Float32, h, r)
    a = (h - Float64(r)) + l
    lo = Float32(a)
    ok &= _rounds_alone(Float32, a, lo) | iszero(a)
    s = r + lo
    ok &= isfinite(s)
    zero_lo = iszero(lo)
    ok || return nothing
    return unsafe_double(Float32, ifelse(zero_lo, r, s), ifelse(zero_lo, 0.0f0, lo - (s - r)))
end

Complex{DoubleFloat{F}}(x::AbstractIrrational) where {F<:IEEEFloat} = Complex(DoubleFloat{F}(x))

@inline function _normalize_widened_words(h::Float64, l::Float64)
    s, e = two_hilo_sum_(h, l)
    return ifelse(iszero(l) | !isfinite(h), h, s),
           ifelse(iszero(l), l, ifelse(isfinite(h) & isfinite(s), e, 0.0))
end
