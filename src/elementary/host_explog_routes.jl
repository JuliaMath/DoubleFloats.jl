const _HostExpLog = Union{typeof(exp),typeof(exp2),typeof(exp10),typeof(expm1),
    typeof(log),typeof(log2),typeof(log10),typeof(log1p)}
const _Float64ExactExpLog = Union{typeof(exp),typeof(exp2),typeof(expm1),typeof(log),typeof(log2),typeof(log1p)}

struct _HostExpLogKernel{F}
    operation::F
end

@inline (::_HostExpLogKernel{typeof(exp)})(x) = _host_exp(x)
@inline (::_HostExpLogKernel{typeof(exp2)})(x) = _host_exp2(x)
@inline (::_HostExpLogKernel{typeof(exp10)})(x) = _host_exp10(x)
@inline (::_HostExpLogKernel{typeof(expm1)})(x) = _host_expm1(x)
@inline (::_HostExpLogKernel{typeof(log)})(x) = _host_log(x)
@inline (::_HostExpLogKernel{typeof(log2)})(x) = _host_log2(x)
@inline (::_HostExpLogKernel{typeof(log10)})(x) = _host_log10(x)
@inline (::_HostExpLogKernel{typeof(log1p)})(x) = _host_log1p(x)

struct _WidenedExpLogKernel{F}
    operation::F
end

@inline (k::_WidenedExpLogKernel)(x::T) where {T<:DoubleFloat} =
    T(k.operation(Double64(x)))

@inline function (k::_WidenedExpLogKernel{F})(x::T) where {F<:Union{typeof(exp10),typeof(log10)},T<:DoubleFloat}
    return T(_HostExpLogKernel(k.operation)(Double64(x)))
end

@inline function (k::_WidenedExpLogKernel{F})(x::Double32) where {F<:Union{typeof(expm1),typeof(log1p)}}
    return iszero(x) ? x : Double32(k.operation(Double64(x)))
end

struct _MachineExpLogKernel{F}
    operation::F
end

@inline function (k::_MachineExpLogKernel)(x::Double32)
    return _double32_split(k.operation(Float64(HI(x)) + Float64(LO(x))))
end

struct _MachineExpLogAdmission{F}
    operation::F
end

@inline (a::_MachineExpLogAdmission)(x::Double32) = _double32_exact(a.operation, HILO(x)...) !== nothing

@inline function _host_explog_route(name, admits, kernel, valid = (-Inf, Inf), measured = (-2.0, 2.0))
    return Route(name, admits, kernel, valid, measured, sampled, forward, 2.2,
        false, "Normalized arguments within the real domain", "docs/reports/host-explog.md";
        samples = 10_000)
end

@inline routes(f::_HostExpLog, ::Type{Double64}) =
    (_host_explog_route("Double64 kernel", Returns(true), _HostExpLogKernel(f)),)

@inline _exp64_fine_admits(x) = _exp_fine_range(HI(x)) && !iszero(x)
@inline _exp2_64_fine_admits(x) = _exp2_fine_range(HI(x)) && !iszero(x)
@inline _exp64_fine(x) = unsafe_double(Float64, _exp_fine(HILO(x))...)
@inline _exp2_64_fine(x) = unsafe_double(Float64, _exp2_fine(HILO(x))...)

@inline routes(::typeof(exp), ::Type{Double64}) = (
    _host_explog_route("fine exponential", _exp64_fine_admits, _exp64_fine, (-670.0, 700.0)),
    _host_explog_route("scaled, clamped, or MPFR-refined exponential", Returns(true),
        _HostExpLogKernel(exp), (-Inf, Inf), (-675.0, 705.0)),
)
@inline routes(::typeof(exp2), ::Type{Double64}) = (
    _host_explog_route("fine base-two exponential", _exp2_64_fine_admits, _exp2_64_fine, (-966.0, 1023.0)),
    _host_explog_route("scaled, clamped, or MPFR-refined base-two exponential", Returns(true),
        _HostExpLogKernel(exp2), (-Inf, Inf), (-970.0, 1023.5)),
)

@inline _log64_fine_admits(x) = _log_fine_range(HI(x))
@inline _log64_fine(x) = unsafe_double(Float64, _log_fine(HILO(x), Val(false))...)
@inline _log2_64_fine(x) = unsafe_double(Float64, _log_fine(HILO(x), Val(true))...)

@inline routes(::typeof(log), ::Type{Double64}) = (
    _host_explog_route("fine logarithm", _log64_fine_admits, _log64_fine, (0x1p-500, 0x1p500), (0.5, 2.0)),
    _host_explog_route("scaled logarithm or special value", Returns(true),
        _HostExpLogKernel(log), (-Inf, Inf), (0.0, 0x1p600)),
)
@inline routes(::typeof(log2), ::Type{Double64}) = (
    _host_explog_route("fine base-two logarithm", _log64_fine_admits, _log2_64_fine, (0x1p-500, 0x1p500), (0.5, 2.0)),
    _host_explog_route("scaled base-two logarithm or special value", Returns(true),
        _HostExpLogKernel(log2), (-Inf, Inf), (0.0, 0x1p600)),
)

@inline _expm1_linear_admits(x) = isnan(x) || abs(HI(x)) <= 0x1p-104
@inline _expm1_central_admits(x) = abs(HI(x)) <= 1.0
@inline _expm1_central64(x) = _expm1_central(x, two_prod)
@inline _log1p_near_admits(x) = !iszero(HI(x)) && abs(HI(x)) <= 0.125

@inline routes(::typeof(expm1), ::Type{Double64}) = (
    _host_explog_route("linear term or NaN", _expm1_linear_admits, identity, (-0x1p-104, 0x1p-104), (-0x1p-104, 0x1p-104)),
    _host_explog_route("offset exponential", _expm1_central_admits, _expm1_central64, (-1.0, 1.0), (-1.0, 1.0)),
    _host_explog_route("exponential minus one", Returns(true), _HostExpLogKernel(expm1)),
)
@inline routes(::typeof(log1p), ::Type{Double64}) = (
    _host_explog_route("near-zero logarithm", _log1p_near_admits, _log1p_near, (-0.125, 0.125), (-0.125, 0.125)),
    _host_explog_route("logarithm of the shifted input or special value", Returns(true), _HostExpLogKernel(log1p)),
)
@inline routes(f::_HostExpLog, ::Type{Double16}) =
    (_host_explog_route("computed in Double64", Returns(true), _WidenedExpLogKernel(f)),)
@inline routes(f::_HostExpLog, ::Type{Double32}) =
    (_host_explog_route("computed in Double64", Returns(true), _WidenedExpLogKernel(f)),)
@inline routes(::typeof(exp10), ::Type{Double32}) =
    (_host_explog_route("Float32 range kernel", Returns(true), _HostExpLogKernel(exp10)),)

@inline _exp_log_fallback(f::_Float64ExactExpLog) = _WidenedExpLogKernel(f)
@inline _exp_log_fallback(f::Union{typeof(exp),typeof(exp2)}) = _HostExpLogKernel(f)

@inline function routes(f::_Float64ExactExpLog, ::Type{Double32})
    fallback = _exp_log_fallback(f)
    fallback_name = f === exp2 ? "Float32 range kernel" : f === exp ? "Float32 edge or Double64" : "computed in Double64"
    return (_host_explog_route("computed in Float64", _MachineExpLogAdmission(f), _MachineExpLogKernel(f)),
        _host_explog_route(fallback_name, Returns(true), fallback))
end

@inline Base.exp(x::DoubleFloat) = evaluate(routes(exp, typeof(x)), x)
@inline Base.exp2(x::DoubleFloat) = evaluate(routes(exp2, typeof(x)), x)
@inline Base.exp10(x::DoubleFloat) = evaluate(routes(exp10, typeof(x)), x)
@inline Base.expm1(x::DoubleFloat) = evaluate(routes(expm1, typeof(x)), x)
@inline Base.log(x::DoubleFloat) = evaluate(routes(log, typeof(x)), x)
@inline Base.log2(x::DoubleFloat) = evaluate(routes(log2, typeof(x)), x)
@inline Base.log10(x::DoubleFloat) = evaluate(routes(log10, typeof(x)), x)
@inline Base.log1p(x::DoubleFloat) = evaluate(routes(log1p, typeof(x)), x)
