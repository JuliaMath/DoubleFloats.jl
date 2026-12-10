# Work modulo four in units of 2^-448. The top limb holds two integer
# bits and the remaining fourteen hold the fraction. Dropping lower
# bits and truncating the table costs less than four fixed-point units.
const _PH32_FRAC_LIMBS = 14
const _GPU32_PI2 = map(x -> 0.5f0 * x, _GPU32_PI)

@inline function _float32_significand(x::Float32)
    u = reinterpret(UInt32, x) & 0x7fffffff
    e = Int32(u >> 23)
    m = (u & 0x007fffff) | ifelse(iszero(e), UInt32(0), 0x00800000)
    return m, max(e, Int32(1)) - Int32(150)
end

@inline _limb32(a, i) = 1 <= i <= length(a) ? @inbounds(a[i]) : UInt32(0)

@inline function _read32(a, bit)
    i = (bit >> 5) + 1
    shift = bit & 31
    return (_limb32(a, i) >> shift) | (_limb32(a, i + 1) << (32 - shift))
end

@inline function _gpu32_ph_word(x::Float32)
    m, e = _float32_significand(x)
    iszero(m) && return ntuple(_ -> UInt32(0), Val(15))
    carry = UInt64(0)
    Base.Cartesian.@nexprs 18 i -> begin
        c = UInt64(_GPU32_TWO_OVER_PI[19 - i]) * m + carry
        limb_i = c % UInt32
        carry = c >> 32
    end
    limb_19 = carry % UInt32
    p = Base.Cartesian.@ntuple 19 limb
    skip = Int32(128) - e
    return ntuple(i -> _read32(p, skip + 32 * (i - 1)), Val(15))
end

@inline function _gpu32_ph_sum(a::NTuple{15,UInt32}, b::NTuple{15,UInt32}, negate::Bool)
    carry = UInt64(negate)
    mask = ifelse(negate, typemax(UInt32), UInt32(0))
    Base.Cartesian.@nexprs 15 i -> begin
        t = UInt64(a[i]) + (b[i] ⊻ mask) + carry
        limb_i = t % UInt32
        carry = t >> 32
    end
    return Base.Cartesian.@ntuple 15 limb
end

@inline function _gpu32_ph_scaled(fraction, negative)
    k = _PH32_FRAC_LIMBS
    while k > 0 && iszero(@inbounds(fraction[k]))
        k -= 1
    end
    k == 0 && return (copysign(0f0, ifelse(negative, -1f0, 1f0)), 0f0), Int32(0)

    bit = 32 * k - 1 - leading_zeros(@inbounds(fraction[k]))
    a = ldexp(Float32(_read32(fraction, bit - 23) & 0x00ffffff), -23)
    b = ldexp(Float32(_read32(fraction, bit - 47) & 0x00ffffff), -47)
    c = ldexp(Float32(_read32(fraction, bit - 71) & 0x00ffffff), -71)
    h, l, t = _mf_mul3(two_prod_, two_sum_(a, b), _GPU32_PI2)
    h, l = two_hilo_sum_(h, l + fma(c, _GPU32_PI2[1], t))
    return (negative ? (-h, -l) : (h, l)), Int32(bit - 448)
end

@inline function _gpu32_payne_hanek(h::Float32, l::Float32)
    a, b = _gpu32_ph_word(h), _gpu32_ph_word(l)
    negative = signbit(h)
    v = _gpu32_ph_sum(a, b, negative != signbit(l))
    upper = (v[14] & 0x80000000) != 0
    q = ((v[15] % Int32) + Int32(upper)) & Int32(3)
    fraction = v
    if upper
        zeros = ntuple(_ -> UInt32(0), Val(15))
        fraction = _gpu32_ph_sum(zeros, fraction, true)
    end
    r, e = _gpu32_ph_scaled(fraction, negative != upper)
    return (negative ? -q : q) & Int32(3), r, e
end

const _GPU32_INV_PI2_HEAD = reinterpret(Float32, 0x3f22f983)

@inline function _gpu32_cw_admits(h, l)
    abs(h) <= Float32(_GPU32_CODY_WAITE_LIMIT) || return false
    m, exponent = _float32_significand(l)
    # The certificate covers inputs on the 2^-48 lattice. Near a
    # half-integer in the estimated quotient use the fixed-point reducer.
    cut = max(Int32(0), -Int32(48) - exponent)
    iszero(m & ((UInt32(1) << cut) - UInt32(1))) || return false
    t = h * _GPU32_INV_PI2_HEAD
    return abs(t - round(t)) < 0.499f0
end

@inline function _add_word3(p, x)
    h, e = two_sum_(p[1], x)
    m, t = two_sum_(p[2], e)
    m, l = two_sum_(m, p[3] + t)
    h, e = two_sum_(h, m)
    e, t = two_sum_(e, l)
    h, e = two_sum_(h, e)
    return h, e, t
end

# Kept by decision (reassessment ruling D8), not by measurement. On the
# host this path took 103 ns against 51 ns for the Payne-Hanek path it
# guards (2026-12-09), so on the host it is the slower of the two. Its
# cost on a device was not measured: a device kernel pays differently for
# the fifteen-word integer sum of the other path. Until that is measured
# the reduction, its certificate generator in gen/constants32.jl, and the
# tables it generates stay as they are.
@inline function _gpu32_cody_waite(h, l)
    k = round(h * _GPU32_INV_PI2_HEAD)
    p = (h, 0f0, 0f0)
    for word in _GPU32_CODY_WAITE_PI2
        ph, pl = two_prod_(-k, word)
        p = _add_word3(_add_word3(p, ph), pl)
    end
    p = _add_word3(p, l)
    return unsafe_trunc(Int32, k) & Int32(3), two_sum_(p[1], p[2] + p[3]), Int32(0)
end

@inline function _gpu32_reduce(h, l)
    abs(h) < 0.75f0 && return Int32(0), (h, l), Int32(0)
    return _gpu32_cw_admits(h, l) ? _gpu32_cody_waite(h, l) : _gpu32_payne_hanek(h, l)
end

@inline function _gpu32_scale_trig(p, e)
    h, l = p
    if e < -151
        return copysign(0f0, h), 0f0
    elseif e <= -126 && abs(h) < ldexp(1f0, -126 - e)
        # Transport a lattice-rounded subnormal even on a backend that
        # flushes subnormal arithmetic.
        negative = signbit(h)
        a, b = negative ? (-h, -l) : (h, l)
        y, z = _gpu32_subnormal_exp(a, b, e)
        return copysign(y, h), z
    elseif e > 130
        return copysign(Inf32, h), 0f0
    end
    ph, pl = _exp2_scale(p, e)
    return ph, isfinite(ph) ? pl : 0f0
end

@inline _negative32(x) = (-x[1], -x[2])

@inline function _gpu32_reduced_sincos(r, e)
    e < -25 && return _gpu32_scale_trig(r, e), (1f0, 0f0)
    t = _exp2_scale(r, e)
    z = square_core(t)
    return mul_pair_core(t, _gpu32_series(z, _GPU32_SIN_COEFFS)), _gpu32_series(z, _GPU32_COS_COEFFS)
end

@inline function _gpu32_sincos_words(h, l)
    !isfinite(h) && return (NaN32, 0f0), (NaN32, 0f0)
    abs(h) <= Float32(0x1p-24) && return (h, l), (1f0, 0f0)
    q, r, e = _gpu32_reduce(h, l)
    return _gpu32_quadrant(q, _gpu32_reduced_sincos(r, e)...)
end

@inline function _gpu32_quadrant(q, s, c)
    q == 0 && return s, c
    q == 1 && return c, _negative32(s)
    q == 2 && return _negative32(s), _negative32(c)
    return _negative32(c), s
end

@inline function _gpu32_tan_words(h, l)
    !isfinite(h) && return NaN32, 0f0
    abs(h) <= Float32(0x1p-24) && return h, l
    q, r, e = _gpu32_reduce(h, l)
    return _gpu32_reduced_tan(q, r, e)
end

@inline function _gpu32_reduced_tan(q, r, e)
    if e < -25
        iseven(q) && return _gpu32_scale_trig(r, e)
        return _gpu32_scale_trig(div_pair_core((-1f0, 0f0), r), -e)
    end
    s, c = _gpu32_reduced_sincos(r, e)
    return iseven(q) ? div_pair_core(s, c) : div_pair_core(_negative32(c), s)
end

@inline function _gpu32_sincos(x)
    s, c = _gpu32_sincos_words(words(x)...)
    return pack(GPUDouble32, s), pack(GPUDouble32, c)
end

# The sine series has one coefficient fewer than the cosine series. A zero
# in the last place leaves its Horner sum unchanged.
const _GPU32_SIN_PADDED = (_GPU32_SIN_COEFFS..., (0f0, 0f0))

# The sine of an argument in quadrant q: the sine series of the reduced
# argument in an even quadrant, the cosine series in an odd one, negated in
# the upper two. One series is evaluated, its coefficients selected by the
# parity, where `sincos` evaluates both. The cosine is the sine one
# quadrant on.
@inline function _gpu32_reduced_sin(q, r, e)
    odd = isodd(q)
    v = if e < -25
        s = _gpu32_scale_trig(r, e)
        ifelse(odd, 1f0, s[1]), ifelse(odd, 0f0, s[2])
    else
        t = _exp2_scale(r, e)
        z = square_core(t)
        coefficients = map(_GPU32_SIN_PADDED, _GPU32_COS_COEFFS) do a, b
            ifelse(odd, b[1], a[1]), ifelse(odd, b[2], a[2])
        end
        p = _gpu32_series(z, coefficients)
        m = mul_pair_core(t, p)
        ifelse(odd, p[1], m[1]), ifelse(odd, p[2], m[2])
    end
    negative = (q & Int32(2)) != 0
    return ifelse(negative, -v[1], v[1]), ifelse(negative, -v[2], v[2])
end

@inline function _gpu32_sin(x)
    h, l = words(x)
    !isfinite(h) && return pack(GPUDouble32, (NaN32, 0f0))
    abs(h) <= Float32(0x1p-24) && return pack(GPUDouble32, (h, l))
    q, r, e = _gpu32_reduce(h, l)
    return pack(GPUDouble32, _gpu32_reduced_sin(q, r, e))
end

@inline function _gpu32_cos(x)
    h, l = words(x)
    !isfinite(h) && return pack(GPUDouble32, (NaN32, 0f0))
    abs(h) <= Float32(0x1p-24) && return pack(GPUDouble32, (1f0, 0f0))
    q, r, e = _gpu32_reduce(h, l)
    return pack(GPUDouble32, _gpu32_reduced_sin((q + Int32(1)) & Int32(3), r, e))
end
@inline _gpu32_tan(x) = pack(GPUDouble32, _gpu32_tan_words(words(x)...))

for (name, kernel) in ((:sin, _gpu32_sin), (:cos, _gpu32_cos), (:sincos, _gpu32_sincos), (:tan, _gpu32_tan))
    @eval begin
        routes(::typeof($name), ::Type{GPUDouble32}) =
            _gpu32_route("Float32 circular kernel", $kernel, (-2048.0, 2048.0))
        @inline Base.$name(x::GPUDouble32) = evaluate(routes($name, GPUDouble32), x)
    end
end

@inline function _gpu32_mod_two(x)
    abs(x) < 2f0 && return x
    m, e = _float32_significand(x)
    e >= 1 && return copysign(0f0, x)
    residue = m & ((UInt32(1) << (1 - e)) - UInt32(1))
    return copysign(ldexp(Float32(residue), e), x)
end

@inline function _gpu32_half_reduce(h, l)
    a, b = _gpu32_mod_two(h), _gpu32_mod_two(l)
    ka, kb = round(2f0 * a), round(2f0 * b)
    q = (unsafe_trunc(Int32, ka) + unsafe_trunc(Int32, kb)) & Int32(3)
    a = iszero(ka) ? a : a - 0.5f0 * ka
    b = iszero(kb) ? b : b - 0.5f0 * kb

    # When one input word is a multiple of one half, retain the other
    # verbatim. In particular its subnormal bits can determine the sign.
    rh, rl = if iszero(reinterpret(UInt32, abs(a)))
        (b, 0f0)
    elseif iszero(reinterpret(UInt32, abs(b)))
        (a, 0f0)
    else
        two_sum_(a, b)
    end
    if rh > 0.25f0 || (rh == 0.25f0 && rl > 0f0)
        return (q + Int32(1)) & Int32(3), two_sum_(rh - 0.5f0, rl)
    elseif rh < -0.25f0 || (rh == -0.25f0 && rl < 0f0)
        return (q - Int32(1)) & Int32(3), two_sum_(rh + 0.5f0, rl)
    end
    return q, (rh, rl)
end

@inline function _gpu32_pi_angle(r)
    h, l = r
    if abs(h) < Float32(0x1p-25)
        if (reinterpret(UInt32, abs(h)) & 0x7f800000) == 0
            m, e = _float32_significand(h)
            # Keep the reduced remainder in normal words for multiplication
            # and for taking its reciprocal close to a tangent pole.
            return _gpu32_pi_product((copysign(ldexp(Float32(m), -23), h), 0f0)), e + Int32(23)
        end
        _, e = frexp(h)
        return _gpu32_pi_product(_exp2_scale(r, -e)), Int32(e)
    end
    return _gpu32_pi_product(r), Int32(0)
end

@inline function _gpu32_pi_product(r)
    h, l, tail = _mf_mul3(two_prod_, r, _GPU32_PI)
    return two_hilo_sum_(h, l + tail)
end

@inline function _gpu32_sincospi(x)
    h, l = words(x)
    if !isfinite(h)
        nan = pack(GPUDouble32, (NaN32, 0f0))
        return nan, nan
    end
    q, r = _gpu32_half_reduce(h, l)
    s, c = if iszero(reinterpret(UInt32, abs(r[1])))
        iseven(q) ? ((copysign(0f0, h), 0f0), (q == 0 ? 1f0 : -1f0, 0f0)) :
            ((q == 1 ? 1f0 : -1f0, 0f0), (0f0, 0f0))
    else
        t, e = _gpu32_pi_angle(r)
        _gpu32_quadrant(q, _gpu32_reduced_sincos(t, e)...)
    end
    return pack(GPUDouble32, s), pack(GPUDouble32, c)
end

@inline function _gpu32_tanpi(x)
    h, l = words(x)
    isfinite(h) || return pack(GPUDouble32, (NaN32, 0f0))
    q, r = _gpu32_half_reduce(h, l)
    if iszero(reinterpret(UInt32, abs(r[1])))
        return pack(GPUDouble32, (iseven(q) ? copysign(0f0, h) : (q == 1 ? Inf32 : -Inf32), 0f0))
    end
    t, e = _gpu32_pi_angle(r)
    return pack(GPUDouble32, _gpu32_reduced_tan(q, t, e))
end

@inline _gpu32_sinpi(x) = first(_gpu32_sincospi(x))
@inline _gpu32_cospi(x) = last(_gpu32_sincospi(x))

for (name, kernel) in ((:sinpi, _gpu32_sinpi), (:cospi, _gpu32_cospi),
                       (:sincospi, _gpu32_sincospi), (:tanpi, _gpu32_tanpi))
    @eval begin
        routes(::typeof($name), ::Type{GPUDouble32}) =
            _gpu32_route("Float32 half-integer reduction", $kernel, (-64.0, 64.0))
        @inline Base.$name(x::GPUDouble32) = evaluate(routes($name, GPUDouble32), x)
    end
end
