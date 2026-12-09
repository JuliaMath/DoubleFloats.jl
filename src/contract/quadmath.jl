# Quadmath conversions

# A zero high word is added to itself, which keeps the sign of a negative
# zero; `-0.0 + 0.0` would lose it. Float16 has no direct sum with Float128.
@inline _float128_low(lo::IEEEFloat) = lo
@inline _float128_low(lo::Float16) = Float32(lo)

@inline function Quadmath.Float128(x::DoubleFloat{F}) where {F<:IEEEFloat}
    hi, lo = HILO(x)
    return Quadmath.Float128(hi) + _float128_low(ifelse(iszero(hi), hi, lo))
end

# The low word of a value that is not finite is stored as zero.
@inline function DoubleFloat{F}(x::Quadmath.Float128) where {F<:IEEEFloat}
    hi = F(x)
    lo = F(x - hi)
    return unsafe_double(F, hi, ifelse(isfinite(hi), lo, zero(F)))
end

@inline Quadmath.ComplexF128(x::Complex{DoubleFloat{F}}) where {F<:IEEEFloat} =
    Quadmath.ComplexF128(Quadmath.Float128(real(x)), Quadmath.Float128(imag(x)))
@inline Complex{DoubleFloat{F}}(x::Quadmath.ComplexF128) where {F<:IEEEFloat} =
    Complex{DoubleFloat{F}}(DoubleFloat{F}(real(x)), DoubleFloat{F}(imag(x)))

# `fn` evaluated in Float128, for each width.
for (T, name) in ((:Double64, :Double64Float128), (:Double32, :Double32Float128), (:Double16, :Double16Float128))
    @eval @inline $name(fn::F, x::$T) where {F<:Function} = $T(fn(Quadmath.Float128(x)))
end
@inline ComplexDF64ComplexF128(fn::F, x::ComplexDF64) where {F<:Function} = ComplexDF64(fn(Quadmath.ComplexF128(x)))

Base.convert(::Type{Quadmath.Float128}, x::DoubleFloat) = Quadmath.Float128(x)
Base.convert(::Type{DoubleFloat{F}}, x::Quadmath.Float128) where {F<:IEEEFloat} = DoubleFloat{F}(x)

# Float128 holds 113 bits, more than any pair's 106: promotion goes to it.
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{Quadmath.Float128}) where {F<:IEEEFloat} = Quadmath.Float128

# Complex

@inline Quadmath.ComplexF128(x::DoubleFloat) = Quadmath.ComplexF128(Quadmath.Float128(x))
@inline function DoubleFloat{F}(x::Quadmath.ComplexF128) where {F<:IEEEFloat}
    iszero(imag(x)) || throw(InexactError(:DoubleFloat, DoubleFloat{F}, x))
    return DoubleFloat{F}(real(x))
end

Base.convert(::Type{Quadmath.ComplexF128}, x::Complex{<:DoubleFloat}) = Quadmath.ComplexF128(x)
Base.convert(::Type{Complex{DoubleFloat{F}}}, x::Quadmath.ComplexF128) where {F<:IEEEFloat} =
    Complex{DoubleFloat{F}}(x)
