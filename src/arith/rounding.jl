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

Base.floor(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, floor(x))
Base.ceil(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, ceil(x))
Base.trunc(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, trunc(x))
Base.round(::Type{I}, x::DoubleFloat) where {I<:Integer} = _toint(I, round(x, RoundNearest))
Base.round(::Type{I}, x::DoubleFloat, r::RoundingMode) where {I<:Integer} = _toint(I, round(x, r))
@inline _toint(::Type{I}, x::DoubleFloat) where {I<:Integer} = I(x)
@inline _toint(::Type{Integer}, x::DoubleFloat) = Int(x)

# Julia 1.10 defines Bool-specific methods for AbstractFloat.
@static if VERSION < v"1.11"
    Base.floor(::Type{Bool}, x::DoubleFloat) = Bool(floor(x))
    Base.ceil(::Type{Bool}, x::DoubleFloat) = Bool(ceil(x))
    Base.trunc(::Type{Bool}, x::DoubleFloat) = Bool(trunc(x))
    Base.round(::Type{Bool}, x::DoubleFloat) = Bool(round(x, RoundNearest))
end
