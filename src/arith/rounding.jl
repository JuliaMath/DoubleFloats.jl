# floor, ceil, trunc, and round of a pair are exact, and are the word
# functions of totals.jl, in their guarded form.
#
# To an integer type: round as a pair, which is exact, then convert, which
# throws if the integer does not fit. `Integer` as a target means `Int`.
Base.floor(x::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, floor_g(HI(x), LO(x))...)

Base.ceil(x::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, ceil_g(HI(x), LO(x))...)

Base.trunc(x::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, trunc_g(HI(x), LO(x))...)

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

Base.floor(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, floor(x))
Base.ceil(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, ceil(x))
Base.trunc(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, trunc(x))
Base.round(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, round(x, RoundNearest))
Base.round(::Type{I}, x::DoubleFloat, r::RoundingMode) where {I<:Integer} = _toint(I, round(x, r))
@inline _toint(::Type{I}, x::DoubleFloat) where {I<:Integer} = I(x)
@inline _toint(::Type{Integer}, x::DoubleFloat) = Int(x)
