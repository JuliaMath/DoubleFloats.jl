const _ARITHMETIC_RANGE = (-Inf, Inf)
const _ARITHMETIC_MEASURED = (-2.0, 2.0)
const _ARITHMETIC_PRECONDITION = "Normalized finite arguments, round to nearest, and no intermediate overflow or underflow"
const _ARITHMETIC_REPORT = "docs/reports/arithmetic.md"
const _JMP2017 = "Joldeş, Muller, and Popescu (2017), DOI 10.1145/3121432"
const _MR2022 = "Muller and Rideau (2022), DOI 10.1145/3484514"
const _ADDITION_SOURCE = _JMP2017 * ", Algorithm 6"
const _SUBTRACTION_SOURCE = _JMP2017 * ", Algorithm 6 with a negated second argument"
const _PRODUCT_SOURCE = _MR2022 * ", Theorem 2.7"

_arithmetic_special(args...) = any(!isfinite, args)
_div_special(x, y) = _arithmetic_special(x, y) || iszero(y)
_inv_special(x) = !isfinite(x) || iszero(x)

function _arithmetic_routes(f, special, tier, bound, source)
    return (
        Route("special values", special, f, _ARITHMETIC_RANGE, _ARITHMETIC_RANGE,
            exact, forward, 0.0, false, "", "IEEE value classes"),
        Route("finite arithmetic", Returns(true), f, _ARITHMETIC_RANGE, _ARITHMETIC_MEASURED,
            tier, forward, bound, false, _ARITHMETIC_PRECONDITION, source;
            samples = tier === sampled ? 10_000 : nothing),
    )
end

function routes(::typeof(+), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}}
    return _arithmetic_routes(+, _arithmetic_special, bounded, (3 + 13 * ldexp(1.0, -(precision(T) ÷ 2))) / 4,
        _ADDITION_SOURCE)
end

function routes(::typeof(-), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}}
    return _arithmetic_routes(-, _arithmetic_special, bounded, (3 + 13 * ldexp(1.0, -(precision(T) ÷ 2))) / 4,
        _SUBTRACTION_SOURCE)
end

routes(::typeof(*), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}} =
    _arithmetic_routes(*, _arithmetic_special, bounded, 1.25, _PRODUCT_SOURCE)
routes(::typeof(/), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}} =
    _arithmetic_routes(/, _div_special, sampled, 4.0, _ARITHMETIC_REPORT)
routes(::typeof(inv), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}} =
    _arithmetic_routes(inv, _inv_special, sampled, 4.0, _ARITHMETIC_REPORT)
routes(::typeof(sqrt), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}} =
    _arithmetic_routes(sqrt, _arithmetic_special, sampled, 4.0, _ARITHMETIC_REPORT)
routes(::typeof(fma), ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}} =
    _arithmetic_routes(fma, _arithmetic_special, sampled, T === Double16 ? 64.0 : 8.0, _ARITHMETIC_REPORT)
