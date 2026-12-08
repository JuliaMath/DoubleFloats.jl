# Bound the head and its correction before narrowing the result. The
# exponential bounds also keep the result away from the Float32 limits.
@inline _double32_range(::typeof(exp), h) = -64.0f0 <= h <= 80.0f0
@inline _double32_range(::typeof(exp2), h) = -96.0f0 <= h <= 112.0f0
@inline _double32_range(::Union{typeof(log),typeof(log2)}, h) = (0.125f0 <= h <= 0.875f0) | (1.125f0 <= h <= 8.0f0)
@inline _double32_range(::Union{typeof(tan),typeof(expm1)}, h) = Float32(0x1p-40) <= abs(h) <= 0.5f0
@inline _double32_range(::typeof(log1p), h) = Float32(0x1p-40) <= abs(h) <= 0.0625f0
@inline _double32_range(::Union{typeof(atan),typeof(sinh),typeof(cosh),typeof(tanh)}, h) =
    Float32(0x1p-40) <= abs(h) <= 1.0f0

@inline function _double32_bounded(f, h, l)
    binade = reinterpret(Float32, reinterpret(UInt32, h) & 0x7f800000)
    return _double32_range(f, h) && abs(l) <= Float32(0x1p-24) * binade
end

@inline function _double32_exact(f, h, l)
    _double32_bounded(f, h, l) || return nothing
    a, b = Float64(h), Float64(l)
    x = a + b
    # With close heads, x - a is exact. A small low word can still
    # be lost even though Float64 has more significant bits.
    return x - a == b ? x : nothing
end

@inline function _double32_split(x::Float64)
    h = Float32(x)
    return unsafe_double(Float32, h, Float32(x - Float64(h)))
end

struct _Double32Scalar{F}
    operation::F
end

@inline function (k::_Double32Scalar)(x::Double32)
    y = _double32_exact(k.operation, HILO(x)...)::Float64
    return _double32_split(k.operation(y))
end

@inline function _double32_fallback(f, x)
    h, l = HILO(x)
    # Narrowing through Double64 can lose the sign of an exact zero.
    if any(g -> f === g, (expm1, log1p, atan, tan, sinh, tanh)) && (iszero(h) & iszero(l))
        return x
    end
    return Double32(f(Double64(x)))
end

@inline function _double32_scalar_routes(f, fallback, fallback_name = "Double64 evaluation and narrowing")
    return (
        _host_elementary_route("exact input in Float64", x -> _double32_exact(f, HILO(x)...) !== nothing,
            _Double32Scalar(f), (-Inf, Inf), (-64.0, 64.0)),
        _host_elementary_route(fallback_name, Returns(true), fallback,
            (-Inf, Inf), (-64.0, 64.0)),
    )
end

for name in _DOUBLE32_WIDENED
    @eval begin
        @inline routes(::typeof($name), ::Type{Double32}) =
            _double32_scalar_routes($name, x -> _double32_fallback($name, x))

        # Reuse the combined Float64 argument when the first route admits it.
        @inline function Base.$name(x::Double32)
            y = _double32_exact($name, HILO(x)...)
            return y === nothing ? _double32_fallback($name, x) : _double32_split($name(y))
        end
    end
end

function _double32_exp_fallback(x::Double32)
    h, l = HILO(x)
    # Above -87 the result is normal in Float32. Preserve the promoted
    # method except in the low band, where rounding must target Float32.
    if h <= -87.0f0
        input = (h, l)
        y1, y2, y3 = _mf_mul3(input, _log2_e3(Float32))
        if y1 <= _exp2_min(Float32)
            p = _exp2_clamped((y1, y2), y3, exp, input)
            return unsafe_double(Float32, p[1], p[2])
        end
    end
    return Double32(exp(Double64(x)))
end

@inline routes(::typeof(exp), ::Type{Double32}) =
    _double32_scalar_routes(exp, _double32_exp_fallback, "Float32 range limit or Double64 widening")
@inline routes(::typeof(exp2), ::Type{Double32}) =
    _double32_scalar_routes(exp2, _exp2_host, "Float32 exponential kernel")

@inline function Base.exp(x::Double32)
    y = _double32_exact(exp, HILO(x)...)
    return y === nothing ? _double32_exp_fallback(x) : _double32_split(exp(y))
end

@inline function Base.exp2(x::Double32)
    y = _double32_exact(exp2, HILO(x)...)
    return y === nothing ? _exp2_host(x) : _double32_split(exp2(y))
end
