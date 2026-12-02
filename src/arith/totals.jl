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
    h0 = xh / yh
    ax = abs(xh)
    # Lift only where the lifted divisor is finite. Where it is not, the
    # quotient is below the full-precision range and the unlifted core is
    # as good as that range allows.
    lift = (ax < _small(F)) & (abs(yh) < _big(F) / _lift(F))
    s = ifelse(ax >= _big(F), F(0.25), ifelse(lift, _lift(F), one(F)))
    zh, zl = div_pair_core((xh * s, xl * s), (yh * s, yl * s))
    ok = isfinite(zh) & isfinite(yh)
    return ifelse(ok & !iszero(zh), zh, h0), ifelse(ok, zl, zero(F))
end

@inline function div_g(xh::F, xl::F, yh::F, yl::F) where {F<:IEEEFloat}
    z = div_pair_core((xh, xl), (yh, yl))
    return _ordinary(z[1]) & (abs(xh) >= _small(F)) & (abs(xh) < _big(F)) ? z : _div_slow(xh, xl, yh, yl)
end
