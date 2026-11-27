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
    return ifelse(iszero(r), h, s), ifelse(iszero(r), zero(F), e)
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
    step = tie(l > 0, _iseven(h), signbit(h))
    rl = ifelse(abs(l) == half, ifelse(step, copysign(one(F), l), zero(F)), round(l))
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
