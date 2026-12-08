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

@inline function _exact_divrem(x::Double64, y::Double64, divide::D = divrem) where {D}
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
        q, r = divide(a, b)
        return q, r, b, scale
    end
    return _wide_divrem(x, y)
end

@inline function _small_uint_divrem(a::UInt128, b::UInt128)
    # Shifting the dividend tests a < 4b without overflowing.
    (a >> 2) < b || return divrem(a, b)
    twice = (a >> 1) >= b
    r = a - ifelse(twice, b << 1, zero(UInt128))
    once = r >= b
    return UInt128(2 * twice + once), r - ifelse(once, b, zero(UInt128))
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

"""
    divrem(x::DoubleFloat, y::DoubleFloat)

Return the integer quotient and the remainder formed from the exact values
of both pairs. Each result rounds to a pair, and a nonzero remainder has
magnitude strictly below that of the divisor. The Float64-word fallback
allocates BigInts; the Float32- and Float16-word kernels use fixed storage.
"""
Base.divrem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} = _quotrem(x, y, RoundToZero)
Base.divrem(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:IEEEFloat} = _quotrem(x, y, mode)
Base.divrem(x::DoubleFloat, y::DoubleFloat, mode::_DivremModes) = divrem(promote(x, y)..., mode)
Base.divrem(x::DoubleFloat, y::IEEEFloat, mode::_DivremModes) = divrem(promote(x, y)..., mode)
Base.divrem(x::IEEEFloat, y::DoubleFloat, mode::_DivremModes) = divrem(promote(x, y)..., mode)
Base.div(x::DoubleFloat{F}, y::DoubleFloat{F}, mode::_DivremModes) where {F<:IEEEFloat} = first(_quotrem(x, y, mode))
Base.rem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} = last(_quotrem(x, y, RoundToZero))
Base.mod(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat} = last(_quotrem(x, y, RoundDown))

@inline function Base.div(x::Double64, y::Double64, ::typeof(RoundToZero))
    a, b = abs(HI(x)), abs(HI(y))
    if floatmin(Float64) <= a < Inf && floatmin(Float64) <= b < Inf
        estimate = a / b
        if estimate < 0x1p32
            q = trunc(estimate)
            fraction = estimate - q
            # The two low words and the rounded division perturb the
            # estimate by less than eight unit roundoffs. Accept only an
            # interval contained in one quotient bin.
            margin = 0x1p-50 * estimate
            if (estimate < 0.5) | (margin < fraction < 1 - margin)
                return Double64(copysign(q, signbit(x) != signbit(y) ? -1.0 : 1.0))
            end
        end
    end
    return _double64_quotient(x, y)
end

@noinline function _double64_quotient(x::Double64, y::Double64)
    xh, yh = HI(x), HI(y)
    if !isfinite(xh) || !isfinite(yh) || iszero(xh) || iszero(yh)
        return first(_quotrem(x, y, RoundToZero))
    end
    q, _, _, _ = _exact_divrem(x, y, _small_uint_divrem)
    return _divrem_pack(Float64, q, 0, signbit(xh) != signbit(yh))
end

# The caller establishes ah/2 <= bh <= ah, so the high difference is exact.
@inline function _exact_remainder_difference(ah, al, bh, bl, negative)
    high = ah - bh
    low, error = two_sum(al, -bl)
    iszero(error) || return nothing
    h, l = two_sum(high, low)
    return unsafe_double(Float64, negative ? -h : h, iszero(l) ? 0.0 : (negative ? -l : l))
end

@noinline function _double64_remainder(x::Double64, y::Double64, negative, complement)
    _, r, divisor, scale = _exact_divrem(x, y, _small_uint_divrem)
    if complement && !_divrem_zero(r)
        r = _divrem_sub(divisor, r)
    end
    return _bounded_remainder(_divrem_pack(Float64, r, scale, negative), y)
end

@inline function _double64_remainder(x::Double64, y::Double64, mode::_DivremModes)
    xh, xl = HILO(x)
    yh, yl = HILO(y)
    a, b = abs(xh), abs(yh)
    # Allow exact doubling and subtraction within the guarded range.
    if !(0x1p-500 <= a <= 0x1p500 && 0x1p-500 <= b <= 0x1p500)
        return last(_quotrem(x, y, mode))
    end

    xnegative, ynegative = signbit(xh), signbit(yh)
    negative = mode === RoundDown ? ynegative : xnegative
    complement = mode === RoundDown && xnegative != ynegative
    al, bl = xnegative ? -xl : xl, ynegative ? -yl : yl
    below = _less_words(a, al, b, bl)
    if below && !complement && !_is_binary64_subnormal(xl)
        return unsafe_double(Float64, xh, _word_iszero(xl) ? 0.0 : xl)
    end

    if a <= 2b && !Base.get_zero_subnormals()
        if below
            if complement && b <= 2a
                remainder = _exact_remainder_difference(b, bl, a, al, negative)
                remainder === nothing || return remainder
            end
        elseif _less_words(a, al, 2b, 2bl)
            # The truncated quotient has magnitude one. For opposite
            # signs, mod uses 2y-x unless the division is exact.
            if !complement
                remainder = _exact_remainder_difference(a, al, b, bl, negative)
                remainder === nothing || return remainder
            elseif _less_words(b, bl, a, al)
                remainder = _exact_remainder_difference(2b, 2bl, a, al, negative)
                remainder === nothing || return remainder
            end
        end
    end
    return _double64_remainder(x, y, negative, complement)
end

@inline Base.rem(x::Double64, y::Double64) = _double64_remainder(x, y, RoundToZero)
@inline Base.mod(x::Double64, y::Double64) = _double64_remainder(x, y, RoundDown)

@inline function Base.divrem(x::GPUDouble32, y::GPUDouble32, mode::_DivremModes = RoundToZero)
    q, r = _quotrem(Double32(x), Double32(y), mode)
    return GPUDouble32(q), GPUDouble32(r)
end
@inline Base.div(x::GPUDouble32, y::GPUDouble32, mode::_DivremModes) = first(divrem(x, y, mode))
@inline Base.rem(x::GPUDouble32, y::GPUDouble32) = last(divrem(x, y, RoundToZero))
@inline Base.mod(x::GPUDouble32, y::GPUDouble32) = last(divrem(x, y, RoundDown))
@inline Base.fldmod(x::GPUDouble32, y::GPUDouble32) = divrem(x, y, RoundDown)
