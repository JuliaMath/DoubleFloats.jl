# Sums and products of three operands of mixed types are Base's: they
# promote, as every mixed operation does.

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

@inline function Base.:+(x::Double32, y::Float64)
    value = _bounded_float64(x)
    if value !== nothing && abs(y) <= 0x1p200
        return unsafe_double(Float64, two_sum_(value, y)...)
    end
    return Double64(x) + y
end

@inline Base.:+(x::Float64, y::Double32) = y + x
# Negation is exact, so a difference is the sum above.
@inline Base.:-(x::Double32, y::Float64) = x + (-y)
@inline Base.:-(x::Float64, y::Double32) = (-y) + x
