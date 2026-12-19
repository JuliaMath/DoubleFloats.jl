# Compatibility aliases for the 2.x series.
Base.@deprecate normalize(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} _unit_pair(x, y) false
Base.@deprecate nan(T::Type{<:DoubleFloat}) T(NaN)
"""
    nan(T)

Return `T(NaN)`. Deprecated: write `T(NaN)`.
"""
nan
Base.@deprecate inf(T::Type{<:DoubleFloat}) T(Inf)
"""
    inf(T)

Return `T(Inf)`. Deprecated: write `T(Inf)`.
"""
inf
Base.@deprecate posinf(T::Type{<:DoubleFloat}) T(Inf)
"""
    posinf(T)

Return `T(Inf)`. Deprecated: write `T(Inf)`.
"""
posinf
Base.@deprecate neginf(T::Type{<:DoubleFloat}) T(-Inf)
"""
    neginf(T)

Return `T(-Inf)`. Deprecated: write `T(-Inf)`.
"""
neginf
Base.@deprecate isposinf(x::DoubleFloat) (isinf(x) && !signbit(x))
"""
    isposinf(x)

Return whether `x` is positive infinity. Deprecated: write
`isinf(x) && !signbit(x)`.
"""
isposinf
Base.@deprecate isneginf(x::DoubleFloat) (isinf(x) && signbit(x))
"""
    isneginf(x)

Return whether `x` is negative infinity. Deprecated: write
`isinf(x) && signbit(x)`.
"""
isneginf
Base.@deprecate showall(x::Union{DoubleFloat,Complex{<:DoubleFloat}}) print(x)
"""
    showall(x)

Print `x`. Deprecated: write `print(x)`.
"""
showall

# Arithmetic with the two words given as a tuple. The tuple was taken as
# stored, without normalization, and the deprecated methods still do so.
for op in (:+, :-, :*, :/)
    message = "`x $op (hi, lo)` with the words as a tuple is deprecated. Construct the pair: `x $op DoubleFloat{T}(hi, lo)`."
    @eval begin
        function Base.$op(x::DoubleFloat{T}, y::Tuple{T,T}) where {T<:IEEEFloat}
            Base.depwarn($message, $(QuoteNode(op)))
            return $op(x, unsafe_double(T, y[1], y[2]))
        end
        function Base.$op(x::Tuple{T,T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
            Base.depwarn($message, $(QuoteNode(op)))
            return $op(unsafe_double(T, x[1], x[2]), y)
        end
    end
end

# An array of pairs with a scalar word, without a dot.
for op in (:+, :-), A in (:Vector, :Matrix)
    message = "`a $op x` for an array of DoubleFloats and a scalar is deprecated. Broadcast: `a .$op x`."
    @eval function Base.$op(a::$A{DoubleFloat{T}}, x::T) where {T<:IEEEFloat}
        Base.depwarn($message, $(QuoteNode(op)))
        return broadcast($op, a, x)
    end
end

"""
    @via_df64 f x

Broadcast `f` on values converted to `Double64` and narrow the results to `Float64`.

```jldoctest
julia> (@via_df64 square [2, 3]) == Float64[4, 9]
true
```
"""
macro via_df64(fn, data)
    Base.depwarn("@via_df64 is deprecated. Convert the operands with a broadcast before evaluating the operation.", Symbol("@via_df64"))
    :(Float64.($(esc(fn)).(Double64.($(esc(data))))))
end

macro via_df64(fn, xdata, ydata)
    Base.depwarn("@via_df64 is deprecated. Convert the operands with a broadcast before evaluating the operation.", Symbol("@via_df64"))
    :(Float64.($(esc(fn)).(Double64.($(esc(xdata))), Double64.($(esc(ydata))))))
end

macro via_df64(fn, xdata, ydata, zdata)
    Base.depwarn("@via_df64 is deprecated. Convert the operands with a broadcast before evaluating the operation.", Symbol("@via_df64"))
    :(Float64.($(esc(fn)).(Double64.($(esc(xdata))), Double64.($(esc(ydata))), Double64.($(esc(zdata))))))
end

"""
    @via_df32 f x

Broadcast `f` on values converted to `Double32` and narrow the results to `Float32`.

```jldoctest
julia> (@via_df32 square [2, 3]) == Float32[4, 9]
true
```
"""
macro via_df32(fn, data)
    Base.depwarn("@via_df32 is deprecated. Convert the operands with a broadcast before evaluating the operation.", Symbol("@via_df32"))
    :(Float32.($(esc(fn)).(Double32.($(esc(data))))))
end

macro via_df32(fn, xdata, ydata)
    Base.depwarn("@via_df32 is deprecated. Convert the operands with a broadcast before evaluating the operation.", Symbol("@via_df32"))
    :(Float32.($(esc(fn)).(Double32.($(esc(xdata))), Double32.($(esc(ydata))))))
end

macro via_df32(fn, xdata, ydata, zdata)
    Base.depwarn("@via_df32 is deprecated. Convert the operands with a broadcast before evaluating the operation.", Symbol("@via_df32"))
    :(Float32.($(esc(fn)).(Double32.($(esc(xdata))), Double32.($(esc(ydata))), Double32.($(esc(zdata))))))
end
