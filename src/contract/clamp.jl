# A NaN input selects the lower bound. Mixed forms return the selected operand.
function Base.clamp(x::DoubleFloat{T}, lo::DoubleFloat{T}, hi::DoubleFloat{T}) where {T<:IEEEFloat}
    lo <= x <= hi && return x
    lo <= x && return hi
    return lo
end
function Base.clamp(x::DoubleFloat{T}, lo::T, hi::T) where {T<:IEEEFloat}
    lo <= x <= hi && return x
    lo <= x && return hi
    return lo
end
function Base.clamp(x::T, lo::DoubleFloat{T}, hi::DoubleFloat{T}) where {T<:IEEEFloat}
    lo <= x <= hi && return x
    lo <= x && return hi
    return lo
end
