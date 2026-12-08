# Inverse sine, cosine and the reciprocal circular functions have their own routes.

const _DOUBLE32_WIDENED = (:expm1, :log, :log2, :log1p, :atan, :tan, :sinh, :cosh, :tanh)

struct _WidenedScalar{F}
    operation::F
end

@inline (k::_WidenedScalar)(x::T) where {T<:DoubleFloat} = T(k.operation(Double64(x)))

@inline _widened_scalar_routes(f) = (
    _host_elementary_route("Double64 evaluation and narrowing", Returns(true), _WidenedScalar(f),
        (-Inf, Inf), (-64.0, 64.0)),
)

# For a head strictly inside the real domain, the ratio stays finite in
# Double64 even at the largest Double32 below one. One widened logarithm
# then gives the working precision before the result is rounded to Double32.
@inline _atanh32_interior(x) = abs(HI(x)) < 1f0
@inline _atanh32_widened_ratio(x) = Double32(_atanh_ratio(Double64(x)))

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
        @inline routes(::typeof($F), ::Type{Double16}) = _widened_scalar_routes($F)
        @inline Base.$F(x::Double16) = evaluate(routes($F, Double16), x)
    end
end
