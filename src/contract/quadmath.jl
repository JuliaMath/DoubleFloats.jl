# Quadmath conversions

# A zero high word is added to itself, which keeps the sign of a negative
# zero; `-0.0 + 0.0` would lose it. Float16 has no direct sum with Float128.
@inline _float128_low(lo::IEEEFloat) = lo
@inline _float128_low(lo::Float16) = Float32(lo)

@inline function Quadmath.Float128(x::DoubleFloat{F}) where {F<:IEEEFloat}
    hi, lo = HILO(x)
    return Quadmath.Float128(hi) + _float128_low(ifelse(iszero(hi), hi, lo))
end

# The nearest pair, as from a BigFloat: the remainder after the high word
# is exact in Float128, and `_nearest_pair` normalizes where it rounds up
# to half a unit of the high word. The low word of a value that is not
# finite is stored as zero.
@inline function DoubleFloat{F}(x::Quadmath.Float128) where {F<:IEEEFloat}
    hi = F(x)
    isfinite(hi) || return unsafe_double(F, hi, zero(F))
    return _nearest_pair(F, hi, F(x - Quadmath.Float128(_float128_low(hi))))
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

# A Float128 operand is converted to the pair, as every other real is.
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{Quadmath.Float128}) where {F<:IEEEFloat} = DoubleFloat{F}

# Comparison is exact. Where the high word and the Float128 are within a
# factor of two their difference is exact; elsewhere it is far larger
# than the low word, and its sign decides.
@inline function _mixed(op::O, x::DoubleFloat{F}, y::Quadmath.Float128) where {O,F<:IEEEFloat}
    hi = Quadmath.Float128(HI(x))
    return isfinite(hi) ? op(Quadmath.Float128(_float128_low(LO(x))), y - hi) : op(hi, y)
end
@inline function _mixed(op::O, y::Quadmath.Float128, x::DoubleFloat{F}) where {O,F<:IEEEFloat}
    hi = Quadmath.Float128(HI(x))
    return isfinite(hi) ? op(y - hi, Quadmath.Float128(_float128_low(LO(x)))) : op(y, hi)
end
for op in (:(==), :<, :<=)
    @eval Base.$op(x::DoubleFloat, y::Quadmath.Float128) = _mixed($op, x, y)
    @eval Base.$op(x::Quadmath.Float128, y::DoubleFloat) = _mixed($op, x, y)
    @eval Base.$op(x::GPUDouble32, y::Quadmath.Float128) = _mixed($op, Double32(x), y)
    @eval Base.$op(x::Quadmath.Float128, y::GPUDouble32) = _mixed($op, x, Double32(y))
end

# The device carrier converts through Double32.
Quadmath.Float128(x::GPUDouble32) = Quadmath.Float128(Double32(x))
GPUDouble32(x::Quadmath.Float128) = GPUDouble32(Double32(x))
Base.promote_rule(::Type{GPUDouble32}, ::Type{Quadmath.Float128}) = GPUDouble32

# Complex

@inline Quadmath.ComplexF128(x::DoubleFloat) = Quadmath.ComplexF128(Quadmath.Float128(x))
@inline function DoubleFloat{F}(x::Quadmath.ComplexF128) where {F<:IEEEFloat}
    iszero(imag(x)) || throw(InexactError(:DoubleFloat, DoubleFloat{F}, x))
    return DoubleFloat{F}(real(x))
end

Base.convert(::Type{Quadmath.ComplexF128}, x::Complex{<:DoubleFloat}) = Quadmath.ComplexF128(x)
Base.convert(::Type{Complex{DoubleFloat{F}}}, x::Quadmath.ComplexF128) where {F<:IEEEFloat} =
    Complex{DoubleFloat{F}}(x)
