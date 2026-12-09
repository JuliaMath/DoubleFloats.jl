# Float32 values occupy 277 bits on the least-subnormal lattice. One extra
# bit covers quotient rounding. Two UInt32 words suffice for Float16.
@inline _divrem_width(::Type{Float32}) = Val(9)
@inline _divrem_width(::Type{Float16}) = Val(2)
@inline _limb_zero(::Val{N}) where {N} = ntuple(_ -> UInt32(0), Val(N))
@inline _limb_zero(a::NTuple{N,UInt32}) where {N} = _limb_zero(Val(N))

# Little-endian limbs, with a significand of at most one limb.
@inline function _limb_significand(m::UInt32, shift::Int, ::Val{N}) where {N}
    word, offset = divrem(shift, 32)
    return ntuple(Val(N)) do i
        i == word + 1 && return m << offset
        i == word + 2 && return m >> (32 - offset)
        return UInt32(0)
    end
end

@inline function _word_lattice(x::F, width) where {F}
    bits = UInt32(reinterpret(_uinttype(F), x))
    fraction_bits = precision(F) - 1
    fraction_mask = (UInt32(1) << fraction_bits) - UInt32(1)
    exponent_mask = (UInt32(1) << (8sizeof(F) - precision(F))) - UInt32(1)
    biased = Int((bits >> fraction_bits) & exponent_mask)
    significand = (bits & fraction_mask) | (iszero(biased) ? UInt32(0) : fraction_mask + UInt32(1))
    return _limb_significand(significand, max(0, biased - 1), width)
end

@inline function _limb_cmp(a::NTuple{N,UInt32}, b::NTuple{N,UInt32}) where {N}
    @inbounds for i in N:-1:1
        a[i] != b[i] && return a[i] < b[i] ? -1 : 1
    end
    return 0
end

@inline function _limb_sub(a::NTuple{N,UInt32}, b::NTuple{N,UInt32}) where {N}
    result = _limb_zero(a)
    borrow = UInt32(0)
    @inbounds for i in 1:N
        difference = a[i] - b[i]
        result = Base.setindex(result, difference - borrow, i)
        borrow = UInt32(a[i] < b[i] || difference < borrow)
    end
    return result
end

@inline function _limb_add(a::NTuple{N,UInt32}, b::NTuple{N,UInt32}) where {N}
    result = _limb_zero(a)
    carry = UInt32(0)
    @inbounds for i in 1:N
        sum = a[i] + b[i]
        digit = sum + carry
        result = Base.setindex(result, digit, i)
        carry = UInt32(sum < a[i] || digit < sum)
    end
    return result
end

@inline function _pair_lattice(h::F, l::F, width) where {F}
    a = _word_lattice(h, width)
    iszero(l) && return a
    b = _word_lattice(l, width)
    return signbit(h) == signbit(l) ? _limb_add(a, b) : _limb_sub(a, b)
end

@inline function _limb_bitlength(a::NTuple{N,UInt32}) where {N}
    @inbounds for i in N:-1:1
        iszero(a[i]) || return 32i - leading_zeros(a[i])
    end
    return 0
end

@inline function _limb_shl(a::NTuple{N,UInt32}, shift::Int) where {N}
    word, offset = divrem(shift, 32)
    return ntuple(Val(N)) do i
        j = i - word
        1 <= j <= N || return UInt32(0)
        hi = @inbounds a[j] << offset
        lo = j == 1 ? UInt32(0) : @inbounds a[j - 1] >> (32 - offset)
        return hi | lo
    end
end

@inline function _limb_shr1(a::NTuple{N,UInt32}) where {N}
    return ntuple(Val(N)) do i
        next = i == N ? UInt32(0) : @inbounds a[i + 1]
        return (@inbounds a[i] >> 1) | (next << 31)
    end
end

@inline function _limb_divrem(a::NTuple{N,UInt32}, b::NTuple{N,UInt32}) where {N}
    shift = _limb_bitlength(a) - _limb_bitlength(b)
    quotient = _limb_zero(a)
    shift < 0 && return quotient, a
    divisor = _limb_shl(b, shift)
    @inbounds for bit in shift:-1:0
        if _limb_cmp(a, divisor) >= 0
            a = _limb_sub(a, divisor)
            word, offset = divrem(bit, 32)
            quotient = Base.setindex(quotient, quotient[word + 1] | (UInt32(1) << offset), word + 1)
        end
        divisor = _limb_shr1(divisor)
    end
    return quotient, a
end

@inline function _limb_lowword(a::NTuple{N,UInt32}, shift::Int) where {N}
    word, offset = divrem(shift, 32)
    word >= N && return UInt32(0)
    low = @inbounds a[word + 1] >> offset
    high = word + 1 == N ? UInt32(0) : @inbounds a[word + 2] << (32 - offset)
    return low | high
end

@inline function _limb_sticky(a::NTuple{N,UInt32}, below::Int) where {N}
    word, offset = divrem(below, 32)
    @inbounds for i in 1:word
        iszero(a[i]) || return true
    end
    mask = (UInt32(1) << offset) - UInt32(1)
    return word < N && !iszero(@inbounds(a[word + 1]) & mask)
end

# Round the integer times 2^scale to a word. Return its significand and
# shift as well, so the residual can be recovered without floating arithmetic.
@inline function _round_lattice(::Type{F}, a, scale::Int) where {F}
    shift = max(0, _limb_bitlength(a) - precision(F))
    m = _limb_lowword(a, shift)
    if shift > 0
        half = !iszero(_limb_lowword(a, shift - 1) & UInt32(1))
        m += UInt32(half && (isodd(m) || _limb_sticky(a, shift - 1)))
    end
    return ldexp(F(m), scale + shift), m, shift
end

@inline function _pack_lattice(::Type{F}, a::NTuple{N,UInt32}, scale::Int, negative::Bool) where {F,N}
    hi, m, shift = _round_lattice(F, a, scale)
    sign = negative ? -one(F) : one(F)
    !isfinite(hi) && return unsafe_double(F, copysign(hi, sign), zero(F))
    rounded = _limb_significand(m, shift, Val(N))
    overshot = _limb_cmp(a, rounded) < 0
    residual = overshot ? _limb_sub(rounded, a) : _limb_sub(a, rounded)
    lo, _, _ = _round_lattice(F, residual, scale)
    return _nearest_pair(F, copysign(hi, sign), overshot == negative ? lo : -lo)
end

@inline _divrem_zero(a::NTuple{N,UInt32}) where {N} = iszero(_limb_bitlength(a))
@inline _divrem_inc(a::NTuple{N,UInt32}) where {N} = _limb_add(a, _limb_significand(UInt32(1), 0, Val(N)))
@inline _divrem_sub(a::NTuple{N,UInt32}, b::NTuple{N,UInt32}) where {N} = _limb_sub(a, b)
@inline _divrem_pack(::Type{F}, a::NTuple{N,UInt32}, scale, neg) where {F,N} = _pack_lattice(F, a, scale, neg)

@inline function _exact_divrem(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:Union{Float16,Float32}}
    width = _divrem_width(F)
    a = _pair_lattice(x.hi, x.lo, width)
    b = _pair_lattice(y.hi, y.lo, width)
    q, r = _limb_divrem(a, b)
    return q, r, b, exponent(floatmin(F)) - precision(F) + 1
end
