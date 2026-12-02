const _ATAN32_ANCHORS, _ATAN32_COEFFS = setprecision(BigFloat, 256) do
    pair(v) = HILO(Double32(v))
    ntuple(i -> pair(atan(BigFloat(i - 1) / 16)), 17),
        ntuple(i -> pair((-1)^i / BigFloat(2i + 1)), 5)
end

const _GPU32_ONE = GPUDouble32(1f0)
const _GPU32_NAN = GPUDouble32(NaN32)
const _GPU32_PI_VALUE = pack(GPUDouble32, (_GPU32_PI[1], _GPU32_PI[2]))
const _GPU32_HALF_PI = pack(GPUDouble32, (_GPU32_PI2[1], _GPU32_PI2[2]))
const _GPU32_QUARTER_PI = pack(GPUDouble32, (0.5f0 * _GPU32_PI2[1], 0.5f0 * _GPU32_PI2[2]))

@inline function _gpu32_atan_unit(x)
    abs(HI(x)) <= Float32(0x1p-24) && return x
    return pack(GPUDouble32, _atan_unit_words(words(x)..., _ATAN32_ANCHORS, _ATAN32_COEFFS, Val(3)))
end

@inline function _gpu32_atan(x)
    isnan(x) && return x
    a = abs(x)
    r = HI(a) >= Float32(0x1p49) ? _GPU32_HALF_PI :
        a > _GPU32_ONE ? _GPU32_HALF_PI - _gpu32_atan_unit(inv(a)) : _gpu32_atan_unit(a)
    return copysign(r, x)
end

@inline _gpu32_abs_bits(x) = reinterpret(UInt32, HI(x)) & 0x7fffffff

@inline function _gpu32_atan2(y, x)
    (isnan(y) || isnan(x)) && return _GPU32_NAN
    ay, ax = abs(y), abs(x)
    t = if isinf(ay) && isinf(ax)
        _GPU32_QUARTER_PI
    elseif iszero(_gpu32_abs_bits(ay)) || isinf(ax)
        zero(y)
    elseif iszero(_gpu32_abs_bits(ax)) || isinf(ay)
        _GPU32_HALF_PI
    else
        # Lift two subnormal heads before comparing or dividing under DAZ.
        if _gpu32_abs_bits(ay) < 0x00800000 && _gpu32_abs_bits(ax) < 0x00800000
            ay = GPUDouble32(Float32(_gpu32_abs_bits(ay)))
            ax = GPUDouble32(Float32(_gpu32_abs_bits(ax)))
        end
        ay > ax ? _GPU32_HALF_PI - _gpu32_atan_unit(ax / ay) : _gpu32_atan_unit(ay / ax)
    end
    return copysign(signbit(x) ? _GPU32_PI_VALUE - t : t, y)
end

@inline function _gpu32_small_radical(offset)
    bits = reinterpret(UInt32, offset) & 0x7fffffff
    bits < 0x00800000 && return ldexp(sqrt(GPUDouble32(Float32(bits))), Int32(-74))
    m, e = frexp(abs(offset))
    k = e + 1
    return ldexp(sqrt(GPUDouble32(ldexp(m, k & 1))), k >> 1)
end

@inline function _gpu32_arc_radical(a, outside)
    h, l = words(a)
    if h == 1f0 && abs(l) <= Float32(0x1p-50)
        # Round sqrt(2|1−a|) with normal intermediates even if the offset
        # is subnormal. The omitted factor changes the result by < 2^-51.
        if !iszero(reinterpret(UInt32, abs(l))) && signbit(l) == outside
            return _GPU32_NAN
        end
        return _gpu32_small_radical(l)
    end
    offset = outside ? a - _GPU32_ONE : _GPU32_ONE - a
    return sqrt(offset * (_GPU32_ONE + a))
end

@inline function _gpu32_asin(x)
    abs(HI(x)) <= Float32(0x1p-24) && return x
    return _gpu32_atan2(x, _gpu32_arc_radical(abs(x), false))
end

@inline _gpu32_acos(x) = _gpu32_atan2(_gpu32_arc_radical(abs(x), false), x)

@inline function _gpu32_arc_reciprocal(x, secant)
    a = abs(x)
    if HI(a) >= Float32(0x1p25)
        return secant ? _GPU32_HALF_PI - copysign(inv(a), x) : copysign(inv(a), x)
    end
    r = _gpu32_arc_radical(a, true)
    y = copysign(_GPU32_ONE, x)
    return secant ? _gpu32_atan2(r, y) : _gpu32_atan2(y, r)
end

@inline _gpu32_asec(x) = _gpu32_arc_reciprocal(x, true)
@inline _gpu32_acsc(x) = _gpu32_arc_reciprocal(x, false)
@inline _gpu32_acot(x) = copysign(_gpu32_atan2(_GPU32_ONE, abs(x)), x)

for (name, kernel) in ((:atan, _gpu32_atan), (:asin, _gpu32_asin), (:acos, _gpu32_acos),
                       (:asec, _gpu32_asec), (:acsc, _gpu32_acsc), (:acot, _gpu32_acot))
    f = getfield(Base, name)
    measured = name in (:asec, :acsc) ? (-18.0, 18.0) : (-1.0, 1.0)
    @eval begin
        routes(::typeof($f), ::Type{GPUDouble32}) = (
            Route("Float32 angle from a ratio", Returns(true), $kernel, (-Inf, Inf), $measured,
                sampled, forward, _ELEMENTARY_FORWARD_LIMIT, false,
                "Normalized operands and round to nearest", "planning/checkpoint.md"),
        )
        @inline Base.$name(x::GPUDouble32) = evaluate(routes($f, GPUDouble32), x)
    end
end

routes(::typeof(atan), ::Type{GPUDouble32}, ::Type{GPUDouble32}) = (
    Route("Float32 angle and quadrant", Returns(true), _gpu32_atan2, (-Inf, Inf), (-1.0, 1.0),
        sampled, forward, _ELEMENTARY_FORWARD_LIMIT, false,
        "Normalized operands and round to nearest", "planning/checkpoint.md"),
)
@inline Base.atan(y::GPUDouble32, x::GPUDouble32) =
    evaluate(routes(atan, GPUDouble32, GPUDouble32), y, x)
