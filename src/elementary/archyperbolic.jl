@inline _archyperbolic_large_limit(::DoubleFloat{F}) where {F} = 4.0 / eps(F)
@inline _asinh_large(x) = abs(HI(x)) >= _archyperbolic_large_limit(x)
@inline _acosh_large(x) = HI(x) >= _archyperbolic_large_limit(x)
@inline _atanh_local(x) = abs(HI(x)) <= 0.5
@inline _unit_subnormal_offset(x::Double64) = abs(HI(x)) == 1.0 && issubnormal(LO(x))
@inline _positive_unit_subnormal_offset(x::Double64) = HI(x) == 1.0 && issubnormal(LO(x))
@inline _subnormal_head(x::Double64) = issubnormal(HI(x))

@inline function _log_twice_inverse_subnormal(x::Float64)
    # Decode |x| * 2^1022 without doing arithmetic on a subnormal.
    scaled = ldexp(Float64(reinterpret(UInt64, abs(x))), -52)
    return (1023.0 - log2(Double64(scaled))) * logtwo(Double64)
end

@inline function _asinh_logarithm(x)
    isinf(x) && return x
    return copysign(log(abs(x)) + logtwo(typeof(x)), x)
end

@inline function _asinh_radical(x)
    isnan(x) && return x
    ax = abs(x)
    # The small argument stays in the sum rather than being added to one.
    x2 = square(ax)
    u = ax + x2 / (1.0 + sqrt(1.0 + x2))
    return copysign(log1p(u), x)
end

# For 2^-400 <= |x| < 2^53 the square lies in [2^-800, 2^106), 1 + x^2 and
# its root are at least one and finite, the denominator is at least two and
# the quotient at least 2^-801. Every intermediate is an ordinary number,
# so each guarded operator would return its kernel's result, and the bare
# kernels of arith/batchops.jl give the same words on a shorter chain.
@inline function _asinh_radical(x::Double64)
    isnan(x) && return x
    ax = abs(x)
    h = HI(ax)
    if (0x1p-400 <= h) & (h < 0x1p53)
        one64 = Double64(1.0)
        x2 = _batch_square(ax)
        u = _batch_add(ax, _batch_div(x2, _batch_add(one64, _batch_sqrt(_batch_add(one64, x2)))))
        return copysign(log1p(u), x)
    end
    x2 = square(ax)
    u = ax + x2 / (1.0 + sqrt(1.0 + x2))
    return copysign(log1p(u), x)
end

@inline function _acosh_logarithm(x)
    isinf(x) && return x
    return log(x) + logtwo(typeof(x))
end

@inline function _acosh_radical(x)
    isnan(x) && return x
    x < 1.0 && throw(DomainError(x, "acosh(x) is defined only for x >= 1"))
    # The difference from one is exact throughout the cancellation band.
    u = x - 1.0
    return log1p(u + sqrt(u * (2.0 + u)))
end

@inline function _acosh_subnormal_offset(x)
    signbit(LO(x)) && throw(DomainError(x, "acosh(x) is defined only for x >= 1"))
    # The leading term has a normal result even for the smallest offset.
    return Double64(sqrt(2 * _unit_offset128(x)))
end

@inline function _atanh_ratio(x)
    ax = abs(x)
    return copysign(mul_by_half(log1p(mul_by_two(ax) / (1.0 - ax))), x)
end

@inline function _atanh_logarithms(x)
    isnan(x) && return x
    ax = abs(x)
    ax > 1.0 && throw(DomainError(x, "atanh(x) is defined only for -1 <= x <= 1"))
    return copysign(mul_by_half(log1p(ax) - log1p(-ax)), x)
end

@inline function _atanh_subnormal_offset(x)
    signbit(HI(x)) == signbit(LO(x)) &&
        throw(DomainError(x, "atanh(x) is defined only for -1 <= x <= 1"))
    return copysign(mul_by_half(_log_twice_inverse_subnormal(LO(x))), x)
end

@inline _acsch_reciprocal(x) = asinh(inv(x))
@inline _acsch_subnormal(x) = copysign(_log_twice_inverse_subnormal(HI(x)), x)

@inline function _asech_reciprocal_offset(x)
    isnan(x) && return x
    (x < 0.0 || x > 1.0) && throw(DomainError(x, "asech(x) is defined only for 0 <= x <= 1"))
    iszero(HI(x)) && return _special_value(typeof(x), Inf)
    # Form the difference before dividing to keep the offset near one.
    v = (1.0 - x) / x
    if HI(v) >= _archyperbolic_large_limit(x)
        return log(v) + logtwo(typeof(x))
    end
    return log1p(v + sqrt(v * (2.0 + v)))
end

@inline function _asech_subnormal(x)
    signbit(x) && throw(DomainError(x, "asech(x) is defined only for 0 <= x <= 1"))
    return _log_twice_inverse_subnormal(HI(x))
end

@inline function _asech_subnormal_offset(x)
    !signbit(LO(x)) && throw(DomainError(x, "asech(x) is defined only for 0 <= x <= 1"))
    return Double64(sqrt(-2 * _unit_offset128(x)))
end

@inline function _acoth_ratio(x)
    isnan(x) && return x
    (-1.0 < x < 1.0) && throw(DomainError(x, "acoth(x) is defined only for |x| >= 1"))
    return copysign(mul_by_half(log1p(2.0 / (abs(x) - 1.0))), x)
end

@inline function _acoth_subnormal_offset(x)
    signbit(HI(x)) != signbit(LO(x)) &&
        throw(DomainError(x, "acoth(x) is defined only for |x| >= 1"))
    # The omitted log1p(|x - sign(x)| / 2) term is below working precision.
    return copysign(mul_by_half(_log_twice_inverse_subnormal(LO(x))), x)
end

const _ARCHYP_ALL = (-Inf, Inf)
const _ARCHYP_SAMPLE = (-64.0, 64.0)
const _ARCHYP_SUBNORMAL = (-floatmin(Float64), floatmin(Float64))
const _ARCHYP_UNIT = (-1.0, 1.0)

@inline routes(::typeof(asinh), ::Type{Double64}) = (
    _host_elementary_route("large-argument logarithm", _asinh_large, _asinh_logarithm, _ARCHYP_ALL, _ARCHYP_ALL),
    _host_elementary_route("radical and log1p", Returns(true), _asinh_radical, _ARCHYP_ALL, _ARCHYP_SAMPLE),
)
@inline routes(::typeof(acosh), ::Type{Double64}) = (
    _host_elementary_route("scaled square root at one", _positive_unit_subnormal_offset,
        _acosh_subnormal_offset, (1.0, 1.0), (1.0, 1.0)),
    _host_elementary_route("large-argument logarithm", _acosh_large, _acosh_logarithm, (1.0, Inf), (1.0, Inf)),
    _host_elementary_route("radical of the offset and log1p", Returns(true), _acosh_radical, _ARCHYP_ALL, (1.0, 64.0)),
)
@inline routes(::typeof(atanh), ::Type{Double64}) = (
    _host_elementary_route("central log1p ratio", _atanh_local, _atanh_ratio, (-0.5, 0.5), (-0.5, 0.5)),
    _host_elementary_route("scaled logarithm at a pole", _unit_subnormal_offset,
        _atanh_subnormal_offset, _ARCHYP_UNIT, _ARCHYP_UNIT),
    _host_elementary_route("difference of logarithms", Returns(true), _atanh_logarithms, _ARCHYP_ALL, _ARCHYP_UNIT),
)
@inline routes(::typeof(acsch), ::Type{Double64}) = (
    _host_elementary_route("scaled logarithm of a tiny reciprocal", _subnormal_head,
        _acsch_subnormal, _ARCHYP_SUBNORMAL, _ARCHYP_SUBNORMAL),
    _host_elementary_route("inverse sinh of the reciprocal", Returns(true), _acsch_reciprocal,
        _ARCHYP_ALL, _ARCHYP_SAMPLE),
)
@inline routes(::typeof(asech), ::Type{Double64}) = (
    _host_elementary_route("scaled square root at one", _positive_unit_subnormal_offset,
        _asech_subnormal_offset, (1.0, 1.0), (1.0, 1.0)),
    _host_elementary_route("scaled logarithm of a tiny reciprocal", _subnormal_head,
        _asech_subnormal, _ARCHYP_SUBNORMAL, _ARCHYP_SUBNORMAL),
    _host_elementary_route("reciprocal offset and logarithm", Returns(true), _asech_reciprocal_offset,
        _ARCHYP_ALL, (0.0, 1.0)),
)
@inline routes(::typeof(acoth), ::Type{Double64}) = (
    _host_elementary_route("scaled logarithm at a pole", _unit_subnormal_offset,
        _acoth_subnormal_offset, _ARCHYP_UNIT, _ARCHYP_UNIT),
    _host_elementary_route("log1p of the reciprocal offset", Returns(true), _acoth_ratio, _ARCHYP_ALL, _ARCHYP_SAMPLE),
)

for f in (:asinh, :acosh, :atanh, :acsch, :asech, :acoth)
    @eval Base.$f(x::Double64) = evaluate(routes($f, Double64), x)
end

Base.asinh(x::DoubleFloat) = _asinh_large(x) ? _asinh_logarithm(x) : _asinh_radical(x)
Base.acosh(x::DoubleFloat) = _acosh_large(x) ? _acosh_logarithm(x) : _acosh_radical(x)
Base.atanh(x::DoubleFloat) = _atanh_local(x) ? _atanh_ratio(x) : _atanh_logarithms(x)
Base.acsch(x::DoubleFloat) = _acsch_reciprocal(x)
Base.asech(x::DoubleFloat) = _asech_reciprocal_offset(x)
Base.acoth(x::DoubleFloat) = _acoth_ratio(x)

# In these positive windows each log1p argument has a positive head below
# 0.06. In the near-one formulas the differences and radicands stay
# positive even at the largest allowed low-limb correction.
@inline function _batch_asinh(x)
    x2 = _batch_square(x)
    return _log1p_near(_batch_add(x, _batch_div(x2, _batch_add(1.0, _batch_sqrt(_batch_add(1.0, x2))))))
end
@inline _batch_acsch(x) = _batch_asinh(_batch_inv(x))

@inline _batch_acosh_offset(u) = _log1p_near(_batch_add(u, _batch_sqrt(_batch_mul(u, _batch_add(2.0, u)))))
@inline _batch_acosh(x) = _batch_acosh_offset(_batch_sub(x, 1.0))
@inline _batch_asech(x) = _batch_acosh_offset(_batch_div(_batch_sub(1.0, x), x))
@inline _batch_atanh(x) = mul_by_half(_log1p_near(_batch_div(mul_by_two(x), _batch_sub(1.0, x))))
# The scalar expression divides the word 2.0 by a pair, which is the
# division of two pairs with a zero low word in the numerator.
@inline function _batch_acoth(x)
    ratio = unsafe_double(Float64, div_pair_core((2.0, 0.0), HILO(_batch_sub(x, 1.0)))...)
    return mul_by_half(_log1p_near(ratio))
end

for (scalar, kernel, lower, upper) in (
    (asinh, _batch_asinh, 0.005, 0.045),
    (acosh, _batch_acosh, 1.00002, 1.001),
    (atanh, _batch_atanh, 0.005, 0.025),
    (acsch, _batch_acsch, 30.0, 50.0),
    (asech, _batch_asech, 0.999, 0.99998),
    (acoth, _batch_acoth, 40.0, 100.0),
)
    name = "bounded Double64 $(scalar)"
    @eval begin
        @inline routes(::typeof($scalar), ::Type{Double64}, ::Batch) = (
            Route($name, x -> _batch_bounded(x, $lower, $upper), $kernel,
                ($lower, $upper), ($lower, $upper), sampled, forward, _ELEMENTARY_FORWARD_LIMIT,
                true, "Normalized finite argument", "planning/checkpoint.md"),
        )
        @inline routes(::typeof($scalar), ::Type{Double64}, ::_BatchCall{Double64,Nothing}) =
            _BatchKernel(only(routes($scalar, Double64, Batch())))
    end
end
