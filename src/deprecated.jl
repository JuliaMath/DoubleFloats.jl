# Compatibility aliases for the 2.x series.
Base.@deprecate normalize(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} _unit_pair(x, y) false
Base.@deprecate nan(T::Type{<:DoubleFloat}) T(NaN)
Base.@deprecate inf(T::Type{<:DoubleFloat}) T(Inf)
Base.@deprecate posinf(T::Type{<:DoubleFloat}) T(Inf)
Base.@deprecate neginf(T::Type{<:DoubleFloat}) T(-Inf)
Base.@deprecate isposinf(x::DoubleFloat) (isinf(x) && !signbit(x))
Base.@deprecate isneginf(x::DoubleFloat) (isinf(x) && signbit(x))
Base.@deprecate showall(x::Union{DoubleFloat,Complex{<:DoubleFloat}}) print(x)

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
