# floor, ceil, trunc, and round of a pair are exact, and are the word
# functions of totals.jl, in their guarded form.
Base.floor(x::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, floor_g(HI(x), LO(x))...)

Base.floor(::Type{Int128}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int128(floor(x))
Base.floor(::Type{Int64}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int64(floor(x))
Base.floor(::Type{Int32}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int32(floor(x))
Base.floor(::Type{Int16}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int16(floor(x))
Base.floor(::Type{Integer}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int(floor(x))

Base.ceil(x::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, ceil_g(HI(x), LO(x))...)

Base.ceil(::Type{Int128}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int128(ceil(x))
Base.ceil(::Type{Int64}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int64(ceil(x))
Base.ceil(::Type{Int32}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int32(ceil(x))
Base.ceil(::Type{Int16}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int16(ceil(x))
Base.ceil(::Type{Integer}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int(ceil(x))

Base.trunc(x::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, trunc_g(HI(x), LO(x))...)

Base.trunc(::Type{Int128}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int128(trunc(x))
Base.trunc(::Type{Int64}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int64(trunc(x))
Base.trunc(::Type{Int32}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int32(trunc(x))
Base.trunc(::Type{Int16}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int16(trunc(x))
Base.trunc(::Type{Integer}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int(trunc(x))

Base.round(::Type{Int128}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int128(round(x))
Base.round(::Type{Int64}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int64(round(x))
Base.round(::Type{Int32}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int32(round(x))
Base.round(::Type{Int16}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int16(round(x))
Base.round(::Type{Integer}, x::DoubleFloat{T}) where {T<:IEEEFloat} = Int(round(x))

Base.round(x::DoubleFloat, ::RoundingMode{:Up}) = ceil(x)
Base.round(x::DoubleFloat, ::RoundingMode{:Down}) = floor(x)
Base.round(x::DoubleFloat, ::RoundingMode{:ToZero}) = trunc(x)
Base.round(x::DoubleFloat{T}, ::RoundingMode{:FromZero}) where {T<:IEEEFloat} = signbit(HI(x)) ? floor(x) : ceil(x)
Base.round(x::DoubleFloat{T}, ::RoundingMode{:Nearest}) where {T<:IEEEFloat} =
    unsafe_double(T, round_g(HI(x), LO(x))...)
Base.round(x::DoubleFloat{T}, ::RoundingMode{:NearestTiesAway}) where {T<:IEEEFloat} =
    unsafe_double(T, round_away_w(HI(x), LO(x))...)
Base.round(x::DoubleFloat{T}, ::RoundingMode{:NearestTiesUp}) where {T<:IEEEFloat} =
    unsafe_double(T, round_up_w(HI(x), LO(x))...)


"""
     spread(x)
the nearest integer to x, away from zero
spread complements trunc()
"""
spread(x::DoubleFloat) = signbit(HI(x)) ? floor(x) : ceil(x)

function spread(x::T) where {T<:IEEEFloat}
    (!isfinite(x) || isinteger(x)) && return x
    return trunc(x + sign(x))
end

"""
    tld(x, y)
Truncate the result of x/y.
"""
tld(x::T, y::T) where {T<:IEEEFloat} = trunc(x/y)

"""
    sld(x, y)
Spread the result of x/y.
"""
sld
sld(x::T, y::T) where {T<:IEEEFloat} = spread(x/y)

for (F, G) in ((:tld, :trunc), (:sld, :spread))
    @eval begin
        function $F(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
            z = x / y
            return $G(z)
        end
    end
end

# `fld` and `cld` are Base's; `tld` and `sld` are this package's own.
for (F, G) in ((:(Base.fld), :floor), (:(Base.cld), :ceil), (:tld, :trunc), (:sld, :spread))
    @eval begin
        function $F(x::DoubleFloat{T}, y::T1) where {T<:IEEEFloat,T1<:IEEEFloat}
            z = x / y
            return $G(z)
        end
        function $F(x::T1, y::DoubleFloat{T}) where {T<:IEEEFloat,T1<:IEEEFloat}
            z = x / y
            return $G(z)
        end
    end
end
