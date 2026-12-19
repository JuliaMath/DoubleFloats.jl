const maxhyp_fp64max = 710.4758600739439

@inline _hyp_local(x) = abs(HI(x)) <= 1.0
@inline _hyp_asymptotic(x) = 37.5 <= abs(HI(x)) < 709.0
@inline _hyp_quad(x) = 709.0 <= abs(HI(x)) <= maxhyp_fp64max
@inline _hyp_overflow(x) = abs(HI(x)) > maxhyp_fp64max
@inline _hyp_special(x) = isnan(x) || _hyp_overflow(x)

@inline _sinh_special(x) = isnan(x) ? x : Double64(copysign(Inf, HI(x)))
@inline _cosh_special(x) = isnan(x) ? abs(x) : Double64(Inf)
@inline _sinh_quad(x) = copysign(_cosh_quad(x), x)
@inline _cosh_quad(x) = Double64(exp(Float128(abs(x))) * 0.5)
@inline _sinh_asymptotic(x) = copysign(_cosh_asymptotic(x), x)
@inline _cosh_asymptotic(x) = mul_by_half(exp(abs(x)))

# The routes before this one leave 1 < |x| < 37.5, so w = exp(|x|) and its
# reciprocal are ordinary numbers and the unguarded operations apply.
@inline function _sinh_ordinary(x)
    w = exp(abs(x))
    return copysign(mul_by_half(_batch_sub(w, _batch_inv(w))), x)
end

@inline function _cosh_ordinary(x)
    w = exp(abs(x))
    return mul_by_half(_batch_add(w, _batch_inv(w)))
end

# Here 0 <= w < exp(-2), so 1 - w and 1 + w lie in (0.86, 1.14) whether
# or not w has underflowed, and their quotient is ordinary.
@inline function _tanh_ordinary(x)
    isnan(x) && return x
    w = exp(-mul_by_two(abs(x)))
    return copysign(_batch_div(_batch_sub(1.0, w), _batch_add(1.0, w)), x)
end

@inline _csch_overflow(x) = copysign(zero(x), x)
@inline _sech_overflow(x) = zero(x)
@inline _coth_overflow(x) = copysign(one(x), x)
@inline _csch_ordinary(x) = inv(sinh(x))
@inline _sech_ordinary(x) = inv(cosh(x))
# Above one in magnitude, (1 + w) / (1 - w) with w = exp(-2|x|) < exp(-2):
# both terms are ordinary and the quotient loses nothing. At or below one
# 1 - w cancels (thousands of units near zero), so the reciprocal of tanh,
# which has its own central kernel, is used there.
@inline function _coth_ordinary(x)
    if abs(HI(x)) > 1.0
        w = exp(-mul_by_two(abs(x)))
        return copysign(_batch_div(_batch_add(1.0, w), _batch_sub(1.0, w)), x)
    end
    return inv(tanh(x))
end

@inline function _hyperbolic_route(name, admits, kernel, band, measured = band; precondition = "Normalized input")
    return Route(name, admits, kernel, band, measured, sampled, forward, _ELEMENTARY_FORWARD_LIMIT, false,
        precondition, "docs/reports/host-hyperbolic.md"; samples = 10_000)
end

@inline _hyperbolic_special_route(name, admits, kernel) =
    Route(name, admits, kernel, (-Inf, Inf), (Inf, Inf), exact, forward, 0.0, false,
        "Special result of the host overflow policy", "docs/reports/host-hyperbolic.md")

@inline function _sinhcosh_routes(local_kernel, special, quad, asymptotic, ordinary)
    return (
        _hyperbolic_route("central hyperbolic kernel", _hyp_local, local_kernel, (-1.0, 1.0)),
        _hyperbolic_special_route("NaN or overflow", _hyp_special, special),
        _hyperbolic_route("scaled Float128 exponential", _hyp_quad, quad,
            (-maxhyp_fp64max, maxhyp_fp64max), (709.0, 710.25);
            precondition = "Argument representable in Float128 for the sampled bound"),
        _hyperbolic_route("half of the exponential", _hyp_asymptotic, asymptotic, (-709.0, 709.0), (37.5, 709.0)),
        _hyperbolic_route("exponential and reciprocal", Returns(true), ordinary, (-Inf, Inf), (-5.0, 5.0)),
    )
end

@inline routes(::typeof(sinh), ::Type{Double64}) =
    _sinhcosh_routes(_sinh_local, _sinh_special, _sinh_quad, _sinh_asymptotic, _sinh_ordinary)
@inline routes(::typeof(cosh), ::Type{Double64}) =
    _sinhcosh_routes(_cosh_local, _cosh_special, _cosh_quad, _cosh_asymptotic, _cosh_ordinary)
@inline routes(::typeof(tanh), ::Type{Double64}) = (
    _hyperbolic_route("central hyperbolic kernel", _hyp_local, _tanh_local, (-1.0, 1.0)),
    _hyperbolic_route("ratio from decaying exponential", Returns(true), _tanh_ordinary, (-Inf, Inf), (-3.0, 3.0)),
)

@inline function _reciprocal_hyperbolic_routes(limit, ordinary)
    return (
        _hyperbolic_special_route("overflow limit", _hyp_overflow, limit),
        _hyperbolic_route("hyperbolic reciprocal or ratio", Returns(true), ordinary, (-Inf, Inf), (-3.0, 3.0)),
    )
end

@inline routes(::typeof(csch), ::Type{Double64}) = _reciprocal_hyperbolic_routes(_csch_overflow, _csch_ordinary)
@inline routes(::typeof(sech), ::Type{Double64}) = _reciprocal_hyperbolic_routes(_sech_overflow, _sech_ordinary)
@inline routes(::typeof(coth), ::Type{Double64}) = _reciprocal_hyperbolic_routes(_coth_overflow, _coth_ordinary)

# (sinh(x), cosh(x)), each equal to the separate function. Where both
# take the exponential-and-reciprocal route they share one exponential.
@inline _sinhcosh(x::DoubleFloat) = sinh(x), cosh(x)
@inline function _sinhcosh(x::Double64)
    if 1.0 < abs(HI(x)) < 37.5
        w = exp(abs(x))
        wi = _batch_inv(w)
        return copysign(mul_by_half(_batch_sub(w, wi)), x), mul_by_half(_batch_add(w, wi))
    end
    return sinh(x), cosh(x)
end

Base.sinh(x::Double64) = evaluate(routes(sinh, Double64), x)
Base.cosh(x::Double64) = evaluate(routes(cosh, Double64), x)
Base.tanh(x::Double64) = evaluate(routes(tanh, Double64), x)
Base.csch(x::Double64) = evaluate(routes(csch, Double64), x)
Base.sech(x::Double64) = evaluate(routes(sech, Double64), x)
Base.coth(x::Double64) = evaluate(routes(coth, Double64), x)

# The formulas match the scalar positive branches. The shared pair also
# admits doubled arguments up to 10 in complex kernels, far below the
# sinh/cosh shortcut at 37.5. All reciprocals and denominators are finite.
@inline _batch_hyp_range(x) = _batch_bounded(x, 1.1, 5.0)
@inline function _batch_sinhcosh(x)
    w = _batch_exp(x)
    wi = _batch_inv(w)
    return mul_by_half(_batch_sub(w, wi)), mul_by_half(_batch_add(w, wi))
end
@inline _batch_sinh(x) = first(_batch_sinhcosh(x))
@inline _batch_cosh(x) = last(_batch_sinhcosh(x))
@inline function _batch_tanh(x)
    w = _batch_exp(_batch_neg(mul_by_two(x)))
    return _batch_div(_batch_sub(1.0, w), _batch_add(1.0, w))
end
@inline _batch_csch(x) = _batch_inv(_batch_sinh(x))
@inline _batch_sech(x) = _batch_inv(_batch_cosh(x))
# The scalar form above one, on the positive band of _batch_hyp_range.
@inline function _batch_coth(x)
    w = _batch_exp(_batch_neg(mul_by_two(x)))
    return _batch_div(_batch_add(1.0, w), _batch_sub(1.0, w))
end

for (scalar, kernel) in ((csch, _batch_csch), (sech, _batch_sech), (coth, _batch_coth))
    @eval routes(::typeof($scalar), ::Type{Double64}, ::_BatchCall{Double64,Nothing}) = _BatchKernel(_batch_hyp_range, $kernel)
end

@inline _batch_local_hyp_range(x) = _batch_abs_bounded(x, 0.005, 1.0)
for (scalar, local_kernel, ordinary) in
    ((sinh, _sinh_local, _batch_sinh), (cosh, _cosh_local, _batch_cosh), (tanh, _tanh_local, _batch_tanh))
    @eval routes(::typeof($scalar), ::Type{Double64}, ::_BatchCall{Double64,Nothing}) = _BatchAlternatives(
        _BatchKernel(_batch_local_hyp_range, $local_kernel),
        _BatchKernel(_batch_hyp_range, $ordinary),
    )
end
