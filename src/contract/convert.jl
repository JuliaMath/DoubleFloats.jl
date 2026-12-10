# Conversion of a pair to a machine float, correctly rounded in every case.
#
#   to its own word type    the high word, which is the value rounded
#   to a wider type         both words are exact there; one addition rounds once
#   to a narrower type      `_round_to`, defined with the constructors

@inline Base.Float64(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float64, x)
@inline Base.Float32(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float32, x)
@inline Base.Float16(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float16, x)

@inline _widen_word(::Type{G}, x) where {G} = G(x)
@inline _widen_word(::Type{G}, x::Float16) where {G<:Union{Float32,Float64}} = G(_mpfr_word(x))
@inline _widen_word(::Type{Float64}, x::Float32) = _mpfr_word(x)

@inline _machine(::Type{F}, x::DoubleFloat{F}) where {F<:IEEEFloat} = HI(x)
@inline function _machine(::Type{G}, x::DoubleFloat{F}) where {G<:IEEEFloat,F<:IEEEFloat}
    hi, lo = HILO(x)
    if precision(G) > precision(F)
        high = _widen_word(G, hi)
        low = _widen_word(G, lo)
        return ifelse(iszero(low), high, high + low)
    end
    return _round_to(G, hi, lo)
end

# Conversion to an integer type is exact or it throws, as for a machine
# float: `Int64(2.5)` is an `InexactError`. Use `round(Int, x)`,
# `trunc(Int, x)`, `floor(Int, x)`, or `ceil(Int, x)` to round first.

@noinline _inexact(::Type{I}, x) where {I} = throw(InexactError(nameof(I), I, x))

# Both words of an integer-valued pair are integers.
@inline _isintegral(x::DoubleFloat) = isfinite(HI(x)) & (trunc(HI(x)) == HI(x)) & (trunc(LO(x)) == LO(x))

function (::Type{I})(x::DoubleFloat{F}) where {I<:Base.BitInteger64,F<:IEEEFloat}
    hi, lo = HILO(x)
    # Past 2^65 in magnitude no integer of 64 bits is near, and below it both
    # words are exact in `Int128`.
    (_isintegral(x) && abs(hi) < 3.7e19) || _inexact(I, x)
    n = Int128(hi) + Int128(lo)
    typemin(I) <= n <= typemax(I) || _inexact(I, x)
    return n % I
end

function (::Type{I})(x::DoubleFloat) where {I<:Union{Int128,UInt128}}
    _isintegral(x) || _inexact(I, x)
    hi, lo = HILO(x)
    if abs(hi) < 0x1p126
        # Both words are integers below 2^126, exact in Int128, as is their sum.
        n128 = Int128(hi) + Int128(lo)
        (I === UInt128 && n128 < 0) && _inexact(I, x)
        return n128 % I
    end
    n = BigInt(hi) + BigInt(lo)
    typemin(I) <= n <= typemax(I) || _inexact(I, x)
    return I(n)
end

function Base.BigInt(x::DoubleFloat)
    _isintegral(x) || _inexact(BigInt, x)
    return BigInt(HI(x)) + BigInt(LO(x))
end

function Base.Integer(x::DoubleFloat)
    if typemin(Int) <= x <= typemax(Int)
        return Int(x)
    end
    return BigInt(x)
end

function Base.Bool(x::DoubleFloat)
    iszero(HI(x)) && return false
    (isone(HI(x)) & iszero(LO(x))) || _inexact(Bool, x)
    return true
end

# The number of bits that hold a pair exactly: from the leading bit of the
# high word to the last bit of the low word, and one more for a carry.
@inline function _exact_precision(x::DoubleFloat{F}) where {F<:IEEEFloat}
    hi, lo = HILO(x)
    (_word_iszero(lo) | _word_iszero(hi) | !isfinite(hi)) && return precision(F)
    high, high_exponent, _ = Base.decompose(hi)
    low, low_exponent, _ = Base.decompose(lo)
    # Allow one carry bit above the high word and use the low word's
    # actual last bit, including when its stored significand is subnormal.
    high_bits = 8 * sizeof(high) - leading_zeros(high)
    return high_exponent + high_bits + 1 - (low_exponent + trailing_zeros(low))
end

@inline _is_binary64_subnormal(::Union{Float16,Float32}) = false
@inline _is_binary64_subnormal(x::Float64) = 0 < _word_magnitude_bits(x) < 0x0010000000000000

@inline function _bigfloat_word(x::IEEEFloat, p)
    _is_binary64_subnormal(x) && return _bigfloat_subnormal(x, p)
    return BigFloat(_mpfr_word(x); precision = p)
end

@noinline function _bigfloat_subnormal(x::Float64, p)
    significand, exponent, sign = Base.decompose(x)
    result = BigFloat(sign * significand; precision = p)
    # Passing the original word as a Cdouble would lose it with DAZ.
    ccall(
        (:mpfr_mul_2si, Base.MPFR.libmpfr),
        Cint,
        (Ref{BigFloat}, Ref{BigFloat}, Clong, Base.MPFR.MPFRRoundingMode),
        result,
        result,
        exponent,
        Base.MPFR.MPFRRoundNearest,
    )
    return result
end

# Set precision on the result so conversions leave the ambient precision alone.
function _exactbig(x::DoubleFloat{F}, min_precision::Integer = precision(BigFloat)) where {F}
    h, l = HILO(x)
    word_bits = precision(F)
    if F === Float16 && min_precision >= 41 && isfinite(h) && !iszero(h)
        return BigFloat(Float64(x); precision = min_precision)
    end
    eh, el = _word_magnitude_bits(h) >> (word_bits-1), _word_magnitude_bits(l) >> (word_bits-1)
    if el > 0 && eh >= el && min_precision >= (Int(eh) - Int(el) + word_bits + 1)
        if F === Float32 && isfinite(h)
            exact = _exact_float64_pair(Float64(h), Float64(l))
            exact === nothing || return BigFloat(exact; precision = min_precision)
        end
        return _bigfloat_pair(h, l, min_precision)
    end
    return _bigfloat_pair(h, l, max(min_precision, _exact_precision(x)))
end

function _bigfloat_pair(hi, lo, p)
    _word_iszero(hi) && !_word_iszero(lo) && return _bigfloat_word(lo, p)
    result = _bigfloat_word(hi, p)
    if isfinite(hi) && !_word_iszero(lo)
        _add_bigfloat_word!(result, lo)
    end
    return result
end

function _add_bigfloat_word!(result, lo)
    if _is_binary64_subnormal(lo)
        term = _bigfloat_subnormal(lo, precision(Float64))
        ccall(
            (:mpfr_add, Base.MPFR.libmpfr),
            Cint,
            (Ref{BigFloat}, Ref{BigFloat}, Ref{BigFloat}, Base.MPFR.MPFRRoundingMode),
            result,
            result,
            term,
            Base.MPFR.MPFRRoundNearest,
        )
    else
        ccall(
            (:mpfr_add_d, Base.MPFR.libmpfr),
            Cint,
            (Ref{BigFloat}, Ref{BigFloat}, Cdouble, Base.MPFR.MPFRRoundingMode),
            result,
            result,
            _mpfr_word(lo),
            Base.MPFR.MPFRRoundNearest,
        )
    end
    return result
end

"""
    BigFloat(x::DoubleFloat; precision)

The value of `x`. With no `precision` the result is exact: it has the
current `BigFloat` precision, or more where the pair needs more. With
`precision` given the exact value is rounded to it once.
"""
function Base.BigFloat(x::DoubleFloat; precision::Union{Integer,Nothing} = nothing)
    precision === nothing && return _exactbig(x)
    hi, lo = HILO(x)
    (_word_iszero(lo) || !isfinite(hi)) && return _bigfloat_word(hi, precision)
    _word_iszero(hi) && return _bigfloat_word(lo, precision)
    required = _exact_precision(x)
    b = _bigfloat_pair(hi, lo, max(precision, required))
    return precision >= required ? b : BigFloat(b; precision = precision)
end

Base.convert(::Type{Double64}, x::Double64) = x
Base.convert(::Type{Double32}, x::Double32) = x
Base.convert(::Type{Double16}, x::Double16) = x

Base.convert(::Type{ComplexDF64}, x::ComplexDF64) = x
Base.convert(::Type{ComplexDF32}, x::ComplexDF32) = x
Base.convert(::Type{ComplexDF16}, x::ComplexDF16) = x




Base.convert(::Type{Complex{Double64}}, x::T) where {T<:AbstractIrrational} = Complex(Double64(x))
Base.convert(::Type{Complex{Double32}}, x::T) where {T<:AbstractIrrational} = Complex(Double32(x))
Base.convert(::Type{Complex{Double16}}, x::T) where {T<:AbstractIrrational} = Complex(Double16(x))

