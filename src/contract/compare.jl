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

@inline function (Base.:(==))(x::DoubleFloat{T}, y::F) where {T<:IEEEFloat,F<:AbstractFloat}
    return (==)(x, DoubleFloat{T}(y))
end
@inline function (Base.:(==))(x::F, y::DoubleFloat{T}) where {T<:IEEEFloat,F<:AbstractFloat}
    return (==)(DoubleFloat{T}(x), y)
end

@inline function (Base.:(<))(x::DoubleFloat{T}, y::F) where {T<:IEEEFloat,F<:AbstractFloat}
    return (<)(x, DoubleFloat{T}(y))
end
@inline function (Base.:(<))(x::F, y::DoubleFloat{T}) where {T<:IEEEFloat,F<:AbstractFloat}
    return (<)(DoubleFloat{T}(x), y)
end
@inline function (Base.:(<=))(x::DoubleFloat{T}, y::F) where {T<:IEEEFloat,F<:AbstractFloat}
    return (<=)(x, DoubleFloat{T}(y))
end
@inline function (Base.:(<=))(x::F, y::DoubleFloat{T}) where {T<:IEEEFloat,F<:AbstractFloat}
    return (<=)(DoubleFloat{T}(x), y)
end

@inline function Base.isequal(x::DoubleFloat{T}, y::F) where {T<:IEEEFloat,F<:AbstractFloat}
    return isequal(x, DoubleFloat{T}(y))
end
@inline function Base.isequal(x::F, y::DoubleFloat{T}) where {T<:IEEEFloat,F<:AbstractFloat}
    return isequal(DoubleFloat{T}(x), y)
end

@inline function Base.isless(x::DoubleFloat{T}, y::F) where {T<:IEEEFloat,F<:AbstractFloat}
    return isless(x, DoubleFloat{T}(y))
end
@inline function Base.isless(x::F, y::DoubleFloat{T}) where {T<:IEEEFloat,F<:AbstractFloat}
    return isless(DoubleFloat{T}(x), y)
end

#comparisons with Rational

@inline function (Base.:(==))(x::DoubleFloat{T}, y::Rational) where {T<:IEEEFloat}
    yy = DoubleFloat{T}(numerator(y)) / denominator(y)
    return x == yy
end
@inline function (Base.:(<))(x::DoubleFloat{T}, y::Rational) where {T<:IEEEFloat}
    yy = DoubleFloat{T}(numerator(y)) / denominator(y)
    return x < yy
end
@inline function (Base.:(<=))(x::DoubleFloat{T}, y::Rational) where {T<:IEEEFloat}
    yy = DoubleFloat{T}(numerator(y)) / denominator(y)
    return x <= yy
end

@inline function Base.isequal(x::DoubleFloat{T}, y::Rational) where {T<:IEEEFloat}
    yy = DoubleFloat{T}(numerator(y)) / denominator(y)
    return isequal(x, yy)
end
@inline function Base.isless(x::DoubleFloat{T}, y::Rational) where {T<:IEEEFloat}
    yy = DoubleFloat{T}(numerator(y)) / denominator(y)
    return isless(x, yy)
end

@inline function (Base.:(==))(x::Rational, y::DoubleFloat{T}) where {T<:IEEEFloat}
    xx = DoubleFloat{T}(numerator(x)) / denominator(x)
    return xx == y
end
@inline function (Base.:(<))(x::Rational, y::DoubleFloat{T}) where {T<:IEEEFloat}
    xx = DoubleFloat{T}(numerator(x)) / denominator(x)
    return xx < y
end
@inline function (Base.:(<=))(x::Rational, y::DoubleFloat{T}) where {T<:IEEEFloat}
    xx = DoubleFloat{T}(numerator(x)) / denominator(x)
    return xx <= y
end

@inline function Base.isequal(x::Rational, y::DoubleFloat{T}) where {T<:IEEEFloat}
    xx = DoubleFloat{T}(numerator(x)) / denominator(x)
    return isequal(xx, y)
end
@inline function Base.isless(x::Rational, y::DoubleFloat{T}) where {T<:IEEEFloat}
    xx = DoubleFloat{T}(numerator(x)) / denominator(x)
    return isless(xx, y)
end
