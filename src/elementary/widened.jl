# Inverse sine, cosine and the reciprocal circular functions have their own routes.

# Double32 functions with a Float64 route for an exactly converted argument
# (double32.jl). `exp` and `exp2` have one too, with their own fallbacks.
const _DOUBLE32_WIDENED = (
    :expm1, :log, :log2, :log10, :log1p, :sin, :cos, :atan, :tan, :sinh, :cosh, :tanh,
    :cot, :csc, :sec,
)

struct _WidenedScalar{F}
    operation::F
end

@inline (k::_WidenedScalar)(x::T) where {T<:DoubleFloat} = T(k.operation(Double64(x)))
# Double32 widens and narrows by the shorter forms of double32.jl.
@inline (k::_WidenedScalar)(x::Double32) = _double32_widened(k.operation, x)

@inline _widened_scalar_routes(f) = (
    _host_elementary_route("Double64 evaluation and narrowing", Returns(true), _WidenedScalar(f),
        (-Inf, Inf), (-64.0, 64.0)),
)

# Double16 functions evaluated in Float64, which holds any Double16 exactly.
const _HALF_MACHINE_FUNCTIONS = (:sin, :cos, :tan, :log, :log2, :log10, :log1p, :exp10)

@inline _machine_range(::Union{typeof(sin),typeof(cos),typeof(tan)}, h) = 0x1p-10 <= abs(h) <= 4
@inline _machine_range(::Union{typeof(log),typeof(log2),typeof(log10)}, h) = 0.0625 <= h <= 32
@inline _machine_range(::typeof(log1p), h) = 0x1p-10 <= abs(h) <= 0.5
@inline _machine_range(::typeof(exp10), h) = -3 <= h <= 3

@inline _machine_eligible(f, x::Double16) = _machine_range(f, HI(x))

struct _MachineScalar{F}
    operation::F
end

@inline (k::_MachineScalar)(x::Double16) = Double16(k.operation(_half_value(x)))

@inline _machine_scalar_routes(f) = (
    _host_elementary_route("Float64 evaluation and narrowing", x -> _machine_eligible(f, x),
        _MachineScalar(f), (-32.0, 32.0), (-4.0, 4.0)),
    only(_widened_scalar_routes(f)),
)

# For a head strictly inside the real domain, the ratio stays finite in
# Double64 even at the largest Double32 below one. One widened logarithm
# then gives the working precision before the result is rounded to Double32.
@inline _atanh32_interior(x) = abs(HI(x)) < 1f0
@inline _atanh32_widened_ratio(x) = _double32_widened(_atanh_ratio, x)

@inline routes(::typeof(atanh), ::Type{Double32}) = (
    _host_elementary_route("widened log1p ratio", _atanh32_interior, _atanh32_widened_ratio,
        (-1.0, 1.0), (-0.9, 0.9)),
    only(_widened_scalar_routes(atanh)),
)
@inline Base.atanh(x::Double32) = evaluate(routes(atanh, Double32), x)

for F in (
    :exp,
    :exp2,
    :exp10,
    :expm1,
    :log,
    :log1p,
    :log2,
    :log10,
    :sin,
    :cos,
    :tan,
    :atan,
    :csc,
    :sec,
    :cot,
    :sinh,
    :cosh,
    :tanh,
    :csch,
    :sech,
    :coth,
    :asinh,
    :acosh,
    :atanh,
    :acsch,
    :asech,
    :acoth,
)
    @eval begin
        if $(F ∉ (:exp, :exp2, :exp10, :atanh) && F ∉ _DOUBLE32_WIDENED)
            @inline routes(::typeof($F), ::Type{Double32}) = _widened_scalar_routes($F)
            @inline Base.$F(x::Double32) = evaluate(routes($F, Double32), x)
        end
        @inline routes(::typeof($F), ::Type{Double16}) = $(F in _HALF_MACHINE_FUNCTIONS ? :_machine_scalar_routes : :_widened_scalar_routes)($F)
        @inline Base.$F(x::Double16) = evaluate(routes($F, Double16), x)
    end
end
