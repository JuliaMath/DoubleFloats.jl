for F in (:asin, :acos, :acsc, :asec, :acot)
    @eval begin
        Base.$F(x::Double64) = Double64Float128($F, x)
        Base.$F(x::Double32) = Double32Float128($F, x)
        Base.$F(x::Double16) = Double16Float128($F, x)
    end
end

# The dyadic centers reduce the argument to about ±1/32.
const _ATAN_DYADIC, _ATAN_LOCAL_COEFFS = setprecision(BigFloat, 256) do
    anchors = ntuple(i -> HILO(Double64(atan(BigFloat(i - 1) / 16))), 17)
    coeffs = ntuple(i -> HILO(Double64((-1)^i / BigFloat(2i + 1))), 9)
    anchors, coeffs
end

@inline function _atan_unit(a::Double64)
    return unsafe_double(Float64, _atan_unit_words(HILO(a)..., _ATAN_DYADIC, _ATAN_LOCAL_COEFFS, Val(5))...)
end

@inline function _atan_unit_words(h::T, l::T, anchors, coefficients, taper) where {T}
    k = unsafe_trunc(Int, round(16 * h))
    c = k * T(0.0625)
    numerator = two_hilo_sum_(h - c, l)
    denominator = add_pair_core((one(T), zero(T)), mul_pair_core((c, zero(T)), (h, l)))
    p = div_pair_core(numerator, denominator)
    z = square_core(p)
    correction = mul_pair_core(mul_pair_core(p, z), _tapered_poly(z, coefficients, taper))
    angle = add_pair_core(p, correction)
    return add_pair_core(angle, @inbounds(anchors[k + 1]))
end

function Base.atan(x::Double64)
    isnan(x) && return x
    abs(HI(x)) <= 0x1p-53 && return x
    isinf(x) && return copysign(halfpi, x)
    a = abs(x)
    if a > 1.0
        return copysign(halfpi - _atan_unit(inv(a)), x)
    end
    return copysign(_atan_unit(a), x)
end

Base.atan(x::Double16) = Double16(atan(Double64(x)))

Base.atan(y::Double64, x::Double64) = Double64(atan(Quadmath.Float128(y), Quadmath.Float128(x)))
Base.atan(y::Double32, x::Double32) = Double32(atan(Quadmath.Float128(y), Quadmath.Float128(x)))
Base.atan(y::Double16, x::Double16) = Double16(atan(Quadmath.Float128(y), Quadmath.Float128(x)))

_batch_kernel(::typeof(atan), ::Type{Double64}, ::Type{Double64}) =
    _BatchKernel(x -> _batch_bounded(x, 0.005, prevfloat(1.0)), _atan_unit)

# With an integer or a rational as the other argument the result has the
# pair's type. Base's fallback would first make the integer a Float64, and
# a Double32 with a Float64 is a Double64.
Base.atan(y::DoubleFloat{F}, x::Union{Integer,Rational}) where {F<:IEEEFloat} = atan(y, DoubleFloat{F}(x))
Base.atan(y::Union{Integer,Rational}, x::DoubleFloat{F}) where {F<:IEEEFloat} = atan(DoubleFloat{F}(y), x)
