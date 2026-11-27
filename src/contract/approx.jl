# `isapprox` of a pair is Base's method for numbers: it is built on `==`,
# `abs`, `-`, and `eps`, which are exact here, and its default tolerance is
# `sqrt(eps)` of the looser operand.

function Base.lerpi(j::Integer, d::Integer, a::DoubleFloat{T}, b::DoubleFloat{T}) where {T}
    t = DoubleFloat{T}(j)/d
    a = fma(-t, a, a)
    return fma(t, b, a)
end

function Base.clamp(x::DoubleFloat{T}, lo::DoubleFloat{T}, hi::DoubleFloat{T}) where {T}
    lo <= x <= hi && return x
    lo <= x && return hi
    return lo
end
function Base.clamp(x::DoubleFloat{T}, lo::T, hi::T) where {T}
    lo <= x <= hi && return x
    lo <= x && return hi
    return lo
end
function Base.clamp(x::T, lo::DoubleFloat{T}, hi::DoubleFloat{T}) where {T}
    lo <= x <= hi && return x
    lo <= x && return hi
    return lo
end

# for compatibility with old or unrevised outside linalg functions
function Base.:(+)(v::Vector{DoubleFloat{T}}, x::T) where {T}
    return v .+ x
end
function Base.:(-)(v::Vector{DoubleFloat{T}}, x::T) where {T}
    return v .- x
end
function Base.:(+)(m::Matrix{DoubleFloat{T}}, x::T) where {T}
    return m .+ x
end
function Base.:(-)(m::Matrix{DoubleFloat{T}}, x::T) where {T}
    return m .- x
end

# for getting fast floatmin2, used in Givens rotations in LinearAlgebra
# these values were computed with the existing code saved
# floatmin2(::Type{T}) where {T} = (twopar = 2one(T); twopar^trunc(Integer,log(floatmin(T)/eps(T))/log(twopar)/twopar))
LinearAlgebra.floatmin2(::Type{Double64}) = unsafe_double(Float64, reinterpret(Float64, 0x2340000000000000), 0.0)   # 2^-459
LinearAlgebra.floatmin2(::Type{Double32}) = unsafe_double(Float32, reinterpret(Float32, 0x2b800000), 0.0f0)   # 2^-40
LinearAlgebra.floatmin2(::Type{Double16}) = unsafe_double(Float16, Float16(8.0), Float16(0.0))
