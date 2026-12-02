# word kernels for the meld prototype: Float32 only, branch-free
const T = Float32
@inline two_sum_(a::T, b::T) = (s = a + b; bb = s - a; (s, (a - (s - bb)) + (b - bb)))
@inline fast_two_sum_(a::T, b::T) = (s = a + b; (s, b - (s - a)))
@inline two_prod_(a::T, b::T) = (p = a * b; (p, fma(a, b, -p)))
@inline function add_core(xh::T, xl::T, yh::T, yl::T)
    h, l = two_sum_(xh, yh); th, tl = two_sum_(xl, yl)
    h, l = fast_two_sum_(h, l + th)
    fast_two_sum_(h, tl + l)
end
@inline function mul_core(xh::T, xl::T, yh::T, yl::T)       # contraction-closed
    p, e = two_prod_(xh, yh)
    fast_two_sum_(p, e + fma(xl, yh, xh * yl))
end
@inline function div_core(xh::T, xl::T, yh::T, yl::T)
    q = xh / yh
    p, e = two_prod_(q, yh)
    r = ((xh - p) - e) + xl
    fast_two_sum_(q, fma(-q, yl, r) / yh)
end
const BIG = Float32(0x1p125)   # heads at or above this take the scaled form
@inline function add_w(x::NTuple{2,T}, y::NTuple{2,T})
    xh, xl = x; yh, yl = y
    big = (abs(xh) >= BIG) | (abs(yh) >= BIG)
    s = ifelse(big, 0.25f0, 1f0); u = ifelse(big, 4f0, 1f0)
    zh, zl = add_core(xh * s, xl * s, yh * s, yl * s)
    ch, cl = two_sum_(xl, yl)                    # heads cancel exactly: the tails are the sum
    cancel = (xh == -yh) & isfinite(xh) & (xh != 0)
    rh = zh * u; rl = zl * u
    ok = isfinite(rh)
    h0 = xh + yh
    special = !isfinite(xh) | !isfinite(yh)
    hi = ifelse(cancel, ch, ifelse(ok, ifelse(rh == 0, h0, rh), ifelse(special, h0, copysign(T(Inf), zh))))
    lo = ifelse(cancel, cl, ifelse(ok, rl, 0f0))
    (hi, lo)
end
@inline function mul_w(x::NTuple{2,T}, y::NTuple{2,T})
    xh, xl = x; yh, yl = y
    h0 = xh * yh
    big = abs(h0) >= BIG                          # false for NaN
    xbig = abs(xh) >= abs(yh)
    sx = ifelse(big & xbig, Float32(0x1p-32), 1f0); sy = ifelse(big & !xbig, Float32(0x1p-32), 1f0)
    u = ifelse(big, Float32(0x1p32), 1f0)
    zh, zl = mul_core(xh * sx, xl * sx, yh * sy, yl * sy)
    rh = zh * u; rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh) | isnan(h0)
    hi = ifelse(ok, ifelse(rh == 0, h0, rh), ifelse(special, h0, copysign(T(Inf), h0)))
    (hi, ifelse(ok, rl, 0f0))
end
@inline function div_w(x::NTuple{2,T}, y::NTuple{2,T})
    xh, xl = x; yh, yl = y
    h0 = xh / yh
    zh, zl = div_core(xh, xl, yh, yl)
    ok = isfinite(zh) & isfinite(yh)
    (ifelse(ok & (zh != 0), zh, h0), ifelse(ok, zl, 0f0))
end
# integer-valued rounding on the exact pair
@inline _isint(h::T) = trunc(h) == h
@inline _iseven(h::T) = (abs(h) >= Float32(0x1p24)) | (trunc(h * 0.5f0) == h * 0.5f0)
@inline function floor_w(x::NTuple{2,T})
    h, l = x; int = _isint(h)
    a, b = fast_two_sum_(h, floor(l)); a = ifelse(l == 0, h, a)
    fin = isfinite(h)
    (ifelse(fin & int, a, ifelse(fin, floor(h), h)), ifelse(fin & int, b, 0f0))
end
@inline function ceil_w(x::NTuple{2,T})
    h, l = x; int = _isint(h)
    a, b = fast_two_sum_(h, ceil(l)); a = ifelse(l == 0, h, a)
    fin = isfinite(h)
    (ifelse(fin & int, a, ifelse(fin, ceil(h), h)), ifelse(fin & int, b, 0f0))
end
@inline function trunc_w(x::NTuple{2,T})
    f = floor_w(x); c = ceil_w(x); neg = signbit(x[1])
    (ifelse(neg, c[1], f[1]), ifelse(neg, c[2], f[2]))
end
@inline function round_w(x::NTuple{2,T})          # nearest, ties to even
    h, l = x; int = _isint(h); fin = isfinite(h)
    # head integral: the tail carries the fraction
    rl = round(l)                                   # ties to even on the tail alone
    tie = abs(l) == 0.5f0
    rl = ifelse(tie, ifelse(_iseven(h), 0f0, copysign(1f0, l)), rl)
    a, b = fast_two_sum_(h, rl); a = ifelse(rl == 0, h, a)
    # head fractional: the tail only breaks a tie of the head
    rh = round(h)
    htie = abs(h - trunc(h)) == 0.5f0
    rh = ifelse(htie & (l > 0), ceil(h), ifelse(htie & (l < 0), floor(h), rh))
    (ifelse(fin & int, a, ifelse(fin, rh, h)), ifelse(fin & int, b, 0f0))
end
# --- second form: ordered head sum, scale chosen from the head result -------------
@inline function two_sum_ord(a::T, b::T)          # exact; no intermediate exceeds max(|a+b|, |small|)
    sw = abs(b) > abs(a); g = ifelse(sw, b, a); m = ifelse(sw, a, b)
    s = g + m; (s, m - (s - g))
end
@inline function add_core2(xh::T, xl::T, yh::T, yl::T)
    h, l = two_sum_ord(xh, yh); th, tl = two_sum_(xl, yl)
    h, l = fast_two_sum_(h, l + th)
    fast_two_sum_(h, tl + l)
end
@inline function add_w2(x::NTuple{2,T}, y::NTuple{2,T})
    xh, xl = x; yh, yl = y
    h0 = xh + yh
    big = !(abs(h0) < BIG)
    s = ifelse(big, 0.25f0, 1f0); u = ifelse(big, 4f0, 1f0)
    zh, zl = add_core2(xh * s, xl * s, yh * s, yl * s)
    rh = zh * u; rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh)
    hi = ifelse(ok, ifelse(rh == 0, h0, rh), ifelse(special, h0, copysign(T(Inf), zh)))
    (hi, ifelse(ok, rl, 0f0))
end
@inline function mul_w2(x::NTuple{2,T}, y::NTuple{2,T})
    xh, xl = x; yh, yl = y
    h0 = xh * yh
    big = abs(h0) >= BIG
    s = ifelse(big, Float32(0x1p-32), 1f0); u = ifelse(big, Float32(0x1p32), 1f0)
    sw = big & (abs(yh) > abs(xh))                 # scale the larger operand
    ah = ifelse(sw, yh, xh); al = ifelse(sw, yl, xl); bh = ifelse(sw, xh, yh); bl = ifelse(sw, xl, yl)
    zh, zl = mul_core(ah * s, al * s, bh, bl)
    rh = zh * u; rl = zl * u
    ok = isfinite(rh)
    special = !isfinite(xh) | !isfinite(yh) | isnan(h0)
    (ifelse(ok, ifelse(rh == 0, h0, rh), ifelse(special, h0, copysign(T(Inf), h0))), ifelse(ok, rl, 0f0))
end
