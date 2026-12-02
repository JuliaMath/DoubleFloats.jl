@inline function issquare(m::AbstractArray{T,2}) where {T<:Number}
    r, c = size(m)
    return r === c
end

# Precomputed thresholds for LinearAlgebra's Givens rotations.
LinearAlgebra.floatmin2(::Type{Double64}) = unsafe_double(Float64, reinterpret(Float64, 0x2340000000000000), 0.0)   # 2^-459
LinearAlgebra.floatmin2(::Type{Double32}) = unsafe_double(Float32, reinterpret(Float32, 0x2b800000), 0.0f0)   # 2^-40
LinearAlgebra.floatmin2(::Type{Double16}) = unsafe_double(Float16, Float16(8.0), Float16(0.0))
