# Comparison of two pairs of one type. A normalized pair is a unique
# representation of its value, so equal values have equal words and order
# is lexicographic. The low word of a value that is not finite is never
# read: such a value is its high word.
#
# `<` and `isless` decide on the high words first and look further only
# when those are equal or unordered. Sorting is mostly such first
# decisions, and a short sort measured twice as fast this way as with the
# branch-free forms; `==`, `<=`, and `isequal` are branch-free.

@inline Base.:(==)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    (x.hi == y.hi) & ((x.lo == y.lo) | !isfinite(x.hi))

@inline Base.:(<)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    (x.hi < y.hi) || ((x.hi == y.hi) & isfinite(x.hi) & (x.lo < y.lo))

@inline Base.:(<=)(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    (x.hi < y.hi) | ((x.hi == y.hi) & (!isfinite(x.hi) | (x.lo <= y.lo)))

@inline Base.isequal(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    isequal(x.hi, y.hi) & ((x.lo == y.lo) | !isfinite(x.hi))

# Equal high words: finite values are ordered by their low words, and -0.0
# precedes 0.0. Unordered high words: everything that is not NaN precedes NaN.
@inline Base.isless(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} =
    (x.hi < y.hi) || (
        x.hi == y.hi ? (isfinite(x.hi) & (x.lo < y.lo)) | (signbit(x.hi) & !signbit(y.hi)) :
        !isnan(x.hi) & isnan(y.hi)
    )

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
    return isfinite(hi) ? op(W(LO(x)), W(y) - hi) : op(hi, W(y))
end
@inline function _mixed(op::O, y::G, x::DoubleFloat{F}) where {O,F<:IEEEFloat,G<:IEEEFloat}
    W = promote_type(F, G)
    hi = W(HI(x))
    return isfinite(hi) ? op(W(y) - hi, W(LO(x))) : op(W(y), hi)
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
