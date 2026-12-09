# Pair ordering is lexicographic on normalized finite words. The high
# word alone determines the ordering of nonfinite values.
@inline Base.:(==)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    (x.hi == y.hi) & ((x.lo == y.lo) | !isfinite(x.hi))

@inline Base.:(<)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    ifelse(x.hi == y.hi, isfinite(x.hi) & (x.lo < y.lo), x.hi < y.hi)

@inline Base.:(<=)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    (x.hi < y.hi) | ((x.hi == y.hi) & (!isfinite(x.hi) | (x.lo <= y.lo)))

@inline Base.isequal(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    isequal(x.hi, y.hi) & ((x.lo == y.lo) | !isfinite(x.hi))

# Equal high words: finite values are ordered by their low words, and -0.0
# precedes 0.0. Unordered high words: everything that is not NaN precedes NaN.
@inline function _order_tie(x::DoubleFloat, y::DoubleFloat)
    return (isfinite(x.hi) & (x.lo < y.lo)) | (signbit(x.hi) & !signbit(y.hi))
end

# Taking the high-word result first avoids work on low words and special
# values on the common path through a sorting comparison.
@inline function _isless_high_first(x::DoubleFloat, y::DoubleFloat)
    xh, yh = x.hi, y.hi
    xh < yh && return true
    xh == yh && return _order_tie(x, y)
    return isnan(yh) & !isnan(xh)
end

@inline Base.isless(x::Double32, y::Double32) = _isless_high_first(x, y)

@inline function Base.isless(x::Double64, y::Double64)
    xh, yh = x.hi, y.hi
    xb, yb = reinterpret(UInt64, xh), reinterpret(UInt64, yh)
    # Select the words to compare. This lets loops load both words
    # together instead of gathering low words only for tied high words.
    compare_low = (xb == yb) & ((xb & 0x7fffffffffffffff) < 0x7ff0000000000000)
    a = ifelse(compare_low, x.lo, xh)
    b = ifelse(compare_low, y.lo, yh)
    negative_zero_first = (xh == yh) & signbit(xh) & !signbit(yh)
    return (!isnan(xh) & !(b <= a)) | negative_zero_first
end

# Base's comparison sort benefits from the early exit on unequal heads.
# This is the same ordering as isless, including for reverse and stable sorts.
@inline Base.Order.lt(::Base.Order.ForwardOrdering, x::Double64, y::Double64) =
    _isless_high_first(x, y)

@inline _same_half(a::UInt16, b::UInt16) = (a == b) | (((a | b) << 1) == 0)
@inline _half_mag(a::UInt16) = a & 0x7fff
@inline function _half_key(a::UInt16)
    return a ⊻ ifelse(a < 0x8000, 0x8000, 0xffff)
end
@inline function _half_pair_key(x::Double16)
    h = reinterpret(UInt16, HI(x))
    hm = _half_mag(h)
    l = reinterpret(UInt16, LO(x))
    hkey = ifelse(hm > 0x7c00, 0xffff, _half_key(h))
    lkey = _half_key(ifelse((hm >= 0x7c00) | iszero(_half_mag(l)), zero(UInt16), l))
    return (UInt32(hkey) << 16) | UInt32(lkey)
end
@inline Base.isless(x::Double16, y::Double16) = _half_pair_key(x) < _half_pair_key(y)
@inline Base.isequal(x::Double16, y::Double16) = _half_pair_key(x) == _half_pair_key(y)
@inline function Base.:(==)(x::Double16, y::Double16)
    a, b = reinterpret(UInt16, HI(x)), reinterpret(UInt16, HI(y))
    c, d = reinterpret(UInt16, LO(x)), reinterpret(UInt16, LO(y))
    return _same_half(a, b) & (_half_mag(a) <= 0x7c00) & (_same_half(c, d) | (_half_mag(a) == 0x7c00))
end

# Comparison of a pair with a number of another type is comparison of the
# two exact values.
#
#   a machine float            `hi + lo ? y` is `lo ? y - hi`, in the wider of
#                              the two machine types. The subtraction is exact
#                              whenever its result is small enough to matter:
#                              if it rounds, `y` and `hi` are far apart, and
#                              `lo`, at most half a unit of `hi`, cannot reach
#                              the difference.
#   an integer of at most 64 bits
#                              as a `Float64` when it is one; otherwise both
#                              operands as `Double64`, which holds them exactly
#   a pair of another width    the wider pair type
#   other integers, rationals  integers, from `decompose`
#   BigFloat                   BigFloat, at a precision that holds the pair
#
# `isequal` and `isless` across types are Base's, which are built from
# `==`, `<`, `isnan`, and `signbit`.

@inline function _mixed(op::O, x::DoubleFloat{F}, y::G) where {O,F<:IEEEFloat,G<:IEEEFloat}
    W = promote_type(F, G)
    hi = W(HI(x))
    # A value that is not finite is its high word.
    return ifelse(isfinite(hi), op(W(LO(x)), W(y) - hi), op(hi, W(y)))
end
@inline function _mixed(op::O, y::G, x::DoubleFloat{F}) where {O,F<:IEEEFloat,G<:IEEEFloat}
    W = promote_type(F, G)
    hi = W(HI(x))
    return ifelse(isfinite(hi), op(W(y) - hi, W(LO(x))), op(W(y), hi))
end

const _MachineInteger = Union{Base.BitInteger64,Bool}

# With a literal integer the choice of arm is made when the method is compiled.
@inline function _mixed(op::O, x::DoubleFloat{F}, y::_MachineInteger) where {O,F<:IEEEFloat}
    yf = Float64(y)
    return yf == y ? _mixed(op, x, yf) : op(DoubleFloat{Float64}(x), DoubleFloat{Float64}(y))
end
@inline function _mixed(op::O, y::_MachineInteger, x::DoubleFloat{F}) where {O,F<:IEEEFloat}
    yf = Float64(y)
    return yf == y ? _mixed(op, yf, x) : op(DoubleFloat{Float64}(y), DoubleFloat{Float64}(x))
end
@inline function _mixed(op::O, x::DoubleFloat{F}, y::DoubleFloat{G}) where {O,F<:IEEEFloat,G<:IEEEFloat}
    W = precision(F) >= precision(G) ? F : G
    return op(DoubleFloat{W}(x), DoubleFloat{W}(y))
end

const _MachineReal = Union{IEEEFloat,_MachineInteger}

@inline Base.:(==)(x::DoubleFloat, y::_MachineReal) = _mixed(==, x, y)
@inline Base.:(==)(x::_MachineReal, y::DoubleFloat) = _mixed(==, x, y)
@inline Base.:(<)(x::DoubleFloat, y::_MachineReal) = _mixed(<, x, y)
@inline Base.:(<)(x::_MachineReal, y::DoubleFloat) = _mixed(<, x, y)
@inline Base.:(<=)(x::DoubleFloat, y::_MachineReal) = _mixed(<=, x, y)
@inline Base.:(<=)(x::_MachineReal, y::DoubleFloat) = _mixed(<=, x, y)

@inline Base.:(==)(x::DoubleFloat{F}, y::DoubleFloat{G}) where {F<:IEEEFloat,G<:IEEEFloat} = _mixed(==, x, y)
@inline Base.:(<)(x::DoubleFloat{F}, y::DoubleFloat{G}) where {F<:IEEEFloat,G<:IEEEFloat} = _mixed(<, x, y)
@inline Base.:(<=)(x::DoubleFloat{F}, y::DoubleFloat{G}) where {F<:IEEEFloat,G<:IEEEFloat} = _mixed(<=, x, y)

# The order of a pair and an integer or rational: -1, 0, or 1 as the pair is
# less, equal, or greater, and 2 when the pair is NaN. A rational with a
# zero denominator is an infinity.
function _cmp(x::DoubleFloat, y::Union{Integer,Rational})
    hi = HI(x)
    isnan(hi) && return 2
    num, den = numerator(y), denominator(y)
    xrank = isfinite(hi) ? 0 : (signbit(hi) ? -1 : 1)
    yrank = iszero(den) ? Int(sign(num)) : 0
    (xrank != 0) | (yrank != 0) && return cmp(xrank, yrank)
    n, p, s = Base.decompose(x)                    # x == s * n * 2^p
    lhs = s * BigInt(n) * den
    rhs = BigInt(num)
    p >= 0 ? (lhs <<= p) : (rhs <<= -p)
    return cmp(lhs, rhs)
end

# One method for each kind and order: a union here is ambiguous with Base's
# methods for a rational and an AbstractFloat.
Base.:(==)(x::DoubleFloat, y::Integer) = _cmp(x, y) == 0
Base.:(==)(x::Integer, y::DoubleFloat) = _cmp(y, x) == 0
Base.:(<)(x::DoubleFloat, y::Integer) = _cmp(x, y) == -1
Base.:(<)(x::Integer, y::DoubleFloat) = _cmp(y, x) == 1
Base.:(<=)(x::DoubleFloat, y::Integer) = _cmp(x, y) <= 0
Base.:(<=)(x::Integer, y::DoubleFloat) = 0 <= _cmp(y, x) <= 1

Base.:(==)(x::DoubleFloat, y::Rational) = _cmp(x, y) == 0
Base.:(==)(x::Rational, y::DoubleFloat) = _cmp(y, x) == 0
Base.:(<)(x::DoubleFloat, y::Rational) = _cmp(x, y) == -1
Base.:(<)(x::Rational, y::DoubleFloat) = _cmp(y, x) == 1
Base.:(<=)(x::DoubleFloat, y::Rational) = _cmp(x, y) <= 0
Base.:(<=)(x::Rational, y::DoubleFloat) = 0 <= _cmp(y, x) <= 1

Base.:(==)(x::DoubleFloat, y::BigFloat) = _exactbig(x) == y
Base.:(==)(x::BigFloat, y::DoubleFloat) = x == _exactbig(y)
Base.:(<)(x::DoubleFloat, y::BigFloat) = _exactbig(x) < y
Base.:(<)(x::BigFloat, y::DoubleFloat) = x < _exactbig(y)
Base.:(<=)(x::DoubleFloat, y::BigFloat) = _exactbig(x) <= y
Base.:(<=)(x::BigFloat, y::DoubleFloat) = x <= _exactbig(y)

function Base.sort(x::Vector{Double16}; kwargs...)
    isempty(kwargs) && length(x) <= typemax(UInt32) || return Base.sort!(copy(x); kwargs...)
    # Position breaks ties in original order, including NaN payloads.
    keys = Vector{UInt64}(undef, length(x))
    @inbounds for i in eachindex(x)
        keys[i] = (UInt64(_half_pair_key(x[i])) << 32) | UInt32(i)
    end
    sort!(keys)
    return [@inbounds(x[k % UInt32]) for k in keys]
end
