const _DivremModes = Union{typeof(RoundToZero),typeof(RoundDown),typeof(RoundUp)}

# The Float64 lattice spans more than two thousand bits. Most operands
# share a much narrower window, which fits in a machine unsigned integer.
@inline function _compact_word(x::Float64)
    a, e, s = Base.decompose(x)
    shift = trailing_zeros(a)
    return UInt64(a) >> shift, iszero(a) ? typemax(Int) : e + shift, s
end

@inline _compact_fits(a, e, scale) = iszero(a) || e - scale + 64 - leading_zeros(a) <= 126
@inline _compact_scale(a, e, scale) = iszero(a) ? UInt128(0) : UInt128(a) << (e - scale)

@inline function _exact_divrem(x::Double64, y::Double64)
    ah, ae, as = _compact_word(HI(x))
    al, le, ls = _compact_word(LO(x))
    bh, be, bs = _compact_word(HI(y))
    bl, me, ms = _compact_word(LO(y))
    scale = min(ae, le, be, me)
    if _compact_fits(ah, ae, scale) && _compact_fits(al, le, scale) &&
        _compact_fits(bh, be, scale) && _compact_fits(bl, me, scale)
        a = _compact_scale(ah, ae, scale)
        lo = _compact_scale(al, le, scale)
        a = as == ls ? a + lo : a - lo
        b = _compact_scale(bh, be, scale)
        lo = _compact_scale(bl, me, scale)
        b = bs == ms ? b + lo : b - lo
        q, r = divrem(a, b)
        return q, r, b, scale
    end
    return _wide_divrem(x, y)
end

@noinline function _wide_divrem(x::Double64, y::Double64)
    xn, xe, _ = Base.decompose(x)
    yn, ye, _ = Base.decompose(y)
    scale = min(xe, ye)
    a = BigInt(xn) << (xe - scale)
    b = BigInt(yn) << (ye - scale)
    q, r = divrem(a, b)
    return q, r, b, scale
end

_divrem_zero(a::BigInt) = iszero(a)
_divrem_inc(a::BigInt) = a + 1
_divrem_sub(a::BigInt, b::BigInt) = a - b
_divrem_zero(a::UInt128) = iszero(a)
_divrem_inc(a::UInt128) = a + one(a)
_divrem_sub(a::UInt128, b::UInt128) = a - b

@inline function _round_compact(a::UInt128, scale)
    shift = max(0, 128 - leading_zeros(a) - precision(Float64))
    m = a >> shift
    if shift > 0
        tail = a - (m << shift)
        half = UInt128(1) << (shift - 1)
        m += UInt128(tail > half || (tail == half && isodd(m)))
    end
    return ldexp(Float64(UInt64(m)), scale + shift), m << shift
end

@inline function _divrem_pack(::Type{Float64}, a::UInt128, scale, neg)
    hi, rounded = _round_compact(a, scale)
    sign = neg ? -1.0 : 1.0
    !isfinite(hi) && return Double64(copysign(hi, sign))
    overshot = a < rounded
    lo, _ = _round_compact(overshot ? rounded - a : a - rounded, scale)
    return _nearest_pair(Float64, copysign(hi, sign), overshot == neg ? lo : -lo)
end

function _divrem_pack(::Type{Float64}, a::BigInt, scale, neg)
    iszero(a) && return Double64(neg ? -0.0 : 0.0)
    n = neg ? -a : a
    return scale >= 0 ? Double64(n << scale) : Double64(n // (BigInt(1) << -scale))
end

# The closest allowed remainder is strictly below the divisor. With a
# normalized positive pair the next smaller low word gives that pair.
# If the high word is subnormal, the lattice has only one word there.
function _bounded_remainder(z::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat}
    mag = abs(y)
    abs(z) < mag && return z
    h, l = HILO(mag)
    lower = DoubleFloat{F}(h, prevfloat(l))
    lower < mag || (lower = DoubleFloat{F}(prevfloat(h)))
    return copysign(lower, z)
end

function _quotrem(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:IEEEFloat}
    xh, yh = HI(x), HI(y)
    T = DoubleFloat{F}
    if !isfinite(xh) || isnan(yh) || iszero(yh)
        invalid = T(F(NaN))
        return invalid, invalid
    elseif isinf(yh)
        # Match the Float64 convention from Julia 1.13 at either infinity.
        return T(zero(F) / yh), x
    end

    xneg, yneg = signbit(xh), signbit(yh)
    quotient_negative = xneg != yneg
    remainder_negative = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    if iszero(xh)
        rz = copysign(zero(F), remainder_negative ? -one(F) : one(F))
        return T((xh - rz) / yh), T(rz)
    end

    return _finish_quotrem(mode, y, quotient_negative, remainder_negative, _exact_divrem(x, y))
end

@inline function _finish_quotrem(mode, y::DoubleFloat{F}, quotient_negative, remainder_negative,
        (q, r, divisor, scale)::Tuple{I,I,I,Int}) where {F,I}
    if !_divrem_zero(r) && ((mode === RoundDown && quotient_negative) || (mode === RoundUp && !quotient_negative))
        q = _divrem_inc(q)
        r = _divrem_sub(divisor, r)
    end
    quotient = _divrem_pack(F, q, 0, quotient_negative)
    remainder = _bounded_remainder(_divrem_pack(F, r, scale, remainder_negative), y)
    return quotient, remainder
end

# --- exact quotient and remainder in floating point ---------------------------
#
# `_quotrem` above is exact and slow: integer division in 128 bits inside a
# narrow window and BigInt outside it for Float64 words, nine limbs and one
# pass per quotient bit for Float32 words. The functions below return the
# same pairs from floating-point operations wherever they can prove the
# result, and call `_quotrem` wherever they cannot: for an operand that is
# zero or not finite, near overflow, and when a certificate fails. A
# rejected case costs time only.
#
#   quotient alone   `_div_exact`: one division of the high words settles
#                    the integer part unless the quotient is within a margin
#                    of an integer; then the pair quotient, and for a large
#                    quotient one correction of it (`_div_wide`); then the
#                    exact residual.
#   remainder        `_quotrem_fast`: the residual `x - q y` formed exactly
#                    by error-free transforms, the trial quotient corrected
#                    by at most one.
#
# The kernel is generic in the word type. Double32 has methods of its own
# in front of it, which do the exact work in one Float64 when both pairs
# fit one. Double16 stays on the limb kernel.
#
# What the kernel relies on:
#   - `two_prod(q, w)` is exact for every finite `w`, because `q` is an
#     integer: the product is a multiple of the least subnormal number.
#   - All sums are error-free, so only a certificate can fail. The guard
#     `|HI(x)| <= floatmax 2^-2p` and a finite `qf` keep every intermediate
#     finite: a trial quotient is at most `qf`, and its product with the
#     divisor is within a rounding of the running remainder, which never
#     exceeds |x|. The sums are therefore the branch-free `two_sum_`. The
#     public `two_sum` tests each sum for an overflow that cannot occur
#     here, and those tests, about thirty a pass, cost the multi-pass route
#     ten times its arithmetic on a device and 6 to 25% on the host.
#   - No bound on the quotient below infinity. With Float32 words
#     floatmax 2^-2p is only 2^80, and a bound there sent every larger
#     quotient to the limb kernel.
#   - The passes before the last underestimate the quotient (`shrink`), so
#     the running remainder stays nonnegative. It needs up to four words.
#   - The low word of every result gets `+ zero(F)`, so a zero low word is
#     `+0.0`, as `_nearest_pair` produces.

# The kernel serves the pair types and the device carrier alike. On the
# carrier every operation is on Float32 words or fixed-width integers.
const _DivremPair = Union{DoubleFloat,GPUDouble32}
@inline _dr_word(::Type{DoubleFloat{F}}) where {F} = F
@inline _dr_word(::Type{GPUDouble32}) = Float32

# A pair the kernel has proved normalized, stored as it is. The constructor
# `T(hi, lo)` would normalize again, a `two_sum` and its tests on every call.
@inline _dr_pack(::Type{DoubleFloat{F}}, hi::F, lo::F) where {F} = unsafe_double(F, hi, lo)
@inline _dr_pack(::Type{GPUDouble32}, hi::Float32, lo::Float32) = unsafe_gpudouble(hi, lo)

@inline _dr_p(::Type{F}) where {F} = precision(F)
@inline _dr_two(::Type{F}, k) where {F} = ldexp(one(F), k)

# a1 + a2 - q*(bh + bl) as three words whose sum is exact. `ok` is false when
# a fourth word would be needed. Ten error-free transforms, no branches.
@inline function _resid2(a1::F, a2::F, bh::F, bl::F, q::F) where {F}
    p1, e1 = two_prod(q, bh); p2, e2 = two_prod(q, bl)
    d, x1 = two_sum_(a1, -p1)
    m1, n1 = two_sum_(a2, -e1); m2, n2 = two_sum_(m1, -p2)
    c, c1 = two_sum_(n1, n2); c2, c3 = two_sum_(c, -e2)
    g, h = two_sum_(d, m2); h2, w = two_sum_(h, c2); g1, g2 = two_sum_(g, h2)
    return g1, g2, w, (x1 == 0) & (c1 == 0) & (c3 == 0)
end

# The general form: a four-word value minus q*(bh + bl), as four exact words,
# by four distillation passes over the seven terms and one renormalization.
@inline function _resid4(a1::F, a2::F, a3::F, a4::F, bh::F, bl::F, q::F) where {F}
    p1, e1 = two_prod(q, bh); p2, e2 = two_prod(q, bl)
    s, t1 = two_sum_(a1, -p1); s, t2 = two_sum_(s, a2); s, t3 = two_sum_(s, -p2)
    s, t4 = two_sum_(s, -e1); s, t5 = two_sum_(s, a3); s, t6 = two_sum_(s, -e2); s, t7 = two_sum_(s, a4)
    r, u1 = two_sum_(t1, t2); r, u2 = two_sum_(r, t3); r, u3 = two_sum_(r, t4)
    r, u4 = two_sum_(r, t5); r, u5 = two_sum_(r, t6); r, u6 = two_sum_(r, t7)
    w, v1 = two_sum_(u1, u2); w, v2 = two_sum_(w, u3); w, v3 = two_sum_(w, u4)
    w, v4 = two_sum_(w, u5); w, v5 = two_sum_(w, u6)
    z, y1 = two_sum_(v1, v2); z, y2 = two_sum_(z, v3); z, y3 = two_sum_(z, v4); z, y4 = two_sum_(z, v5)
    w, z = two_sum_(w, z); r, w = two_sum_(r, w); s, r = two_sum_(s, r)
    r, w = two_sum_(r, w); w, z = two_sum_(w, z)
    return s, r, w, z, (y1 == 0) & (y2 == 0) & (y3 == 0) & (y4 == 0)
end

# The nearest pair of g1 + g2 + g3 + g4: hi = RN(sum), lo = RN(sum - hi).
# g1, g2, g3 are exact. g4 is exact when `exact4`, and otherwise carries a
# relative error below 2^(13 - p). `ok` is false where either rounding is not
# certain. `t` has the sign of the part of the sum that `lo` dropped.
@inline function _dr_pair(g1::F, g2::F, g3::F, g4::F, exact4::Bool) where {F}
    lo, e = two_sum_(g2, g3)
    t = e + g4
    exact = (e == 0) & (g4 == 0) | exact4 & ((e == 0) | (g4 == 0))
    tb = t * (1 + _dr_two(F, 13 - _dr_p(F)))
    oklo = (g4 == 0) | (lo + tb == lo)
    okhi = (g1 + lo == g1) & ((t == 0) & exact | (g1 + lo * (1 + 2eps(F)) == g1))
    return g1, lo, oklo & okhi, t
end

@inline _dr_below(rh, rl, bh, bl) = (rh < bh) | ((rh == bh) & (rl < bl))

# The sum is g1 + tau with tau = g2 + g3 + g4, and lo = RN(g2 + g3) with the
# exact error e, so tau = lo + e + g4. Low word: with g4 == 0, lo is RN(tau)
# by the definition of two_sum; otherwise `lo + tb == lo` shows that a value
# at least as large as |e + g4| leaves lo unchanged. High word: `g1 + lo ==
# g1` puts lo inside the rounding interval of g1. If what was dropped is
# exactly zero that settles it, ties included (`_nearest_pair` also keeps an
# even g1 on a tie); if not, tau lies between lo and its neighbour away from
# zero, and the second test shows that neighbour is inside the interval too.

# The multi-step driver, for magnitudes a = (ah, al) and b = (bh, bl).
# `up`: the caller wants the quotient one above the truncated one whenever the
# remainder is nonzero (RoundUp with equal signs, RoundDown with unequal ones).
# Returns (qh, ql, rh, rl, ok): quotient pair, remainder pair, certificate.
@noinline function _dr_steps(ah::F, al::F, bh::F, bl::F, up::Bool, wantq::Bool) where {F}
    r1, r2, r3, r4 = ah, al, zero(F), zero(F)
    Q1 = zero(F); Q2 = zero(F); Q3 = zero(F); QR = zero(F); n = 0
    bad = (zero(F), zero(F), zero(F), zero(F), false)
    lim = _dr_two(F, _dr_p(F) - 4); shrink = 1 - _dr_two(F, 5 - _dr_p(F))
    qf = r1 / bh
    while qf >= lim                      # each pass removes p - 5 quotient bits
        n += 1
        n > 100 && return bad
        q = floor(qf * shrink)           # an integer that underestimates
        ok = false
        if n == 1
            g1, g2, g3, ok = _resid2(r1, r2, bh, bl, q)
            ok && ((r1, r2, r3, r4) = (g1, g2, g3, zero(F)))
        end
        if !ok
            r1, r2, r3, r4, ok = _resid4(r1, r2, r3, r4, bh, bl, q)
        end
        (ok & (r1 >= 0)) || return bad
        n == 1 ? (Q1 = q) : n == 2 ? (Q2 = q) : n == 3 ? (Q3 = q) : (QR += q)
        qf = r1 / bh
    end
    q = floor(qf) + up
    local rh, rl
    edge = false
    for attempt in 1:2                   # the trial quotient is off by at most one
        g1, g2, g3, g4, ok = _resid4(r1, r2, r3, r4, bh, bl, q)
        rh, rl, ok2, t = _dr_pair(g1, g2, g3, g4, true)
        (ok & ok2) || return bad
        up && ((rh, rl, t) = (zero(F) - rh, -rl, -t))   # a zero stays +0
        if (rh == bh) & (rl == bl) & (t < 0)
            edge = true                  # below b, but rounds to b
            break
        end
        if rh < 0
            q += up ? one(F) : -one(F)
        elseif !_dr_below(rh, rl, bh, bl)
            q += up ? -one(F) : one(F)
        else
            break
        end
        attempt == 2 && return bad
    end
    if edge
        b = DoubleFloat{F}(bh, bl)
        lower = _bounded_remainder(b, b)
        rh, rl = HI(lower), LO(lower)
    end
    wantq || return (zero(F), zero(F), rh, rl, true)
    n == 0 && return (q, zero(F), rh, rl, true)
    s, t = two_sum_(Q1, n >= 2 ? Q2 : q)  # the quotient is the sum of the trial integers
    n == 1 && return (s, t, rh, rl, true)
    t, u = two_sum_(t, n >= 3 ? Q3 : q)
    n >= 4 && (QR += q)
    tail = n == 3 ? q : n >= 4 ? QR : zero(F)
    s, t = two_sum_(s, t); t, u = two_sum_(t, u); s, t = two_sum_(s, t)
    qh, ql, ok3, _ = _dr_pair(s, t, u, tail, n <= 3)
    return (qh, ql, rh, rl, ok3)
end

# The `edge` case in `_dr_steps`: the exact remainder is below |y| but its
# nearest pair equals |y|. `_quotrem` returns the pair next below |y| there
# (`_bounded_remainder`), and so does the kernel. `t < 0` proves the exact
# value is below, `t` being the sign of what the pair rounding dropped.

# The remainder, and the quotient when `wantq`.
#
# `_quotrem_fast_words` is the whole computation for a quotient below
# `_dr_qmax`, and it is the part that is inlined. With magnitudes
# a = (ah, al) and b = (bh, bl) and the trial integer q, the residual
# a - q b is the sum of four exact words:
#
#   d = ah - q bh     one `fma`. For q = 0 it is ah. Otherwise ah >= bh, so
#                     the exact value is a multiple of the last place of bh,
#                     and it is representable when its magnitude is below
#                     2^p of that place. Rounding is monotone, so a returned
#                     |d| <= bh proves that, and the test is made on every
#                     call. The trial integer puts the exact value in
#                     (-bh/16, bh), so the test fails only for a directed
#                     quotient taken one too high.
#   t, te             al - RN(q bl), by `two_sum`
#   e                 the error of RN(q bl), exact because q is an integer
#
# The pair is rh = RN(d + t) and rl = RN(g + w), with g the error of rh and
# w = te - e. It is accepted when w is exact (`we == 0`), so that g + w is
# all that rh left out, and when the neighbour of rl away from zero still
# leaves rh in place: the exact g + w lies between zero and that neighbour,
# so rh is the nearest word of the whole sum. This is the test of `_dr_pair`
# without its separate treatment of a tie, which goes to the general route.
#
# No guard against overflow is needed: q bh is within a factor of two of ah,
# and the `fma` rounds only the small difference. A directed mode that needs
# the quotient one above the truncated one takes q one higher and forms
# a - q b once; the negation of that is |y| - r. That needs |x| >= |y|
# (`qf >= 1`): below it ah can have bits under the last place of bh. The
# acceptance test is 0 <= r < |y| either way, and `zero(F) - rh` keeps a zero
# at +0 before the sign of the result is applied. Whatever the block does
# not accept goes to `_quotrem_general_words`, out of line.
@inline _dr_qmax(::Type{F}) where {F} = _dr_two(F, _dr_p(F) - 4)

@inline function _quotrem_fast_words(x::T, y::T, mode, wantq::Bool) where {T<:_DivremPair}
    F = _dr_word(T)
    xh, xl = HILO(x); yh, yl = HILO(y)
    ax, ay = abs(xh), abs(yh)
    qf = ax / ay
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    ah, al = xneg ? (-xh, -xl) : (xh, xl)
    bh, bl = yneg ? (-yh, -yl) : (yh, yl)
    if (qf < _dr_qmax(F)) & (ax > 0) & (ay < F(Inf)) & (!up | (qf >= 1))
        q = floor(qf) + up
        d = fma(-q, bh, ah)
        p = q * bl; e = fma(q, bl, -p)
        t, te = two_sum_(al, -p)
        w, we = two_sum_(te, -e)
        rh, g = two_sum_(d, t)
        rl = g + w
        ok = (abs(d) <= bh) & (we == 0) & (rh + rl * (1 + 2eps(F)) == rh)
        rh, rl = up ? (zero(F) - rh, -rl) : (rh, rl)
        if ok & (rh >= 0) & _dr_below(rh, rl, bh, bl)
            return _dr_pack(T, qneg ? -q : q, zero(F)), _dr_pack(T, rneg ? -rh : rh, (rneg ? -rl : rl) + zero(F))
        end
    end
    return _quotrem_general_words(x, y, mode, wantq, qf)
end

# Every finite case: one pass with the general residual for a quotient below
# `_dr_qmax`, the multi-step driver above it, and `_quotrem` where a
# certificate fails or an operand is zero, not finite, or near overflow.
@noinline function _quotrem_general_words(x::T, y::T, mode, wantq::Bool, qf) where {T<:_DivremPair}
    F = _dr_word(T)
    xh, xl = HILO(x); yh, yl = HILO(y)
    ax, ay = abs(xh), abs(yh)           # qf is ax / ay, from the caller
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    ah, al = xneg ? (-xh, -xl) : (xh, xl)
    bh, bl = yneg ? (-yh, -yl) : (yh, yl)
    if (qf < _dr_qmax(F)) & (ax > 0) & (ay < F(Inf))
        q = floor(qf) + up
        g1, g2, g3, ok = _resid2(ah, al, bh, bl, q)
        rh, rl, ok2, _ = _dr_pair(g1, g2, g3, zero(F), true)
        rh, rl = up ? (zero(F) - rh, -rl) : (rh, rl)
        if ok & ok2 & (rh >= 0) & _dr_below(rh, rl, bh, bl)
            return T(qneg ? -q : q, zero(F)), T(rneg ? -rh : rh, (rneg ? -rl : rl) + zero(F))
        end
    end
    big = floatmax(F) * _dr_two(F, -2 * _dr_p(F))
    ((ax <= big) & (ax > 0) & (ay < F(Inf)) & (qf < F(Inf))) || return _quotrem(x, y, mode)
    qh, ql, rh, rl, ok = _dr_steps(ah, al, bh, bl, up, wantq)
    ok || return _quotrem(x, y, mode)
    return T(qneg ? -qh : qh, (qneg ? -ql : ql) + zero(F)), T(rneg ? -rh : rh, (rneg ? -rl : rl) + zero(F))
end

@inline _quotrem_fast(x::DoubleFloat{F}, y::DoubleFloat{F}, mode, wantq::Bool) where {F} =
    _quotrem_fast_words(x, y, mode, wantq)

# The quotient alone, which `div`, `fld` and `cld` use. Three tiers, each
# returning only what it can prove, then the exact residual.
#
# First tier, `_div_exact`: with qf = |HI(x)| / |HI(y)| and both pairs
# normalized, the quotient Q of the pair values has |Q - qf| <= 3 2^-p qf. If
# qf is below `_dr_qmax` and further than 2^(3-p) qf from the integers on
# both sides, trunc(Q) = floor(qf) is certain, the remainder is certainly not
# zero, and a directed mode adds one without looking at it. `_div_exact` must
# stay small and inlined, with one call out of line behind it: with the
# second tier inlined, or with a second call site, the first tier took 4.7 ns
# in place of 1.3. No test for special values is needed in front: a NaN, a
# zero `x`, or a zero or infinite `y` makes `qf` zero, infinite or NaN, each
# of which fails every tier and reaches `_quotrem` through `_quotrem_fast`.
#
# Second tier, in `_div_wide`: the pair quotient z = (zh, zl), with
# |Q - z| <= 2^(8-2p) zh, for qf below 2^(2p-10). Its integer part is certain
# unless z is within that margin of an integer. No branch on whether zh is
# an integer: for 2^49 to 2^61 it is one about half the time.
#
# Third tier, for qf from `_dr_qmax` up: delta = (a - z b) / bh from the
# residual of the pair quotient, so that Q = zh + zl + delta within
# eps3 = 2^(10-3p) zh. The identity Q = z + (a - z b) / b is exact; the
# residual is the sum of eight terms, the five large ones added without
# error, and what the three small ones, the division by bh alone and a
# rounded tail cost is below 2^(6-3p) zh. zh is an integer here. With
# l1 + l2 = zl + delta exactly:
#   |l1| < 2^(p-2):   floor(l1) is the low word, unless l1 + l2 is within
#                     eps3 of an integer
#   |l1| >= 2^(p+2):  l1 is the low word, unless l2 widened by 1 + eps3 (the
#                     integer part and a directed step move Q by at most 1)
#                     could change its rounding
# and zh is the high word if the low part, widened the same way, leaves it
# in place. Between the two ranges of l1, and wherever a test fails, the
# exact residual decides. The lower bound on |x| keeps what underflow or a
# flushing device can remove from the residual far below eps3.
@noinline _div_resid(x, y, mode) = first(_quotrem_fast(x, y, mode, true))

@inline function _div_exact(x::T, y::T, mode) where {T<:_DivremPair}
    F = _dr_word(T)
    xh, yh = HI(x), HI(y)
    qf = abs(xh) / abs(yh)
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    q = floor(qf); frac = qf - q; d = qf * _dr_two(F, 3 - _dr_p(F))
    if (qf < _dr_qmax(F)) & (frac > d) & (1 - frac > d)
        q += up
        return _dr_pack(T, qneg ? -q : q, zero(F))
    end
    return _div_wide(x, y, mode, qf)
end

@noinline _div_wide(x::T, y::T, mode, qf) where {T<:_DivremPair} = _div_wide_words(x, y, mode, qf)

# `qf` is the quotient of the high-word magnitudes, from the caller.
@inline function _div_wide_words(x::T, y::T, mode, qf) where {T<:_DivremPair}
    F = _dr_word(T); p = _dr_p(F)
    xh, xl = HILO(x); yh, yl = HILO(y)
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    big = floatmax(F) * _dr_two(F, -2p)
    ah, al = signbit(xh) ? (-xh, -xl) : (xh, xl)
    bh, bl = signbit(yh) ? (-yh, -yl) : (yh, yl)
    ((qf >= 1) & (qf < F(Inf)) & (ah <= big)) || return _div_resid(x, y, mode)
    p1 = qf * bh; e1 = fma(qf, bh, -p1)                # `div_pair_core`, its first division given
    zh, zl = two_hilo_sum_(qf, fma(-qf, bl, ((ah - p1) - e1) + al) / bh)
    if qf < _dr_two(F, 2p - 10)
        fh = floor(zh); int = fh == zh
        fl = ifelse(int, floor(zl), zero(F))
        frac = ifelse(int, zl - fl, (zh - fh) + zl)
        d = zh * _dr_two(F, 8 - 2p) + ifelse(int, zero(F), _dr_two(F, 2 - p))
        if (frac > d) & (1 - frac > d)
            h, l = two_sum_(fh, fl + up)
            return _dr_pack(T, qneg ? -h : h, (qneg ? -l : l) + zero(F))
        end
    end
    ((qf >= _dr_qmax(F)) & (ah >= floatmin(F) * _dr_two(F, 3p + 8))) || return _div_resid(x, y, mode)
    p1 = zh * bh; e1 = fma(zh, bh, -p1)
    p2 = zh * bl; e2 = fma(zh, bl, -p2)
    p3 = zl * bh; e3 = fma(zl, bh, -p3)
    s, t1 = two_sum_(ah - p1, al); s, t2 = two_sum_(s, -e1); s, t3 = two_sum_(s, -p2); s, t4 = two_sum_(s, -p3)
    dl = (s + ((((t1 + t2) + (t3 + t4)) - (e2 + e3)) - zl * bl)) / bh
    l1, l2 = two_sum_(zl, dl)
    eps3 = zh * _dr_two(F, 10 - 3p)
    c = 1 + 4eps(F)
    m = (abs(l1) + 2 + eps3) * c
    okhi = (zh >= _dr_two(F, p)) & (zh + m == zh) & (zh - m == zh)
    a1 = abs(l1)
    if a1 < _dr_two(F, p - 2)
        fl = floor(l1); frac = (l1 - fl) + l2
        dA = eps3 + _dr_two(F, 2 - p)
        if okhi & (frac > dA) & (1 - frac > dA)
            lo = fl + up
            return _dr_pack(T, qneg ? -zh : zh, (qneg ? -lo : lo) + zero(F))
        end
    elseif a1 >= _dr_two(F, p + 2)
        m2 = (abs(l2) + 1 + eps3) * c
        if okhi & (l1 + m2 == l1) & (l1 - m2 == l1)
            return _dr_pack(T, qneg ? -zh : zh, (qneg ? -l1 : l1) + zero(F))
        end
    end
    return _div_resid(x, y, mode)
end

# Double32. Most pairs fit one Float64 exactly (`ea == eb == 0`), and there
# the hardware does the exact work. With a and b the pair values,
# qh = RN(a / b), the residual a - qh b is exact in one `fma`, and
# ql = RN(r / b), so Q = qh + ql within 2^-104 qh. The integer
# N = floor(Q) + up is then one Float64 word (Q below 2^52), two words, or
# two words known within u = 1 + 2^-102 qh (|ql| at least 2^54, where every
# neighbour of ql is an integer), and `h, l` is its nearest Float32 pair:
# `l` is certain when the sum's error and u, doubled, do not move its
# rounding, `h` as in `_quotrem_fast_words`. A pair that does not fit a
# Float64 takes the tiers above on its Float32 words.
@inline function _div_exact(x::Double32, y::Double32, mode)
    xh, yh = HI(x), HI(y)
    qf = abs(xh) / abs(yh)
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    q = floor(qf); frac = qf - q; d = qf * Float32(0x1p-21)
    if (qf < Float32(0x1p20)) & (frac > d) & (1 - frac > d)      # first tier, Float32
        q += up
        return unsafe_double(Float32, qneg ? -q : q, 0.0f0)
    end
    return _div_wide(x, y, mode, qf)
end

@noinline function _div_wide(x::Double32, y::Double32, mode, qf)
    xh, xl = Float64(HI(x)), Float64(LO(x)); yh, yl = Float64(HI(y)), Float64(LO(y))
    a, ea = two_sum_(xh, xl); b, eb = two_sum_(yh, yl)             # exact iff ea == eb == 0
    qneg = signbit(xh) != signbit(yh)
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    a = abs(a); b = abs(b)
    qh = a / b
    ((ea == 0) & (eb == 0)) || return _div_wide_words(x, y, mode, qf)
    ((qh >= 1) & (qh < Inf)) || return _div_resid(x, y, mode)
    ql = fma(-qh, b, a) / b
    e3 = qh * 0x1p-102
    fh = floor(qh)
    if fh != qh                                   # Q below 2^52: one word holds the integer
        frac = (qh - fh) + ql; d = e3 + 0x1p-50
        ((frac > d) & (1 - frac > d)) || return _div_resid(x, y, mode)
        return _pair32(qneg ? -(fh + up) : fh + up)
    end
    aql = abs(ql)
    if aql < 0x1p50
        fl = floor(ql); frac = ql - fl; d = e3 + 0x1p-50
        ((frac > d) & (1 - frac > d)) || return _div_resid(x, y, mode)
        nl = fl + up; u = 0.0
    elseif aql >= 0x1p54
        nl = ql; u = 1 + e3
    else
        return _div_resid(x, y, mode)
    end
    h = Float32(qh)
    rs, re = two_sum_(qh - Float64(h), nl)
    l = Float32(rs)
    w = 2 * (abs(re) + u)
    ok = (Float32(rs + w) == l) & (Float32(rs - w) == l) & (h + l * (1 + 2eps(Float32)) == h) & (abs(h) < Inf32)
    ok || return _div_resid(x, y, mode)
    return unsafe_double(Float32, qneg ? -h : h, (qneg ? -l : l) + 0.0f0)
end

# The remainder in one `fma`. `a` and `b` are the exact pair values. With
# the right `q`, a - q b lies in [0, b) and is a multiple of the lower of the
# two operands' last bits; it has at most 53 bits, so the `fma` returns it
# exactly. With a wrong `q` the exact value is negative or at least `b`, the
# rounded one shows the same, and the second `fma` uses the corrected `q`.
# `(!up | (qf >= 1))` is required: for |x| < |y| with the ceiling quotient
# the result is |y| - |x|, where |x| may have bits far below the last bit of
# |y|. `_bounded_remainder` stays because a remainder that is exact in
# Float64 can still round up to |y| as a pair.
@inline function _quotrem_fast(x::Double32, y::Double32, mode, wantq::Bool)
    xh, xl = Float64(HI(x)), Float64(LO(x)); yh, yl = Float64(HI(y)), Float64(LO(y))
    a, ea = two_sum_(xh, xl); b, eb = two_sum_(yh, yl)
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    aa, bb = abs(a), abs(b)
    qf = aa / bb
    if (ea == 0) & (eb == 0) & (qf < 0x1p49) & (aa > 0) & (bb < Inf) & (!up | (qf >= 1))
        q = floor(qf) + up
        r = fma(-q, bb, aa); r = up ? 0.0 - r : r
        if !((r >= 0) & (r < bb))                      # trial quotient off by one
            q += (r < 0) == up ? 1.0 : -1.0
            r = fma(-q, bb, aa); r = up ? 0.0 - r : r
        end
        if (r >= 0) & (r < bb)
            R = _pair32(rneg ? -r : r)
            # r < |y| exactly, so its pair is at most |y|: only equality is out of bounds
            (abs(HI(R)) == abs(HI(y))) && return _pair32(qneg ? -q : q), _bounded_remainder(R, y)
            return _pair32(qneg ? -q : q), R
        end
    end
    return _quotrem_fast_words(x, y, mode, wantq)      # the generic kernel above
end

# Double16. Every finite pair is one Float64 exactly, so the fused
# remainder of the Double32 route above applies to every operand. An
# integer quotient past the largest Float16 is left to the exact kernel.
@inline function _quotrem_fast(x::Double16, y::Double16, mode, wantq::Bool)
    xh, yh = HI(x), HI(y)
    a = Float64(xh) + Float64(LO(x)); b = Float64(yh) + Float64(LO(y))
    xneg, yneg = signbit(xh), signbit(yh)
    qneg = xneg != yneg
    rneg = mode === RoundToZero ? xneg : mode === RoundDown ? yneg : !yneg
    up = (mode === RoundDown) & qneg | (mode === RoundUp) & !qneg
    aa, bb = abs(a), abs(b)
    qf = aa / bb
    if (qf < 0x1p15) & (aa > 0) & (bb < Inf) & (!up | (qf >= 1))
        q = floor(qf) + up
        r = fma(-q, bb, aa); r = up ? 0.0 - r : r
        if !((r >= 0) & (r < bb))                      # trial quotient off by one
            q += (r < 0) == up ? 1.0 : -1.0
            r = fma(-q, bb, aa); r = up ? 0.0 - r : r
        end
        if (r >= 0) & (r < bb)
            Q = Double16(qneg ? -q : q)
            R = Double16(rneg ? -r : r)
            (abs(HI(R)) == abs(yh)) && return Q, _bounded_remainder(R, y)
            return Q, R
        end
    end
    return _quotrem(x, y, mode)
end

"""
    divrem(x::DoubleFloat, y::DoubleFloat)

Return the integer quotient and the remainder formed from the exact values
of both pairs. Each result rounds to a pair, and a nonzero remainder has
magnitude strictly below that of the divisor. The Float64-word fallback
allocates BigInts; the Float32- and Float16-word kernels use fixed storage.
"""
Base.divrem(x::Double16, y::Double16) = _quotrem_fast(x, y, RoundToZero, true)
Base.divrem(x::Double16, y::Double16, mode::_DivremModes) = _quotrem_fast(x, y, mode, true)
Base.divrem(x::DoubleFloat, y::DoubleFloat, mode::_DivremModes) = divrem(promote(x, y)..., mode)
Base.divrem(x::DoubleFloat, y::IEEEFloat, mode::_DivremModes) = divrem(promote(x, y)..., mode)
Base.divrem(x::IEEEFloat, y::DoubleFloat, mode::_DivremModes) = divrem(promote(x, y)..., mode)
Base.div(x::Double16, y::Double16, mode::_DivremModes) = first(_quotrem_fast(x, y, mode, true))
Base.rem(x::Double16, y::Double16) = last(_quotrem_fast(x, y, RoundToZero, false))
Base.mod(x::Double16, y::Double16) = last(_quotrem_fast(x, y, RoundDown, false))

# Float64 and Float32 words take the floating-point kernels; the methods
# above serve Float16 through its exact Float64 value.
const _FastDivrem = Union{Float32,Float64}

Base.div(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:_FastDivrem} =
    _div_exact(x, y, mode)
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundToZero, false))
Base.mod(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundDown, false))
Base.divrem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    _quotrem_fast(x, y, RoundToZero, true)
Base.divrem(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:_FastDivrem} =
    _quotrem_fast(x, y, mode, true)
Base.fldmod(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:_FastDivrem} =
    _quotrem_fast(x, y, RoundDown, true)
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}, ::RoundingMode{:Down}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundDown, false))
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}, ::RoundingMode{:Up}) where {F<:_FastDivrem} =
    last(_quotrem_fast(x, y, RoundUp, false))

"""
    rem(x::DoubleFloat, y::DoubleFloat, RoundNearest)

The remainder `x - n y` for the integer `n` nearest the exact quotient, a
tie going to the even one, rounded to a pair. Its magnitude is at most half
that of `y`.
"""
function Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}, ::RoundingMode{:Nearest}) where {F<:IEEEFloat}
    # The truncating remainder r, with 0 <= |r| < |y|. The result is r, or
    # the remainder for the quotient one further from zero, |r| - |y|. Each
    # is the nearest pair of its exact value; the second is not formed from
    # the first, which has been rounded.
    q, r = _quotrem_fast(x, y, RoundToZero, true)
    # A NaN stays, an infinite divisor leaves `x`, and a zero keeps its sign.
    (isfinite(HI(r)) & isfinite(HI(y)) & !iszero(HI(r))) || return r
    ax, ay = abs(x), abs(y)
    rh, rl = HILO(abs(r))
    bh, bl = HILO(ay)
    th = rh + rh
    # Doubling is exact; where it overflows, |r| is above half of any |y|.
    isfinite(th) || return _rem_away(x, ax, ay)
    # 2|r| - |y| to within a few units of the pair's last place, which
    # decides every case that is not a tie or next to one.
    d = HI(unsafe_double(F, th, rl + rl) - ay)
    tol = bh * ldexp(one(F), 8 - 2 * precision(F))
    d < -tol && return r
    d > tol && return _rem_away(x, ax, ay)
    # At or next to a tie. With h = |y| / 2 and |x| = k h + s, 0 <= s < h:
    # the exact |r| is s for an even k and h + s for an odd one, and it is
    # within rounding of h. So s is zero exactly at a tie, next to zero
    # when |r| is above h, and next to h when |r| is below it. A remainder
    # rounds to zero only when it is zero.
    hh, hl = bh * F(0.5), bl * F(0.5)
    (hh + hh == bh) & (hl + hl == bl) || return _rem_nearest_exact(x, y)
    s = last(_quotrem_fast(ax, unsafe_double(F, hh, hl), RoundToZero, false))
    if iszero(HI(s))
        return _quotient_odd(ax, ay, q) ? _rem_away(x, ax, ay) : r
    end
    return HI(s) < hh * F(0.5) ? _rem_away(x, ax, ay) : r
end

# The remainder for the quotient one further from zero than the truncated
# one: |x| - (q + 1) |y| as the kernel forms it, with the sign of -x.
@inline function _rem_away(x::DoubleFloat{F}, ax::DoubleFloat{F}, ay::DoubleFloat{F}) where {F<:IEEEFloat}
    z = last(_quotrem_fast(ax, ay, RoundUp, false))
    return signbit(HI(x)) ? -z : z
end

# Whether the integer quotient is odd, at an exact tie. A quotient below
# 2^p is its own high word. A larger one may not be a pair, so its parity
# is read from the remainder against twice the divisor, which is |y| / 2
# for an even quotient and 3 |y| / 2 for an odd one: far enough from |y|
# for the rounded remainder to decide. Doubling cannot overflow there, the
# divisor being far below the dividend.
function _quotient_odd(ax::DoubleFloat{F}, ay::DoubleFloat{F}, q::DoubleFloat{F}) where {F<:IEEEFloat}
    qh = abs(HI(q))
    qh < maxintfloat(F) && return qh - 2 * floor(qh / 2) == one(F)
    twice = unsafe_double(F, 2 * HI(ay), 2 * LO(ay))
    return last(_quotrem_fast(ax, twice, RoundToZero, false)) > ay
end

# Half the divisor is not a pair (a subnormal low word): exact arithmetic.
@noinline function _rem_nearest_exact(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat}
    a = Rational{BigInt}(HI(x)) + Rational{BigInt}(LO(x))
    b = Rational{BigInt}(HI(y)) + Rational{BigInt}(LO(y))
    r = a - round(a / b, RoundNearest) * b
    return iszero(r) ? copysign(zero(DoubleFloat{F}), x) : DoubleFloat{F}(r)
end

# GPUDouble32. The carrier runs the generic kernel above on its Float32
# words, with no Float64 tier, and the limb kernel (fixed-width integers)
# wherever that one declines.
#
# A device may flush subnormal numbers to zero, results and operands both.
# The quotient tiers (`_div_exact`, `_div_wide`) hold there as they are: they
# compare a quotient with margins that are normal numbers or flush to zero
# on the failing side, and an operand read as zero gives a quotient of zero,
# infinity or NaN, which reaches the limb kernel. The remainder kernel
# relies on error-free transforms, which are error-free under flushing only
# if no nonzero intermediate is subnormal. Every intermediate is an integer
# multiple of the last place of the last nonzero word of `x` or of `y`. So
# the kernel runs where that word is at least floatmin * 2^(p-1) in both
# operands, its last place then being at least floatmin; the limb kernel
# takes the rest. The test is on the integer bits, which a device reads as
# they are stored.
@inline function _dr_flush_safe(x::GPUDouble32)
    h, l = HILO(x)
    hb = reinterpret(UInt32, h) & 0x7fffffff
    lb = reinterpret(UInt32, l) & 0x7fffffff
    cutoff = reinterpret(UInt32, ldexp(floatmin(Float32), precision(Float32) - 1))
    # Unsigned subtraction includes zero by wrapping it above the cutoff.
    # Keep the zero test in integer arithmetic even when inputs flush.
    return (hb >= cutoff) & (lb - UInt32(1) >= cutoff - UInt32(1))
end

@noinline function _quotrem(x::GPUDouble32, y::GPUDouble32, mode::_DivremModes)
    q, r = _quotrem(Double32(x), Double32(y), mode)
    return GPUDouble32(q), GPUDouble32(r)
end

@inline _quotrem_fast(x::GPUDouble32, y::GPUDouble32, mode, wantq::Bool) =
    (_dr_flush_safe(x) & _dr_flush_safe(y)) ? _quotrem_fast_words(x, y, mode, wantq) : _quotrem(x, y, mode)

@inline Base.divrem(x::GPUDouble32, y::GPUDouble32, mode::_DivremModes = RoundToZero) =
    _quotrem_fast(x, y, mode, true)
@inline Base.div(x::GPUDouble32, y::GPUDouble32, mode::_DivremModes) = _div_exact(x, y, mode)
@inline Base.rem(x::GPUDouble32, y::GPUDouble32) = last(_quotrem_fast(x, y, RoundToZero, false))
@inline Base.mod(x::GPUDouble32, y::GPUDouble32) = last(_quotrem_fast(x, y, RoundDown, false))
@inline Base.fldmod(x::GPUDouble32, y::GPUDouble32) = _quotrem_fast(x, y, RoundDown, true)
