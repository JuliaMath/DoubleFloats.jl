@inline _power_word(x::Float32) = (x, 0f0, 0f0)

@inline function _power_add(a, b)
    return _add_word3(_add_word3(_add_word3(a, b[1]), b[2]), b[3])
end

@inline function _power_add_product(a, b, c)
    p, e = two_prod_(b, c)
    return _add_word3(_add_word3(a, p), e)
end

@inline function _power_mul(a, b)
    p, e = two_prod_(a[1], b[1])
    acc = _power_add_product((p, e, 0f0), a[1], b[2])
    acc = _power_add_product(acc, a[2], b[1])
    acc = _power_add_product(acc, a[1], b[3])
    acc = _power_add_product(acc, a[2], b[2])
    return _power_add_product(acc, a[3], b[1])
end

@inline function _power_div(a, b)
    q = a[1] / b[1]
    r = _power_add(a, _power_mul(b, _power_word(-q)))
    q2 = r[1] / b[1]
    r = _power_add(r, _power_mul(b, _power_word(-q2)))
    return _add_word3((q, q2, 0f0), r[1] / b[1])
end

# Horner evaluation with the precision each coefficient needs. A term of
# index i is multiplied by x^(i-1) in the result, so the highest terms
# need one word, the middle ones two, and only the lowest D all three.
# S is the last index evaluated in two words.
@inline function _power_poly_tapered(x, c::NTuple{N,NTuple{3,Float32}}, ::Val{D}, ::Val{S}) where {N,D,S}
    x1 = x[1]
    x2 = (x[1], x[2])
    s = c[N][1]
    for i in (N-1):-1:(S+1)
        s = muladd(s, x1, @inbounds(c[i])[1])
    end
    p = _horner_step_dd((c[S][1], c[S][2]), s, x2)
    for i in (S-1):-1:(D+1)
        p = _horner_step_dd((@inbounds(c[i])[1], @inbounds(c[i])[2]), p, x2)
    end
    q = (p[1], p[2], 0f0)
    for i in D:-1:1
        q = _power_add(@inbounds(c[i]), _power_mul(q, x))
    end
    return q
end

# The logarithm series in t^2 < 0.03: one word from x^11, two from x^6.
# The exponential series in |r ln 2| < 0.022: one word at x^9, two from x^5.
@inline _power_poly(x, c::NTuple{15,NTuple{3,Float32}}) = _power_poly_tapered(x, c, Val(6), Val(11))
@inline _power_poly(x, c::NTuple{10,NTuple{3,Float32}}) = _power_poly_tapered(x, c, Val(5), Val(9))

@inline _power_bits(x) = reinterpret(UInt32, x) & 0x7fffffff

# Lift a subnormal head before class comparisons on a flushing device.
# The scale stays separate until the head has been normalized.
@inline function _power_lift(x)
    bits = _power_bits(x)
    bits < 0x00800000 || return x, Int32(0)
    return copysign(Float32(bits), x), Int32(-149)
end

@inline function _power_scale_word(x, e)
    bits = _power_bits(x)
    if 0 < bits < 0x00800000
        # Decode the mantissa before doing any arithmetic on a subnormal.
        return ldexp(copysign(Float32(bits), x), e - Int32(149))
    end
    return ldexp(x, e)
end

@inline _power_scale(p, e) = map(w -> _power_scale_word(w, e), p)

@inline function _power_frexp(x)
    bits = _power_bits(x)
    if bits < 0x00800000
        m, e = frexp(Float32(bits))
        return copysign(m, x), Int32(e) - Int32(149)
    end
    m, e = frexp(x)
    return m, Int32(e)
end

# For a head of one, retain the scale of the offset independently. It
# can be too small to form the logarithm's three words before multiplying.
@inline function _power_log_offset(d)
    m, e = _power_frexp(d)
    p = _power_mul(_power_word(m), _GPU32_LOG2_E)
    if e > -66
        # log1p(d) / d = 1 - d/2 + d²/3 + O(d³).
        square = two_prod_(d, d)
        c = _power_mul((0.5f0 * square[1], 0.5f0 * square[2], 0f0), _GPU32_POWER_LOG_COEFFS[2])
        correction = _power_add((1f0, -0.5f0 * d, 0f0), c)
        return _power_mul(p, correction), e
    end
    return p, e
end

@inline function _power_log2(h, l, lift)
    h == 1f0 && iszero(lift) && return _power_log_offset(l)
    m, e = _power_frexp(h)
    if m < Float32(0x1.6a09e6p-1)
        m *= 2f0
        e -= Int32(1)
    end
    tail = _power_scale_word(l, -e)
    e += lift
    if m == 1f0
        # Here e is nonzero. A remote offset below 2^-72 contributes
        # less than 2^-71 relative to the exact integer term.
        abs(tail) < Float32(0x1p-72) && return _power_word(Float32(e)), Int32(0)
        p, shift = _power_log_offset(tail)
        return _power_add(_power_word(Float32(e)), _power_scale(p, shift)), Int32(0)
    end
    # m - 1 is exact by Sterbenz. Sum m + 1 without discarding the tail.
    n = _add_word3(_power_word(m - 1f0), tail)
    d = _add_word3(_add_word3(_power_word(m), 1f0), tail)
    t = _power_div(n, d)
    p = _power_mul(t, _power_poly(_power_mul(t, t), _GPU32_POWER_LOG_COEFFS))
    return _power_add(_power_word(Float32(e)), _power_mul(p, _GPU32_LOG2_E)), Int32(0)
end

@inline function _power_round_subnormal(x, e)
    k = unsafe_trunc(UInt32, round(ldexp(abs(x), e + Int32(149))))
    return copysign(reinterpret(Float32, k), x)
end

# Rounding a subnormal tail can land on a midpoint whose even head
# differs from the old head. Normalize on the integer lattice in both
# arithmetic modes, without adding a subnormal operand.
@inline function _power_pack_tail(head, tail)
    b = reinterpret(UInt32, head)
    exponent = Int32(b >> 23)
    exponent > 25 && return head, tail
    down = signbit(tail)
    below_binade = down && exponent > 1 && (b & 0x007fffff) == 0
    spacing = UInt32(1) << (exponent - 1 - Int32(below_binade))
    m = _power_bits(tail)
    twice = m << 1
    if twice > spacing || (twice == spacing && isodd(b))
        head = reinterpret(Float32, down ? b - UInt32(1) : b + UInt32(1))
        r = Int32(m) - Int32(spacing)
        tail = copysign(reinterpret(Float32, UInt32(abs(r))), (r < 0) != down ? -1f0 : 1f0)
    end
    return head, tail
end

@inline function _power_pack_subnormal(h, l, e)
    scale = e + Int32(149)
    a = ldexp(h, scale)
    k = round(a)
    r, tail = two_sum_(a - k, ldexp(l, scale))
    index = unsafe_trunc(UInt32, k)
    # The trailing word can decide a tie even when r rounds to ±1/2.
    positive_tail = !iszero(tail) && signbit(tail) == signbit(r)
    beyond_half = abs(r) > 0.5f0 || (abs(r) == 0.5f0 &&
        (positive_tail || (iszero(tail) && isodd(index))))
    beyond_half && (index = signbit(r) ? index - UInt32(1) : index + UInt32(1))
    return reinterpret(Float32, index), 0f0
end

@inline function _power_pack(p, e)
    h, l = two_sum_(p[1], p[2] + p[3])
    if e <= -126 && h < ldexp(1f0, -126 - e)
        return _power_pack_subnormal(h, l, e)
    end

    head = ldexp(h, e)
    isfinite(head) || return words(floatmax(GPUDouble32))
    if e < 0 && abs(l) < ldexp(floatmin(Float32), -e)
        return _power_pack_tail(head, _power_round_subnormal(l, e))
    end
    tail = ldexp(l, e)
    if head == floatmax(Float32) && tail > LO(floatmax(GPUDouble32))
        return words(floatmax(GPUDouble32))
    end
    return head, tail
end

@inline function _power_exp2(z)
    cut = _GPU32_EXP_OVERFLOW[2]
    z >= cut && return Inf32, 0f0
    z <= (-150f0, 0f0, 0f0) && return 0f0, 0f0
    kf = round(16f0 * z[1])
    k = unsafe_trunc(Int32, kf)
    r = _add_word3(z, -0.0625f0 * kf)
    p = _power_poly(r, _GPU32_POWER_EXP_COEFFS)
    tab = @inbounds _GPU32_POWER_TABLE[(k & Int32(15)) + Int32(1)]
    return _power_pack(_power_mul(tab, p), k >> 4)
end

@inline function _power_integer_word(x)
    m, e = _float32_significand(x)
    e > 0 && return true, false
    shift = -e
    return iszero(m & ((UInt32(1) << shift) - UInt32(1))), isodd(m >> shift)
end

@inline function _power_words(h, l, yh, yl)
    hx, xscale = _power_lift(h)
    yn, yscale = _power_lift(yh)
    a = abs(hx)
    yzero = iszero(yn)
    unit = iszero(xscale) && a == 1f0 && iszero(first(_power_lift(l)))
    (yzero || (unit && !signbit(h))) && return 1f0, 0f0
    (isnan(h) || isnan(yh)) && return NaN32, 0f0
    if isinf(yh)
        unit && return 1f0, 0f0
        above_one = iszero(xscale) && (a > 1f0 || (a == 1f0 && signbit(h) == signbit(l)))
        over = above_one != signbit(yh)
        return over ? (Inf32, 0f0) : (0f0, 0f0)
    end

    negative = false
    if signbit(h)
        h_int, h_odd = _power_integer_word(yh)
        l_int, l_odd = _power_integer_word(yl)
        integer = h_int && l_int
        !integer && isfinite(h) && !iszero(hx) && return NaN32, 0f0
        negative = integer && (h_odd != l_odd)
    end

    if isinf(h) || iszero(hx)
        over = isinf(h) != signbit(yh)
        value = over ? Inf32 : 0f0
        return negative ? (-value, 0f0) : (value, 0f0)
    end
    unit && return negative ? (-1f0, 0f0) : (1f0, 0f0)

    logx, ex = _power_log2(a, signbit(h) ? -l : l, xscale)
    _, normalize = _power_frexp(logx[1])
    my, ey = _power_frexp(yn)
    ey += yscale
    e = ex + normalize + ey
    result = if e > 10
        signbit(logx[1]) == signbit(yh) ? (Inf32, 0f0) : (0f0, 0f0)
    elseif e < -64
        (1f0, 0f0)
    else
        ly = _power_scale_word(yl, -ey)
        z = _power_mul(_power_scale(logx, -normalize), (my, ly, 0f0))
        _power_exp2(_power_scale(z, e))
    end
    return negative ? (-result[1], _negate_low_word(result[2])) : result
end

@inline _gpu32_power(x, y) = pack(GPUDouble32, _power_words(words(x)..., words(y)...))

routes(::typeof(^), ::Type{GPUDouble32}) =
    _gpu32_route("scaled three-word logarithm and exponential", _gpu32_power, (-64.0, 64.0);
        tier = bounded, source = "docs/reports/device-power.md")

@inline Base.:(^)(x::GPUDouble32, y::GPUDouble32) = evaluate(routes(^, GPUDouble32), x, y)
