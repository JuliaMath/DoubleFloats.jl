# Conversion of a pair to a machine float, correctly rounded in every case.
#
#   to its own word type    the high word, which is the value rounded
#   to a wider type         both words are exact there; one addition rounds once
#   to a narrower type      `_round_to`, defined with the constructors

@inline Base.Float64(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float64, x)
@inline Base.Float32(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float32, x)
@inline Base.Float16(x::DoubleFloat{F}) where {F<:IEEEFloat} = _machine(Float16, x)

@inline _machine(::Type{F}, x::DoubleFloat{F}) where {F<:IEEEFloat} = HI(x)
@inline function _machine(::Type{G}, x::DoubleFloat{F}) where {G<:IEEEFloat,F<:IEEEFloat}
    precision(G) > precision(F) && return G(HI(x)) + G(LO(x))
    return _round_to(G, HI(x), LO(x))
end

Base.Int128(x::DoubleFloat{T}) where {T<:IEEEFloat} = Int128(round(BigInt, BigFloat(HI(x)) + BigFloat(LO(x))))
Base.Int64(x::DoubleFloat{T}) where {T<:IEEEFloat} = Int64(round(BigInt, BigFloat(HI(x)) + BigFloat(LO(x))))
Base.Int32(x::DoubleFloat{T}) where {T<:IEEEFloat} = Int32(round(BigInt, BigFloat(HI(x)) + BigFloat(LO(x))))
Base.Int16(x::DoubleFloat{T}) where {T<:IEEEFloat} = Int16(round(BigInt, BigFloat(HI(x)) + BigFloat(LO(x))))
Base.Int8(x::DoubleFloat{T}) where {T<:IEEEFloat} = Int8(round(BigInt, BigFloat(HI(x)) + BigFloat(LO(x))))

@inline Base.BigFloat(x::DoubleFloat{T}) where {T<:IEEEFloat} = BigFloat(HI(x)) + BigFloat(LO(x))
@inline Base.BigInt(x::DoubleFloat{T}) where {T<:IEEEFloat} = BigInt(BigFloat(x))

Base.convert(::Type{Double64}, x::Double64) = x
Base.convert(::Type{Double32}, x::Double32) = x
Base.convert(::Type{Double16}, x::Double16) = x

Base.convert(::Type{ComplexDF64}, x::ComplexDF64) = x
Base.convert(::Type{ComplexDF32}, x::ComplexDF32) = x
Base.convert(::Type{ComplexDF16}, x::ComplexDF16) = x

function Base.convert(::Type{I}, x::DoubleFloat{T}) where {T<:IEEEFloat,I<:Integer}
    bi = trunc(BigInt, BigFloat(HI(x)) + BigFloat(LO(x)))
    convert(Int64, bi)
end

function Base.convert(::Type{BigFloat}, x::DoubleFloat{T}) where {T<:IEEEFloat}
    res = Base.BigFloat(HI(x)) + Base.BigFloat(LO(x))
    return res
end

function Base.convert(::Type{BigInt}, x::DoubleFloat{T}) where {T<:IEEEFloat}
    res = round(Base.BigInt, Base.BigFloat(HI(x)) + Base.BigFloat(LO(x)))
    return res
end

Base.convert(::Type{Complex{Double64}}, x::T) where {T<:AbstractIrrational} = Complex(Double64(x))
Base.convert(::Type{Complex{Double32}}, x::T) where {T<:AbstractIrrational} = Complex(Double32(x))
Base.convert(::Type{Complex{Double16}}, x::T) where {T<:AbstractIrrational} = Complex(Double16(x))

