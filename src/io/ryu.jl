# Convert an interval of binary rationals into decimal digits. Like Ryū,
# this works from the rounding interval and uses integer arithmetic to
# select a decimal coefficient before rendering any text.
const _RYU_TIMES_TEN_LIMIT = typemax(UInt128) ÷ UInt128(10)

@inline _ryu_divrem(n, divisor, ::Nothing) = divrem(n, divisor)
@inline _ryu_divrem(n, divisor, shift::Int) = n >> shift, n & (divisor - UInt128(1))

const _RYU_POW10 = ntuple(i -> UInt128(10)^i, 8)

@inline function _ryu_scale_digits(q, r, divisor, shift, factor)
    digits, remainder = _ryu_divrem(factor * r, divisor, shift)
    return factor * q + digits, remainder
end

function _ryu_coefficient(lower::UInt128, center::UInt128, upper::UInt128, divisor::UInt128)
    exponent = 1
    while center < divisor
        upper <= _RYU_TIMES_TEN_LIMIT || return nothing
        lower *= UInt128(10)
        center *= UInt128(10)
        upper *= UInt128(10)
        exponent -= 1
    end
    while divisor <= _RYU_TIMES_TEN_LIMIT && UInt128(10) * divisor <= center
        divisor *= UInt128(10)
        exponent += 1
    end
    divisor <= _RYU_TIMES_TEN_LIMIT || return nothing

    if ispow2(divisor)
        return _ryu_find_decimal(lower, center, upper, divisor, exponent, trailing_zeros(divisor))
    end
    return _ryu_find_decimal(lower, center, upper, divisor, exponent, nothing)
end

function _ryu_find_decimal(lower, center, upper, divisor, exponent, shift::S) where {S}
    qlo, rlo = _ryu_divrem(lower, divisor, shift)
    q, r = _ryu_divrem(center, divisor, shift)
    qhi, rhi = _ryu_divrem(upper, divisor, shift)
    # Leave enough high bits to multiply any remainder by this power of
    # ten. Once the interval contains an integer, remove decimal digits.
    step = clamp((leading_zeros(divisor) - 1) ÷ 4, 1, length(_RYU_POW10))
    factor = _RYU_POW10[step]
    limit = typemax(UInt128) ÷ factor
    digits = 1
    first = qlo + UInt128(!iszero(rlo))
    while first > qhi
        qhi < limit || return nothing
        qlo, rlo = _ryu_scale_digits(qlo, rlo, divisor, shift, factor)
        q, r = _ryu_scale_digits(q, r, divisor, shift, factor)
        qhi, rhi = _ryu_scale_digits(qhi, rhi, divisor, shift, factor)
        first = qlo + UInt128(!iszero(rlo))
        digits += step
    end

    twice = r << 1
    round_up = (twice > divisor) | ((twice == divisor) & isodd(q))
    sticky = !iszero(r)
    ten = UInt128(10)
    while digits > 1
        nextlo, remainder = divrem(first, ten)
        nextlo += UInt128(!iszero(remainder))
        nexthi = qhi ÷ ten
        nextlo <= nexthi || break
        first, qhi = nextlo, nexthi
        q, discarded = divrem(q, ten)
        round_up = (discarded > 5) | ((discarded == 5) & (sticky | isodd(q)))
        sticky |= !iszero(discarded)
        digits -= 1
    end
    text = string(clamp(q + UInt128(round_up), first, qhi))
    return rstrip(text, '0'), exponent + ncodeunits(text) - digits
end

# Given the exponent of a word's significand, the spacing below its
# magnitude is halved at an interior power of two. At the smallest
# normal word the subnormal spacing continues on both sides.
@inline function _ryu_lower_step(word::F, significand, power) where {F}
    at_binade = significand == (one(significand) << (precision(F) - 1))
    return power - 1 - Int(at_binade & (abs(word) > floatmin(F)))
end

function _ryu_digits(hi::F, lo::F) where {F<:IEEEFloat}
    # The general formatter handles subnormal heads, specials, the
    # overflow boundary and pairs whose exponent span exceeds this grid.
    floatmin(F) <= abs(hi) < floatmax(F) && abs(lo) < abs(hi) || return nothing
    negative = signbit(hi)
    h, l = abs(hi), ifelse(negative, -lo, lo)
    hs, hp, _ = Base.decompose(h)
    ls, lp, sign = Base.decompose(l)

    # Use a finer binary grid than either midpoint. The bit budget also
    # leaves room to scale remainders by ten and to carry into a new digit.
    scale = lp - 5
    shift = hp - scale
    1 <= -scale <= 120 && 5 <= shift <= 119 - precision(F) || return nothing
    head = UInt128(hs) << shift
    tail = UInt128(ls) << 5
    center = sign < 0 ? head - tail : head + tail

    below = UInt128(1) << (_ryu_lower_step(l, ls, lp) - scale)
    above = UInt128(1) << (lp - 1 - scale)
    if sign < 0
        below, above = above, below
    end
    headlo = head - (UInt128(1) << (_ryu_lower_step(h, hs, hp) - scale))
    headhi = head + (UInt128(1) << (shift - 1))
    # Require one grid unit of clearance from each binary midpoint. The
    # parser's minimum MPFR precision exceeds the admitted span, so neither
    # its decimal rounding nor the residual subtraction can cross a bound.
    lower = max(headlo, center - below) + UInt128(1)
    upper = min(headhi, center + above) - UInt128(1)
    lower <= upper || return nothing

    result = _ryu_coefficient(lower, center, upper, UInt128(1) << (-scale))
    result === nothing && return nothing
    digits, exponent = result
    return (; negative, digits, exponent)
end
