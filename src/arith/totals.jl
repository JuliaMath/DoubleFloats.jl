# Operations on the two words of a pair that are defined on every input:
# finite or not, zero of either sign, any magnitude. They take and return
# words, select by `ifelse`, and contain no branch, so they are the same
# code on a CPU and on a device.

# --- to an integer value ------------------------------------------------------
#
# When the high word is an integer the fraction of the value is the low
# word alone, so the function is applied to the low word and added. When
# the high word has a fraction the low word is too small to carry the value
# across an integer; it can only break a tie of the high word.

@inline _isint(h::F) where {F<:IEEEFloat} = trunc(h) == h
# An integer at or above 2^p is even.
@inline _iseven(h::F) where {F<:IEEEFloat} = (abs(h) >= maxintfloat(F)) | (trunc(h * F(0.5)) == h * F(0.5))

# `h + r` for an integer high word `h` and the rounded low word `r`, as a
# normalized pair. `|r| <= |h|` or `h` is zero, so the three-operation sum
# is exact. A zero `r` leaves `h` as it is, with the sign of a zero.
@inline function _int_plus(h::F, r::F) where {F<:IEEEFloat}
    s, e = two_hilo_sum_(h, r)
    return ifelse(iszero(r), h, s), ifelse(iszero(r) | !isfinite(s), zero(F), e)
end

@inline function _select_int(h::F, intcase::Tuple{F,F}, fraccase::F) where {F<:IEEEFloat}
    fin = isfinite(h)
    int = fin & _isint(h)
    return ifelse(int, intcase[1], ifelse(fin, fraccase, h)), ifelse(int, intcase[2], zero(F))
end

"""
    floor_w(hi, lo) -> (hi, lo)

The greatest integer not above the value of the pair, as a pair. Exact.
"""
@inline floor_w(h::F, l::F) where {F<:IEEEFloat} = _select_int(h, _int_plus(h, floor(l)), floor(h))

"""
    ceil_w(hi, lo) -> (hi, lo)

The least integer not below the value of the pair, as a pair. Exact.
"""
@inline ceil_w(h::F, l::F) where {F<:IEEEFloat} = _select_int(h, _int_plus(h, ceil(l)), ceil(h))

"""
    trunc_w(hi, lo) -> (hi, lo)

The value of the pair with its fraction removed, as a pair. Exact.
"""
@inline function trunc_w(h::F, l::F) where {F<:IEEEFloat}
    f = floor_w(h, l)
    c = ceil_w(h, l)
    neg = signbit(h)
    return ifelse(neg, c[1], f[1]), ifelse(neg, c[2], f[2])
end

# What a tie becomes. `up` says whether the tie lies above the integer it is
# measured from; `even` whether that integer is even; `neg` whether the
# value is negative. The result is whether to step away from that integer.
@inline _tie_even(up, even, neg) = !even
@inline _tie_away(up, even, neg) = up != neg
@inline _tie_up(up, even, neg) = up

@inline function _round_w(tie::R, h::F, l::F) where {R,F<:IEEEFloat}
    half = F(0.5)
    # High word an integer: the low word is the fraction.
    lt = trunc(l)
    step = tie(l > lt, _iseven(h) == _iseven(lt), signbit(h))
    ltied = ifelse(step, lt + copysign(one(F), l), lt)
    rl = ifelse(abs(l - lt) == half, ltied, round(l))
    # High word with a fraction: a tie only if that fraction is one half and
    # the low word is zero; a low word of either sign settles it.
    t = trunc(h)
    htie = abs(h - t) == half
    steph = tie(h > t, _iseven(t), signbit(h))
    tied = ifelse(steph, t + copysign(one(F), h), copysign(t, h))
    rh = ifelse(htie, ifelse(l > 0, ceil(h), ifelse(l < 0, floor(h), tied)), round(h))
    return _select_int(h, _int_plus(h, rl), rh)
end

"""
    round_w(hi, lo) -> (hi, lo)

The integer nearest the value of the pair, a tie going to the even one.
Exact.
"""
@inline round_w(h::F, l::F) where {F<:IEEEFloat} = _round_w(_tie_even, h, l)
@inline round_away_w(h::F, l::F) where {F<:IEEEFloat} = _round_w(_tie_away, h, l)
@inline round_up_w(h::F, l::F) where {F<:IEEEFloat} = _round_w(_tie_up, h, l)

# Guarded forms, for the host. A high word with a fraction is the common
# case and needs one rounding of that word; everything else goes to the
# word function above. Same words either way. After a division, where the
# compiler cannot vectorize, `floor` in the select-only form took 7 ns and
# takes 1 ns in this one.
@inline _fractional(h::F) where {F<:IEEEFloat} = isfinite(h) & (trunc(h) != h)
@inline floor_g(h::F, l::F) where {F<:IEEEFloat} = _fractional(h) ? (floor(h), zero(F)) : floor_w(h, l)
@inline ceil_g(h::F, l::F) where {F<:IEEEFloat} = _fractional(h) ? (ceil(h), zero(F)) : ceil_w(h, l)
@inline trunc_g(h::F, l::F) where {F<:IEEEFloat} = _fractional(h) ? (trunc(h), zero(F)) : trunc_w(h, l)
# Not a tie of the high word: its fraction is not one half.
@inline round_g(h::F, l::F) where {F<:IEEEFloat} =
    _fractional(h) & (abs(h - trunc(h)) != F(0.5)) ? (round(h), zero(F)) : round_w(h, l)

# --- the four operations ------------------------------------------------------
#
# Each is a core, which is exact or bounded inside a range and promises
# nothing outside it, and around it what makes the operation total:
#
#   scaling     Where the high words alone overflow, the result may still be
#               finite. The words are then multiplied by a power of two,
#               which is exact, the core works where it cannot overflow,
#               and the result is multiplied back, overflowing exactly when
#               it should. Division scales by the size of its numerator.
#   selection   A result that is not finite is replaced by what the word
#               type's own arithmetic gives on the high words when an
#               operand was not finite, and by a signed infinity when the
#               operands were finite. A zero result takes the sign the word
#               type gives. The low word of a result that is not finite is
#               zero.
#
# `*_w` is the whole of that with no branch. `*_g` runs the bare core and
# falls back to `*_w` unless the result is an ordinary number: finite and
# not zero. The two return the same words; `*_g` is the faster on a CPU,
# `*_w` on a device, where a branch that some elements take costs all of
# them.

# At or above this magnitude a high word takes the scaled form: floatmax / 8.
@inline _big(::Type{F}) where {F<:IEEEFloat} = ldexp(one(F), exponent(floatmax(F)) - 2)
# Below this magnitude a numerator is scaled up by `_lift`, so that the error
# term of `quotient * divisor`, a product near the numerator, is exact
# (two_prod_ needs floatmin * 2^(p+1)). The lifted numerator stays below
# `_big` for every word type, Float16 with its 29 binades included. These
# are the values for gradual underflow; a device that flushes subnormal
# numbers needs floatmin * 2^(2p) and a larger lift.
@inline _small(::Type{F}) where {F<:IEEEFloat} = ldexp(floatmin(F), precision(F) + 2)
@inline _lift(::Type{F}) where {F<:IEEEFloat} = ldexp(one(F), precision(F) + 2)
@inline _ordinary(zh::F) where {F<:IEEEFloat} = (abs(zh) > zero(F)) & (abs(zh) < F(Inf))

"""
    add_core(xh, xl, yh, yl) -> (hi, lo)

The sum of two pairs, without tests. The high words are summed in order of
magnitude, so no intermediate exceeds the result. Bounded where the sum of
the high words is finite.
"""
@inline function add_core(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    hi, lo = two_sum_ord_(xh, yh)
    thi, tlo = two_sum_(xl, yl)
    hi, lo = two_hilo_sum_(hi, lo + thi)
    return two_hilo_sum_(hi, tlo + lo)
end

"""
    add_w(xh, xl, yh, yl) -> (hi, lo)

The sum of two pairs, defined on every input, with no branch.
"""
@inline function add_w(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    h0 = xh + yh                                    # the word type's answer: specials, and the sign of zero
    # Scale only where the high words alone overflow: the sum may yet be
    # finite, the low words pulling it back. Anywhere else the core cannot
    # overflow short of the result, and the operands keep every bit, a low
    # word far below the high word included.
    big = isinf(h0)
    s = ifelse(big, F(0.25), one(F))
    u = ifelse(big, F(4), one(F))
    zh, zl = add_core(xh * s, xl * s, yh * s, yl * s)
    rh = zh * u
    rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh)
    hi = ifelse(ok, ifelse(iszero(rh), h0, rh), ifelse(special, h0, copysign(F(Inf), h0)))
    return hi, ifelse(ok, rl, zero(F))
end

# The guarded forms keep the total form out of line. Inlined, it doubled the
# time of a chain of additions; out of line, the chain is faster than with
# the tests the operators made before.
@noinline _add_slow(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat} = add_w(xh, xl, yh, yl)
@noinline _mul_slow(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat} = mul_w(xh, xl, yh, yl)
@noinline _div_slow(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat} = div_w(xh, xl, yh, yl)

@inline function add_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    # The unordered sum of the high words is the shorter dependency chain.
    # Where it overflows on the way, the result is NaN and the total form is
    # taken; where it does not, it is the ordered sum bit for bit. And an
    # ordinary result means the high words did not overflow, which is when
    # `add_w` leaves the operands unscaled. So the two forms agree in every bit.
    z = add_pair_core((xh, xl), (yh, yl))
    return _ordinary(z[1]) ? z : _add_slow(xh, xl, yh, yl)
end

"""
    mul_w(xh, xl, yh, yl) -> (hi, lo)

The product of two pairs, defined on every input, with no branch. The
larger operand is the one scaled, so the other keeps all its bits.
"""
@inline function mul_w(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    h0 = xh * yh
    big = isinf(h0)                                 # as in add_w
    xlarger = abs(xh) >= abs(yh)
    sx = ifelse(big & xlarger, F(0.25), one(F))
    sy = ifelse(big & !xlarger, F(0.25), one(F))
    u = ifelse(big, F(4), one(F))
    zh, zl = mul_pair_core((xh * sx, xl * sx), (yh * sy, yl * sy))
    rh = zh * u
    rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh) | isnan(h0)
    hi = ifelse(ok, ifelse(iszero(rh), h0, rh), ifelse(special, h0, copysign(F(Inf), h0)))
    return hi, ifelse(ok, rl, zero(F))
end

@inline function mul_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    z = mul_pair_core((xh, xl), (yh, yl))
    return _ordinary(z[1]) ? z : _mul_slow(xh, xl, yh, yl)
end

"""
    div_w(xh, xl, yh, yl) -> (hi, lo)

The quotient of two pairs, defined on every input, with no branch.

The core forms `quotient * divisor`, a product near the numerator. Near
the top of the range that product overflows; near the bottom its error
term is subnormal and half the precision of the quotient is lost.
Numerator and divisor are therefore multiplied by the same power of two,
which leaves the quotient as it is and moves the product to where it is
exact. A divisor too large to lift belongs to a quotient below the
full-precision range, and is left as it is.
"""
@inline function div_w(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    if F === Float32 && _needs_flush_division(xh, yh)
        return _div_words(xh, xl, yh, yl, Float32(0x1p-78), Float32(0x1p49), _scale_flush_division)
    end
    return _div_words(xh, xl, yh, yl, _small(F), _lift(F), *)
end

@inline function _div_words(xh::F, xl::F, yh::F, yl::F, small::F, scale::F, mul::M) where {F<:IEEEFloat,M}
    h0 = xh / yh
    ax = abs(xh)
    # Lift only where the lifted divisor is finite. Where it is not, the
    # quotient is below the full-precision range and the unlifted core is
    # as good as that range allows.
    lift = (ax < small) & (abs(yh) < _big(F) / scale)
    s = ifelse(ax >= _big(F), F(0.25), ifelse(lift, scale, one(F)))
    x, y = (mul(xh, s), mul(xl, s)), (mul(yh, s), mul(yl, s))
    zh, zl = div_pair_core(x, y)
    ok = isfinite(zh) & isfinite(yh)
    # Under DAZ the hardware word quotient may have lost both operands.
    mul === _scale_flush_division && lift && (h0 = first(x) / first(y))
    return ifelse(ok & !iszero(zh), zh, h0), ifelse(ok, zl, zero(F))
end

@inline function _needs_flush_division(xh::Float32, yh::Float32)
    abs(xh) < Float32(0x1p-78) && abs(yh) < Float32(0x1p76) || return false
    # Bit transport preserves the seed regardless of the arithmetic mode.
    # A live mantissa keeps this product from being folded at compilation.
    seed = reinterpret(Float32, 0x00800000 | (reinterpret(UInt32, xh) & 0x003fffff))
    return iszero(seed * 0.5f0)
end

@inline function _scale_flush_division(x::Float32, scale::Float32)
    bits = reinterpret(UInt32, x)
    if scale == Float32(0x1p49) && (bits & 0x7f800000) == 0
        mantissa = Float32(bits & 0x007fffff)
        return copysign(mantissa * Float32(0x1p-100), x)
    end
    return x * scale
end

@inline function div_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    F === Float32 && _needs_flush_division(xh, yh) && return _div_slow(xh, xl, yh, yl)
    z = div_pair_core((xh, xl), (yh, yl))
    return _ordinary(z[1]) & (abs(xh) >= _small(F)) & (abs(xh) < _big(F)) ? z : _div_slow(xh, xl, yh, yl)
end

@inline function inv_w(h::F, l::F) where {F<:IEEEFloat}
    z = unsafe_inv_core(h, l)
    return _ordinary(z[1]) ? z : div_w(one(F), zero(F), h, l)
end

# The word kernel is the same as `inv_w`; the rare path is out of line, as in
# `add_g`, `mul_g` and `div_g`, so the scalar operator stays small.
@inline function inv_g(h::F, l::F) where {F<:IEEEFloat}
    z = unsafe_inv_core(h, l)
    return _ordinary(z[1]) ? z : _div_slow(one(F), zero(F), h, l)
end

@inline function square_w(h::F, l::F) where {F<:IEEEFloat}
    z = square_core((h, l))
    return _ordinary(z[1]) ? z : mul_w(h, l, h, l)
end

@inline function square_g(h::F, l::F) where {F<:IEEEFloat}
    z = square_core((h, l))
    return _ordinary(z[1]) ? z : _mul_slow(h, l, h, l)
end

@inline function cube_w(h::F, l::F) where {F<:IEEEFloat}
    sh, sl = square_w(h, l)
    return mul_w(sh, sl, h, l)
end

@inline function cube_g(h::F, l::F) where {F<:IEEEFloat}
    sh, sl = square_g(h, l)
    return mul_g(sh, sl, h, l)
end

@inline function ldexp_w(h::F, l::F, n::Integer) where {F<:IEEEFloat}
    isfinite(h) && !iszero(h) || return h, zero(F)
    sh = ldexp(h, n)
    isfinite(sh) || return sh, zero(F)
    sl = ldexp(l, n)
    # Scaling two representable words by a power of two preserves
    # normalization. A rounded subnormal tail can create a new midpoint.
    return issubnormal(sl) ? two_hilo_sum_(sh, sl) : (sh, sl)
end

@inline ldexp_g(h::F, l::F, n::Integer) where {F<:IEEEFloat} = ldexp_w(h, l, n)

@inline function frexp_w(h::F, l::F) where {F<:IEEEFloat}
    isfinite(h) && !iszero(h) || return (h, zero(F)), 0
    m, e = frexp(h)
    # An opposing low word can put a pair just below a head's binade.
    below = abs(m) == F(0.5) && !iszero(l) && signbit(h) != signbit(l)
    sl = ldexp(l, below - e)
    below && !iszero(sl) && return (m + m, sl), e - 1
    return (m, sl), e
end

@inline frexp_g(h::F, l::F) where {F<:IEEEFloat} = frexp_w(h, l)

@inline function sqrt_w(h::F, l::F) where {F<:IEEEFloat}
    (_small(F) <= h) & (h < F(Inf)) && return _sqrt_normalized((h, l), sqrt)
    h < zero(F) && return F(NaN), zero(F)
    isfinite(h) && !iszero(h) || return h, zero(F)
    return _sqrt_rescaled(h, l)
end

@noinline function _sqrt_rescaled(h::F, l::F) where {F<:IEEEFloat}
    k = fld(exponent(h), 2)
    s, e = _sqrt_positive(ldexp_w(h, l, -2k), sqrt)
    return ldexp_w(s, e, k)
end

@inline sqrt_g(h::F, l::F) where {F<:IEEEFloat} = sqrt_w(h, l)

function cbrt_w(h::F, l::F) where {F<:IEEEFloat}
    isfinite(h) && !iszero(h) || return h, zero(F)
    k = fld(exponent(abs(h)), 3)
    sh, sl = ldexp_w(h, l, -3k)
    s = F === Float32 ? copysign(_cbrt32_seed(abs(sh)), sh) : cbrt(sh)
    p, pe = two_prod_(s, s)
    q, qe = two_prod_(p, s)
    residual = ((sh - q) - fma(pe, s, qe)) + sl
    return ldexp_w(two_hilo_sum_(s, residual / (F(3) * p))..., k)
end

@inline function _cbrt32_seed(x::Float32)
    # The bit exponent provides an initial approximation for x in [1, 8).
    # Bias it to return exactly one at x = 1, then apply Newton's iteration
    # with a fixed Float32 schedule on both the host and device.
    bias = UInt32(127) << 23
    seed = reinterpret(Float32, reinterpret(UInt32, x) ÷ UInt32(3) + (bias - bias ÷ UInt32(3)))
    for _ in 1:4
        seed = fma(2f0, seed, x / (seed * seed)) * (1f0 / 3f0)
    end
    return seed
end

@inline cbrt_g(h::F, l::F) where {F<:IEEEFloat} = cbrt_w(h, l)

@inline function hypot_w(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    return _hypot_words(div_w, mul_w, add_w, xh, xl, yh, yl)
end

@inline function hypot_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    return _hypot_words(div_g, mul_g, add_g, xh, xl, yh, yl)
end

@inline function _hypot_words(divide::D, multiply::M, add::A, xh::F, xl::F, yh::F, yl::F) where {D,M,A,F<:IEEEFloat}
    (isinf(xh) || isinf(yh)) && return F(Inf), zero(F)
    (isnan(xh) || isnan(yh)) && return F(NaN), zero(F)
    signbit(xh) && ((xh, xl) = (-xh, -xl))
    signbit(yh) && ((yh, yl) = (-yh, -yl))
    if _less_words(xh, xl, yh, yl)
        xh, xl, yh, yl = yh, yl, xh, xl
    end
    iszero(yh) && return xh, iszero(xl) ? zero(F) : xl
    rh, rl = divide(yh, yl, xh, xl)
    th, tl = multiply(rh, rl, rh, rl)
    sh, sl = sqrt_w(add(one(F), zero(F), th, tl)...)
    return multiply(xh, xl, sh, sl)
end

@inline _less_words(xh, xl, yh, yl) = (xh < yh) | ((xh == yh) & (xl < yl))

function Base.Math.frexp(x::DoubleFloat{F}) where {F<:IEEEFloat}
    words, exp = frexp_g(HILO(x)...)
    return unsafe_double(F, words...), exp
end

function Base.Math.ldexp(x::DoubleFloat{F}, n::Integer) where {F<:IEEEFloat}
    return unsafe_double(F, ldexp_g(HILO(x)..., n)...)
end

@inline powi_w(h::F, l::F, n::Integer) where {F<:IEEEFloat} = _powi(inv_w, square_w, mul_w, h, l, n)
@inline powi_g(h::F, l::F, n::Integer) where {F<:IEEEFloat} = _powi(inv_g, square_g, mul_g, h, l, n)

function _powi(reciprocal::I, squared::S, multiply::M, h::F, l::F, n::Integer) where {I,S,M,F<:IEEEFloat}
    iszero(n) && return one(F), zero(F)
    base = n < 0 ? reciprocal(h, l) : (h, isfinite(h) ? l : zero(F))
    result = isodd(n) ? base : (one(F), zero(F))
    # Halving the signed exponent avoids negating typemin. Inverting first
    # keeps a representable reciprocal when a positive power would overflow.
    n = div(n, 2)
    while !iszero(n)
        base = squared(base...)
        isodd(n) && (result = multiply(result..., base...))
        n = div(n, 2)
    end
    return result
end

@inline function Base.:(^)(x::DoubleFloat{F}, n::Integer) where {F<:IEEEFloat}
    return unsafe_double(F, powi_g(HILO(x)..., n)...)
end

@inline function fma_g(xh::F, xl::F, yh::F, yl::F, zh::F, zl::F) where {F<:IEEEFloat}
    if !(isfinite(xh) & isfinite(yh) & isfinite(zh))
        return fma(xh, yh, zh), zero(F)
    end
    rh, rl = HILO(_fma_words(xh, xl, yh, yl, zh, zl))
    isfinite(rh) || return _fma_scaled(xh, xl, yh, yl, zh, zl)
    return _fma_finish(xh, xl, yh, yl, zh, zl, rh, rl)
end

@inline fma_w(xh::F, xl::F, yh::F, yl::F, zh::F, zl::F) where {F<:IEEEFloat} =
    fma_g(xh, xl, yh, yl, zh, zl)

@noinline _fma_slow32(xh::Float32, xl::Float32, yh::Float32, yl::Float32, zh::Float32, zl::Float32) =
    fma_g(xh, xl, yh, yl, zh, zl)

@inline function fma_w(xh::Float32, xl::Float32, yh::Float32, yl::Float32, zh::Float32, zl::Float32)
    xb, yb = reinterpret(UInt32, xh), reinterpret(UInt32, yh)
    # The signed-zero addend preserves an independently rounded product
    # and its zero sign before the error-free head sum.
    product_zero = reinterpret(Float32, (xb ⊻ yb) & 0x80000000)
    p = fma(xh, yh, product_zero)
    ap, az = abs(p), abs(zh)
    h = p + zh
    small, large = Float32(0x1p-70), Float32(0x1p124)
    # This range keeps intermediate sums finite. The cancellation guard
    # keeps the result away from the refinement threshold.
    ordinary = (small <= ap <= large) & (az <= large) & (abs(xh) >= small) &
        (abs(yh) >= small) & (abs(h) >= 0.75f0 * max(ap, az))
    # Distinguish exact zeros from subnormal inputs flushed by arithmetic.
    zeros = (ap == 0f0) & (reinterpret(UInt32, zh) << 1 == 0) & ((xb << 1 == 0) | (yb << 1 == 0))
    if ordinary | zeros
        pe = fma(xh, yh, -p)
        hi, lo = _fma_pair(xh, xl, yh, yl, zh, zl, p, pe, two_sum_, two_hilo_sum_)
        zero_result = iszero(hi) & iszero(lo)
        return ifelse(zero_result, h, hi), ifelse(zero_result, 0f0, lo)
    end
    return _fma_slow32(xh, xl, yh, yl, zh, zl)
end

@inline function _fma_finish(xh::F, xl::F, yh::F, yl::F, zh::F, zl::F, rh::F, rl::F) where {F<:IEEEFloat}
    # For normalized operands the sum of the component magnitudes is
    # less than four times the larger of the leading product and addend.
    possible_cancellation = abs(rh) < F(0.0625) * max(abs(xh * yh), abs(zh))
    if possible_cancellation && _fma_cancellation_ratio(xh, xl, yh, yl, zh, zl, rh) < F(1)/F(64)
        rh, rl = _fma_refined(xh, xl, yh, yl, zh, zl)
    end
    iszero(rh) && iszero(rl) && return copysign(zero(F), fma(xh, yh, zh)), zero(F)
    return rh, rl
end

@noinline function _fma_scaled(xh::F, xl::F, yh::F, yl::F, zh::F, zl::F) where {F<:IEEEFloat}
    # Scaling a product and its addend together exposes cancellation even
    # when the unscaled product or its intermediate sum would overflow.
    if abs(xh) >= abs(yh)
        xh, xl = ldexp_w(xh, xl, -2)
    else
        yh, yl = ldexp_w(yh, yl, -2)
    end
    zh, zl = ldexp_w(zh, zl, -2)
    rh, rl = HILO(_fma_words(xh, xl, yh, yl, zh, zl))
    isfinite(rh) || return ldexp_w(fma(xh, yh, zh), zero(F), 2)
    return ldexp_w(_fma_finish(xh, xl, yh, yl, zh, zl, rh, rl)..., 2)
end
