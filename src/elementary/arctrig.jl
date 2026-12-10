const _ARCTRIG_ENDPOINT_LIMIT = 0x1p-5
const _ARCTRIG_ENDPOINT_BAND = (-1 - _ARCTRIG_ENDPOINT_LIMIT, 1 + _ARCTRIG_ENDPOINT_LIMIT)
const _ArcEndpointOp = Union{typeof(asin),typeof(acos),typeof(acsc),typeof(asec)}

@inline _arctrig_endpoint(x) = abs(abs(HI(x)) - 1) <= _ARCTRIG_ENDPOINT_LIMIT

struct _ArcQuad{F}
    operation::F
end

@inline _normalized_from_quad(::Type{T}, value) where {T<:DoubleFloat} = T(value)

@inline function _normalized_from_quad(::Type{Double16}, value)
    y = Double16(value)
    return isnormalized(y) ? y : Double16(HILO(y)...)
end

@inline (k::_ArcQuad)(x::T) where {T<:DoubleFloat} = _normalized_from_quad(T, k.operation(Float128(x)))

struct _ArcEndpoint{F}
    operation::F
end

@inline function _unit_offset128(x::DoubleFloat{F}) where {F}
    h, l = HILO(x)
    # Scale the integer significand before using a stored subnormal in
    # arithmetic. The subtraction from the head is exact in this band.
    tail = if issubnormal(l)
        m = Float128(reinterpret(Unsigned, abs(l)))
        v = ldexp(m, exponent(floatmin(F)) - precision(F) + 1)
        signbit(l) ? -v : v
    else
        Float128(l)
    end
    return Float128(abs(h) - one(h)) + (signbit(h) ? -tail : tail)
end

@inline function (k::_ArcEndpoint)(x::T) where {T<:DoubleFloat}
    f = k.operation
    d = _unit_offset128(x)
    reciprocal = f === asec || f === acsc
    numerator = reciprocal ? d : -d
    numerator < zero(d) && throw(DomainError(x, "argument outside the real domain of $f"))
    # The half-angle identity uses the offset directly. Taking a
    # reciprocal or converting the entire pair first can erase it.
    angle = 2 * atan(sqrt(abs(numerator) / (2 + d)))
    p = Float128(pi)
    if f === acos || f === asec
        return _normalized_from_quad(T, signbit(x) ? p - angle : angle)
    end
    value = p / 2 - angle
    return _normalized_from_quad(T, signbit(x) ? -value : value)
end

# Named apart from `routes` so that a type can put a route ahead of these
# (double32.jl does, for Double32).
@inline routes(f::_ArcEndpointOp, ::Type{T}) where {T<:DoubleFloat} = _arc_routes(f, T)
@inline routes(::typeof(acot), ::Type{T}) where {T<:DoubleFloat} = _arc_routes(acot, T)

@inline _arc_routes(f::_ArcEndpointOp, ::Type{T}) where {T<:DoubleFloat} = (
    _host_elementary_route("half-angle at an endpoint", _arctrig_endpoint, _ArcEndpoint(f),
        _ARCTRIG_ENDPOINT_BAND, _ARCTRIG_ENDPOINT_BAND),
    _host_elementary_route("Float128 inverse trigonometric kernel", Returns(true), _ArcQuad(f),
        (-Inf, Inf), (-64.0, 64.0); precondition = "Argument representable in Float128"),
)

@inline _arc_routes(::typeof(acot), ::Type{T}) where {T<:DoubleFloat} = (
    _host_elementary_route("Float128 arccotangent", Returns(true), _ArcQuad(acot), (-Inf, Inf), (-64.0, 64.0);
        precondition = "Argument representable in Float128"),
)

@inline function _asec_words(x::Double64)
    isnan(x) && return x
    a = abs(x)
    l = LO(x)
    root = if HI(a) == 1.0 && issubnormal(l)
        signbit(HI(x)) != signbit(l) && throw(DomainError(x, "asec requires |x| >= 1"))
        d = ldexp(Float64(reinterpret(UInt64, abs(l))), -52)
        ldexp(sqrt(Double64(2d)), -511)
    else
        a < 1 && throw(DomainError(x, "asec requires |x| >= 1"))
        a > 0x1p54 ? a : sqrt((a - 1.0) * (a + 1.0))
    end
    angle = atan(root)
    return signbit(x) ? onepi - angle : angle
end

@inline _acot_words(x::Double64) = isnan(x) ? x : atan(inv(x))

@inline routes(::typeof(asec), ::Type{Double64}) = (
    _host_elementary_route("arctangent of a scaled radical", Returns(true), _asec_words, (-Inf, Inf), (-64.0, 64.0)),
)
@inline routes(::typeof(acot), ::Type{Double64}) = (
    _host_elementary_route("arctangent of the reciprocal", Returns(true), _acot_words, (-Inf, Inf), (-64.0, 64.0)),
)

for f in (:asin, :acos, :acsc, :asec, :acot)
    @eval Base.$f(x::T) where {T<:DoubleFloat} = evaluate(routes($f, T), x)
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

const _ATAN_IDENTITY_LIMIT = 0x1p-53
@inline _atan_tiny(x) = abs(HI(x)) <= _ATAN_IDENTITY_LIMIT
@inline _atan_outer(x) = abs(x) > 1.0

@inline function _atan_reflected(x)
    isinf(x) && return copysign(halfpi, x)
    return copysign(halfpi - _atan_unit(inv(abs(x))), x)
end

@inline function _atan_central(x)
    isnan(x) && return x
    return copysign(_atan_unit(abs(x)), x)
end

@inline routes(::typeof(atan), ::Type{Double64}) = (
    _host_elementary_route("tiny-angle identity", _atan_tiny, identity,
        (-_ATAN_IDENTITY_LIMIT, _ATAN_IDENTITY_LIMIT), (-_ATAN_IDENTITY_LIMIT, _ATAN_IDENTITY_LIMIT)),
    _host_elementary_route("reciprocal reflection", _atan_outer, _atan_reflected, (-Inf, Inf), (-64.0, 64.0)),
    _host_elementary_route("dyadic centers", Returns(true), _atan_central, (-1.0, 1.0), (-1.0, 1.0)),
)

Base.atan(x::Double64) = evaluate(routes(atan, Double64), x)

Base.atan(y::Double64, x::Double64) = Double64(atan(Quadmath.Float128(y), Quadmath.Float128(x)))
Base.atan(y::Double32, x::Double32) = Double32(atan(Quadmath.Float128(y), Quadmath.Float128(x)))
Base.atan(y::Double16, x::Double16) = Double16(atan(Quadmath.Float128(y), Quadmath.Float128(x)))

routes(::typeof(atan), ::Type{Double64}, ::_BatchCall{Double64,Nothing}) =
    _BatchKernel(x -> _batch_bounded(x, 0.005, prevfloat(1.0)), _atan_unit)

# With an integer or a rational as the other argument the result has the
# pair's type. Base's fallback would first make the integer a Float64, and
# a Double32 with a Float64 is a Double64.
Base.atan(y::DoubleFloat{F}, x::Union{Integer,Rational}) where {F<:IEEEFloat} = atan(y, DoubleFloat{F}(x))
Base.atan(y::Union{Integer,Rational}, x::DoubleFloat{F}) where {F<:IEEEFloat} = atan(DoubleFloat{F}(y), x)
