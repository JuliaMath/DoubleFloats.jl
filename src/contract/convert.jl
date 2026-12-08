# Conversion of a pair to a machine float, correctly rounded in every case.
#
#   to its own word type    the high word, which is the value rounded
#   to a wider type         both words are exact there; one addition rounds once
#   to a narrower type      `_round_to`, defined with the constructors

@inline Base.Float64(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float64, x)
@inline Base.Float32(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float32, x)
@inline Base.Float16(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float16, x)

@inline _machine(::Type{F}, x::DoubleFloat{F}) where {F<:IEEEFloat} = HI(x)
@inline function _machine(::Type{G}, x::DoubleFloat{F}) where {G<:IEEEFloat,F<:IEEEFloat}
    precision(G) > precision(F) && return G(HI(x)) + G(LO(x))
    return _round_to(G, HI(x), LO(x))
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
    n = BigInt(HI(x)) + BigInt(LO(x))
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
function _exact_precision(x::DoubleFloat{F}) where {F<:IEEEFloat}
    hi, lo = HILO(x)
    (iszero(lo) | iszero(hi) | !isfinite(hi)) && return precision(F)
    return exponent(hi) - exponent(lo) + precision(F) + 1
end

# Set the precision on the result itself, including on Julia versions
# where changing the default would affect other threads.
function _exactbig(x::DoubleFloat)
    return _exactbig(x, precision(BigFloat))
end

function _exactbig(x::DoubleFloat, min_precision::Integer)
    hi, lo = HILO(x)
    p = max(min_precision, _exact_precision(x))
    if iszero(hi) && !iszero(lo)
        return BigFloat(_mpfr_word(lo); precision = p)
    end
    result = BigFloat(_mpfr_word(hi); precision = p)
    if isfinite(hi) && !iszero(lo)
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
    b = _exactbig(x)
    return precision === nothing ? b : BigFloat(b; precision = precision)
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

