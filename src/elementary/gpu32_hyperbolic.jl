const _GPU32_TWO = GPUDouble32(2f0)
const _GPU32_LN2_VALUE = pack(GPUDouble32, (_GPU32_LN2[1], _GPU32_LN2[2]))

const _GPU32_HYPERBOLIC_OVERFLOW = setprecision(BigFloat, 256) do
    cutoff = log(ldexp(BigFloat(1), 129) - ldexp(BigFloat(1), 104))
    h = Float32(cutoff)
    l = Float32(cutoff - h)
    h, l, Float32(cutoff - h - l)
end

@inline function _gpu32_halfexp(a)
    h, l = words(a)
    !_gpu32_below(h, l, _GPU32_HYPERBOLIC_OVERFLOW) && return GPUDouble32(Inf32)
    return pack(GPUDouble32, _gpu32_exp_finite_words(h, l, Val(1), Int32(-1)))
end

# Below 18 in magnitude, t = expm1(|x|) is an ordinary pair: at least
# 2^-24 in sinh and tanh, which return a smaller argument unchanged, and
# at most exp(36). Sums, products, and quotients of ordinary pairs take the
# word kernels, without the tests of the GPUDouble32 operators for zeros,
# infinities, and NaN. Halving multiplies both words by 1/2 exactly.
@inline _gpu32_half(p) = (0.5f0 * p[1], 0.5f0 * p[2])
@inline _gpu32_one_plus(t) = add_pair_core((1f0, 0f0), t)

@inline function _gpu32_sinh(x)
    h = HI(x)
    (!isfinite(h) || abs(h) < Float32(0x1p-24)) && return x
    a = abs(x)
    abs(h) >= 18f0 && return copysign(_gpu32_halfexp(a), x)
    t = _gpu32_expm1_words(words(a)...)
    q = div_pair_core(t, _gpu32_one_plus(t))
    return copysign(pack(GPUDouble32, _gpu32_half(add_pair_core(t, q))), x)
end

@inline function _gpu32_cosh(x)
    isnan(x) && return x
    a = abs(x)
    HI(a) >= 18f0 && return _gpu32_halfexp(a)
    t = _gpu32_expm1_words(words(a)...)
    q = div_pair_core(t, _gpu32_one_plus(t))
    return pack(GPUDouble32, _gpu32_one_plus(_gpu32_half(mul_pair_sym_core(t, q))))
end

@inline function _gpu32_tanh(x)
    h = HI(x)
    (isnan(h) || abs(h) < Float32(0x1p-24)) && return x
    abs(h) >= 18f0 && return copysign(_GPU32_ONE, x)
    a = abs(x)
    t = _gpu32_expm1_words(2f0 * HI(a), 2f0 * LO(a))
    return copysign(pack(GPUDouble32, div_pair_core(t, add_pair_core((2f0, 0f0), t))), x)
end

@inline function _gpu32_asinh(x)
    h = HI(x)
    (!isfinite(h) || abs(h) < Float32(0x1p-24)) && return x
    a = abs(x)
    if abs(h) >= Float32(0x1p25)
        return copysign(log(a) + _GPU32_LN2_VALUE, x)
    end
    r = sqrt(_GPU32_ONE + square(a))
    return copysign(log1p(a + a * (a / (_GPU32_ONE + r))), x)
end

@inline function _gpu32_acosh(x)
    h = HI(x)
    h >= Float32(0x1p25) && return log(x) + _GPU32_LN2_VALUE
    r = _gpu32_arc_radical(x, true)
    h < 1f0 && return _GPU32_NAN
    return log1p((x - _GPU32_ONE) + r)
end

@inline function _gpu32_log_unit_offset(l)
    return pack(GPUDouble32, _gpu32_log_words(abs(l), 0f0, Val(1)))
end

@inline function _gpu32_atanh(x)
    a = abs(x)
    h, l = words(a)
    (isnan(h) || h < Float32(0x1p-24)) && return x
    if h <= 0.0625f0
        return pack(GPUDouble32, _exp2_scale(_gpu32_atanh_series(words(x)), Int32(-1)))
    end
    if h >= 1f0
        (h > 1f0 || (!signbit(l) && !iszero(reinterpret(UInt32, abs(l))))) && return _GPU32_NAN
        return copysign(ldexp(log1p(a) - _gpu32_log_unit_offset(l), Int32(-1)), x)
    end
    return copysign(ldexp(log1p(ldexp(a, Int32(1)) / (_GPU32_ONE - a)), Int32(-1)), x)
end

@inline function _gpu32_acsch(x)
    a = abs(x)
    HI(a) <= Float32(0x1p-25) && return copysign(_GPU32_LN2_VALUE - log(a), x)
    return _gpu32_asinh(inv(x))
end

@inline function _gpu32_asech(x)
    signbit(x) && !iszero(_gpu32_abs_bits(x)) && return _GPU32_NAN
    HI(x) <= Float32(0x1p-25) && return _GPU32_LN2_VALUE - log(abs(x))
    r = _gpu32_arc_radical(x, false)
    return log1p(((_GPU32_ONE - x) + r) / x)
end

@inline function _gpu32_acoth(x)
    a = abs(x)
    h, l = words(a)
    h >= 16f0 && return _gpu32_atanh(inv(x))
    h < 1f0 && return _GPU32_NAN
    if h == 1f0
        signbit(l) && !iszero(reinterpret(UInt32, abs(l))) && return _GPU32_NAN
        return copysign(ldexp(log1p(a) - _gpu32_log_unit_offset(l), Int32(-1)), x)
    end
    return copysign(ldexp(log1p(_GPU32_TWO / (a - _GPU32_ONE)), Int32(-1)), x)
end

for (name, kernel) in ((:sinh, _gpu32_sinh), (:cosh, _gpu32_cosh), (:tanh, _gpu32_tanh),
                       (:asinh, _gpu32_asinh), (:acosh, _gpu32_acosh), (:atanh, _gpu32_atanh),
                       (:acsch, _gpu32_acsch), (:asech, _gpu32_asech), (:acoth, _gpu32_acoth))
    @eval begin
        routes(::typeof($name), ::Type{GPUDouble32}) =
            _gpu32_route("Float32 hyperbolic kernel", $kernel, (-18.0, 18.0))
        @inline Base.$name(x::GPUDouble32) = evaluate(routes($name, GPUDouble32), x)
    end
end

const _GPU32_RECIP_HYPERBOLIC_ZERO = setprecision(BigFloat, 256) do
    cutoff = -151 * log(BigFloat(2))
    h = Float32(cutoff)
    l = Float32(cutoff - h)
    h, l, Float32(cutoff - h - l)
end

@inline function _gpu32_twice_exp_negative(a)
    h, l = words(-a)
    _gpu32_below(h, l, _GPU32_RECIP_HYPERBOLIC_ZERO) && return zero(a)
    return pack(GPUDouble32, _gpu32_exp_finite_words(h, l, Val(1), Int32(1)))
end

@inline function _gpu32_elementary_reciprocal(x::GPUDouble32)
    h, l = words(x)
    seed = inv(h)
    # An explicit FMA gives the residual the same rounding on host and device.
    residual = fma(-l, seed, fma(h, -seed, 1f0))
    hi = fma(residual, seed, seed)
    # For ordinary inputs the corrected head is close enough to the seed
    # for this subtraction to be exact.
    lo = fma(residual, seed, seed - hi)
    result = two_hilo_sum_(hi, lo)
    return pack(GPUDouble32, _ordinary(result[1]) ? result : div_w(1f0, 0f0, h, l))
end

@inline function _gpu32_csch(x)
    abs(HI(x)) >= 18f0 && return copysign(_gpu32_twice_exp_negative(abs(x)), x)
    return _gpu32_elementary_reciprocal(_gpu32_sinh(x))
end

@inline function _gpu32_sech(x)
    abs(HI(x)) >= 18f0 && return _gpu32_twice_exp_negative(abs(x))
    return _gpu32_elementary_reciprocal(_gpu32_cosh(x))
end

@inline _gpu32_coth(x) = _gpu32_elementary_reciprocal(_gpu32_tanh(x))

for (name, kernel) in ((:csch, _gpu32_csch), (:sech, _gpu32_sech), (:coth, _gpu32_coth),
                       (:csc, x -> _gpu32_elementary_reciprocal(sin(x))),
                       (:sec, x -> _gpu32_elementary_reciprocal(cos(x))),
                       (:cot, x -> _gpu32_elementary_reciprocal(tan(x))))
    @eval begin
        routes(::typeof($name), ::Type{GPUDouble32}) =
            _gpu32_route("Float32 reciprocal kernel", $kernel, (-18.0, 18.0))
        @inline Base.$name(x::GPUDouble32) = evaluate(routes($name, GPUDouble32), x)
    end
end
