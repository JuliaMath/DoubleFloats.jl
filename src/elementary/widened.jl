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
        if $(F ∉ (:exp, :exp2, :exp10) && F ∉ _DOUBLE32_WIDENED)
            @inline routes(::typeof($F), ::Type{Double32}) = _widened_scalar_routes($F)
            @inline Base.$F(x::Double32) = evaluate(routes($F, Double32), x)
        end
        @inline routes(::typeof($F), ::Type{Double16}) = _widened_scalar_routes($F)
        @inline Base.$F(x::Double16) = evaluate(routes($F, Double16), x)
    end
end
