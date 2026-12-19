Base.zero(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} = unsafe_double(T, zero(T), zero(T))
Base.one(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} = unsafe_double(T, one(T), zero(T))

Base.typemax(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} = DoubleFloat{T}(typemax(T))
Base.typemin(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} = DoubleFloat{T}(typemin(T))

Base.floatmin(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} = DoubleFloat{T}(floatmin(T))

# The largest word, and below it the largest word half a unit of it allows.
Base.floatmax(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} =
    unsafe_double(T, floatmax(T), ldexp(floatmax(T), -precision(T) - 1))

Base.maxintfloat(::Type{DoubleFloat{Float64}}) = unsafe_double(Float64, ldexp(0.5, 107), ldexp(0.5, 54))
Base.maxintfloat(::Type{DoubleFloat{Float32}}) = unsafe_double(Float32, ldexp(0.5f0, 49), ldexp(0.5f0, 25))
Base.maxintfloat(::Type{DoubleFloat{Float16}}) = DoubleFloat{Float16}(65519.0)
