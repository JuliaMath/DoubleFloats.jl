# These kernels keep the reduction, polynomial and reconstruction in
# Float32. The constants and range cuts are generated offline.

@inline function _gpu32_series(x, coefficients::NTuple{N,NTuple{2,Float32}}) where {N}
    p = coefficients[N]
    for k in (N-1):-1:1
        p = _horner_step_dd(@inbounds(coefficients[k]), p, x)
    end
    return p
end

@inline function _gpu32_below(h, l, cut)
    a, b, c = cut
    return h < a || (h == a && (l < b || (l == b && c > 0f0)))
end

@inline function _gpu32_subnormal_exp(hi, lo, e)
    # Round on the Float32 subnormal lattice. Encoding the integer index
    # also transports subnormal results on a backend that flushes arithmetic.
    scale = ldexp(1f0, e + Int32(149))
    h = hi * scale
    k = round(h)
    r = fma(lo, scale, h - k)
    index = unsafe_trunc(UInt32, k)
    step = abs(r) > 0.5f0 || (abs(r) == 0.5f0 && isodd(index))
    step && (index = r < 0f0 ? index - UInt32(1) : index + UInt32(1))
    return reinterpret(Float32, index), 0f0
end

@inline function _gpu32_exp_words(h::Float32, l::Float32, ::Val{I}) where {I}
    isnan(h) && return h, 0f0
    if I == 2 && h == -150f0
        lbits = reinterpret(UInt32, l)
        return reinterpret(Float32, UInt32(0 < lbits < 0x80000000)), 0f0
    end
    zero_cut = _GPU32_EXP_ZERO[I]
    (_gpu32_below(h, l, zero_cut) || (h, l, 0f0) == zero_cut) && return 0f0, 0f0
    !_gpu32_below(h, l, _GPU32_EXP_OVERFLOW[I]) && return Inf32, 0f0

    return _gpu32_exp_finite_words(h, l, Val(I), Int32(0))
end

@inline function _gpu32_exp_finite_words(h, l, ::Val{I}, scale) where {I}
    z, zl, zt = I == 2 ? (h, l, 0f0) : _mf_mul3((h, l), I == 1 ? _GPU32_LOG2_E : _GPU32_LOG2_TEN)
    kf = round(16f0 * z)
    k = unsafe_trunc(Int32, kf)
    r, rlo = two_sum_(fma(kf, -0.0625f0, z), zl)
    residual = (r, rlo + zt)
    p = _horner_step_dd((1f0, 0f0), _exp2_poly_tail(residual), residual)
    tab = @inbounds _GPU32_EXP2_TABLE[(k & Int32(15)) + Int32(1)]
    hi, lo = mul_pair_core(tab, p)
    e = (k >> Int32(4)) + scale
    e <= Int32(-126) && return _gpu32_subnormal_exp(hi, lo, e)
    hi, lo = _exp2_scale((hi, lo), e)
    return isfinite(hi) ? (hi, lo) : words(floatmax(GPUDouble32))
end

@inline function _gpu32_expm1_words(h, l)
    isnan(h) && return h, 0f0
    iszero(h) && return h, 0f0
    h == -Inf32 && return -1f0, 0f0
    abs(h) <= 0.5f0 && return mul_pair_core((h, l), _gpu32_series((h, l), _GPU32_EXPM1_COEFFS))
    return add_w(_gpu32_exp_words(h, l, Val(1))..., -1f0, 0f0)
end

@inline function _gpu32_atanh_series(t)
    u = square_core(t)
    return mul_pair_core(t, _gpu32_series(u, _GPU32_ATANH_COEFFS))
end

@inline function _gpu32_log1p_near(h, l)
    abs(h) < Float32(0x1p-48) && return h, l
    return _gpu32_atanh_series(div_pair_core((h, l), add_pair_core((2f0, 0f0), (h, l))))
end

@inline function _gpu32_log_reduced(h, l)
    if abs(h - 1f0) <= 0.125f0
        return 0f0, _gpu32_log1p_near(add_pair_core((h, l), (-1f0, 0f0))...)
    end
    (mh, ml), e = frexp_w(h, l)
    m = (2f0 * mh, 2f0 * ml)
    j = unsafe_trunc(Int32, round(16f0 * (first(m) - 1f0)))
    c = fma(Float32(j), 0.0625f0, 1f0)
    t = div_pair_core(add_pair_core(m, (-c, 0f0)), add_pair_core(m, (c, 0f0)))
    anchor = @inbounds _GPU32_LOG_TABLE[j + Int32(1)]
    return Float32(e - 1), add_pair_core(anchor, _gpu32_atanh_series(t))
end

@inline function _gpu32_log_words(h, l, ::Val{I}) where {I}
    bits = reinterpret(UInt32, h) & 0x7fffffff
    iszero(bits) && return -Inf32, 0f0
    signbit(h) && !isnan(h) && return NaN32, 0f0
    !isfinite(h) && return h, 0f0
    if bits < 0x00800000
        # Decode the significand rather than using a subnormal operand.
        e, p = _gpu32_log_reduced(Float32(bits) * Float32(0x1p-100), 0f0)
        e -= 49f0
    else
        e, p = _gpu32_log_reduced(h, l)
    end
    if I == 2
        a, b, c = _mf_mul3(p, _GPU32_LOG2_E)
        return add_pair_core((e, 0f0), add_pair_core((a, b), (c, 0f0)))
    end
    a, b, c = _mf_mul3((e, 0f0), _GPU32_LN2)
    q = add_pair_core(add_pair_core((a, b), p), (c, 0f0))
    I == 1 && return q
    return div_pair_core(q, (_GPU32_LN10[1], _GPU32_LN10[2]))
end

@inline function _gpu32_log1p_words(h, l)
    h == -1f0 && return _gpu32_log_words(l, 0f0, Val(1))
    abs(h) <= 0.125f0 && return _gpu32_log1p_near(h, l)
    return _gpu32_log_words(add_w(1f0, 0f0, h, l)..., Val(1))
end

@inline _gpu32_exp(x) = pack(GPUDouble32, _gpu32_exp_words(words(x)..., Val(1)))
@inline _gpu32_exp2(x) = pack(GPUDouble32, _gpu32_exp_words(words(x)..., Val(2)))
@inline _gpu32_exp10(x) = pack(GPUDouble32, _gpu32_exp_words(words(x)..., Val(3)))
@inline _gpu32_expm1(x) = pack(GPUDouble32, _gpu32_expm1_words(words(x)...))
@inline _gpu32_log(x) = pack(GPUDouble32, _gpu32_log_words(words(x)..., Val(1)))
@inline _gpu32_log2(x) = pack(GPUDouble32, _gpu32_log_words(words(x)..., Val(2)))
@inline _gpu32_log10(x) = pack(GPUDouble32, _gpu32_log_words(words(x)..., Val(3)))
@inline _gpu32_log1p(x) = pack(GPUDouble32, _gpu32_log1p_words(words(x)...))

function _gpu32_explog_route(kernel, measured)
    return (Route("Float32 word kernel", Returns(true), kernel, (-Inf, Inf), measured, sampled,
        forward, _ELEMENTARY_FORWARD_LIMIT, false, "Normalized arguments and round to nearest", "docs/reports/native-explog.md";
        samples = 10_000),)
end

routes(::typeof(exp), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_exp, (-105.0, 89.0))
routes(::typeof(exp2), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_exp2, (-150.0, 128.0))
routes(::typeof(exp10), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_exp10, (-45.0, 39.0))
routes(::typeof(expm1), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_expm1, (-20.0, 80.0))
routes(::typeof(log), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_log, (0.01, 4.0))
routes(::typeof(log2), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_log2, (0.01, 4.0))
routes(::typeof(log10), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_log10, (0.01, 4.0))
routes(::typeof(log1p), ::Type{GPUDouble32}) = _gpu32_explog_route(_gpu32_log1p, (-0.99, 4.0))

@inline Base.exp(x::GPUDouble32) = evaluate(routes(exp, GPUDouble32), x)
@inline Base.exp2(x::GPUDouble32) = evaluate(routes(exp2, GPUDouble32), x)
@inline Base.exp10(x::GPUDouble32) = evaluate(routes(exp10, GPUDouble32), x)
@inline Base.expm1(x::GPUDouble32) = evaluate(routes(expm1, GPUDouble32), x)
@inline Base.log(x::GPUDouble32) = evaluate(routes(log, GPUDouble32), x)
@inline Base.log2(x::GPUDouble32) = evaluate(routes(log2, GPUDouble32), x)
@inline Base.log10(x::GPUDouble32) = evaluate(routes(log10, GPUDouble32), x)
@inline Base.log1p(x::GPUDouble32) = evaluate(routes(log1p, GPUDouble32), x)
