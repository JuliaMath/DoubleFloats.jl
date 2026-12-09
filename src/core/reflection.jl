@static if isdefined(Base, :_precision_with_base_2)
    Base._precision_with_base_2(::Type{DoubleFloat{F}}) where {F<:IEEEFloat} = 2 * precision(F)
else
    Base._precision(::Type{DoubleFloat{F}}) where {F<:IEEEFloat} = 2 * precision(F)
end
Base.precision(::DoubleFloat{F}) where {F<:IEEEFloat} = 2 * precision(F)

"""
    floatmin_full(T[, mode])

Return the smallest positive power of two for which `T` has its full
pair precision. With `:gradual` underflow, the result is the word's
minimum normal value times `2^p`, where `p` is the word precision.
With `:flush`, the factor is `2^(2p)`.

```jldoctest
julia> Float64(DoubleFloats.floatmin_full(Double64)) == 0x1p-969
true
```
"""
floatmin_full(::Type{DoubleFloat{F}}, mode::Symbol = :gradual) where {F<:IEEEFloat} =
    DoubleFloat{F}(_full_floor(F, mode))

function _full_floor(::Type{F}, mode::Symbol) where {F<:IEEEFloat}
    p = precision(F)
    mode === :gradual && return ldexp(floatmin(F), p)
    mode === :flush && return ldexp(floatmin(F), 2p)
    throw(ArgumentError("unknown underflow mode $mode"))
end

@inline Base.signbit(a::DoubleFloat{T}) where {T} = signbit(HI(a))
@inline Base.sign(a::DoubleFloat{T}) where {T} = DoubleFloat{T}(sign(HI(a)))

# Preserve the sign of a zero low word. Compute the sign mask with
# integer arithmetic so DAZ cannot mistake a subnormal for zero.
@inline function _negate_low_word(x::T) where {T<:IEEEFloat}
    U = _uinttype(T)
    bits = reinterpret(U, x)
    sign = one(U) << (8 * sizeof(T) - 1)
    payload = bits << 1
    return reinterpret(T, bits ⊻ ((payload | -payload) & sign))
end

@inline function (Base.:(-))(a::DoubleFloat{T}) where {T<:IEEEFloat}
    lo = LO(a)
    return unsafe_double(T, -HI(a), isnan(lo) ? lo : _negate_low_word(lo))
end

@inline function Base.abs(a::DoubleFloat{T}) where {T<:IEEEFloat}
    U = _uinttype(T)
    hi, lo = reinterpret(U, HI(a)), reinterpret(U, LO(a))
    hmag, lmag = hi << 1, lo << 1
    infbits = reinterpret(U, T(Inf)) << 1
    sign = (hi & (one(U) << (8sizeof(T) - 1))) & ifelse(hmag <= infbits, typemax(U), zero(U))
    losign = sign & ifelse((lmag > zero(U)) & (lmag <= infbits), typemax(U), zero(U))
    return unsafe_double(T, reinterpret(T, hi ⊻ sign), reinterpret(T, lo ⊻ losign))
end

"""
    frexps(x::DoubleFloat)

Applies `Base.frexp` to both `hi` and `lo` parts, and returns a tuple of tuples.
See also `DoubleFloats.ldexps` for the inverse.
"""
function frexps(x::DoubleFloat{T}) where {T<:IEEEFloat}
    frhi, exphi = frexp(HI(x))
    frlo, explo = frexp(LO(x))
    return (frhi, exphi), (frlo, explo)
end

function ldexps(dhi::Tuple{T,I}, dlo::Tuple{T,I}) where {T<:IEEEFloat,I<:Integer}
    return DoubleFloat(ldexp(dhi[1], dhi[2]), ldexp(dlo[1], dlo[2]))
end

function ldexps(dhilo::Tuple{Tuple{T,I},Tuple{T,I}}) where {T<:IEEEFloat,I<:Integer}
    return ldexps(dhilo...)
end

# Base contract: exponent returns the Int e with 2^e <= |x| < 2^(e+1),
# and significand returns x / 2^e.  (These once returned per-word tuples,
# which broke any Base code that calls them -- e.g. sqrt(::Complex) via
# ssqs, which sank the Complex{Double32} Schur path.)
function Base.exponent(x::DoubleFloat{T}) where {T<:IEEEFloat}
    e = Base.exponent(HI(x))
    # a hi word exactly at a binade boundary with an opposing lo word puts
    # |x| just below 2^e
    if !iszero(LO(x)) && (signbit(LO(x)) != signbit(HI(x))) && abs(HI(x)) == ldexp(one(T), e)
        e -= 1
    end
    return e
end

function Base.significand(x::DoubleFloat{T}) where {T<:IEEEFloat}
    (_word_iszero(HI(x)) || !isfinite(x)) && return x
    return ldexp(x, -exponent(x))
end

ulp(x::T) where {T<:IEEEFloat} = significand(x) !== -one(T) ? eps(x) : eps(x)/2

posulp(x::T) where {T<:IEEEFloat} = significand(x) !== -one(T) ? eps(x) : eps(x)/2
negulp(x::T) where {T<:IEEEFloat} = significand(x) !== one(T) ? -eps(x) : -eps(x)/2

ulp(::Type{T}) where {T<:IEEEFloat} = ulp(one(T))
posulp(::Type{T}) where {T<:IEEEFloat} = ulp(one(T))
negulp(::Type{T}) where {T<:IEEEFloat} = ulp(one(T))

function Base.eps(x::DoubleFloat{T}) where {T<:IEEEFloat}
    return LO(x) !== zero(T) ? eps(LO(x)) : eps(posulp(HI(x)))
end

"""
    ulp(x)
    ulp(T)

Return the unit in the last place for the stored pair. A type argument uses the value one.

```jldoctest
julia> ulp(Double64) == Double64(ulp(one(Double64)))
true
```
"""
function ulp(x::DoubleFloat{T}) where {T<:IEEEFloat}
    return LO(x) !== zero(T) ? posulp(LO(x)) : posulp(posulp(HI(x)))
end

Base.eps(::Type{D}) where {T<:AbstractFloat,D<:DoubleFloat{T}} = D(eps(posulp(one(T))))
ulp(::Type{D}) where {T<:AbstractFloat,D<:DoubleFloat{T}} = D(ulp(one(D)))

@inline function _step_pair(hi::T, lo::T) where {T<:IEEEFloat}
    (iszero(lo) || hi + lo === hi) && return unsafe_double(T, hi, lo)
    return DoubleFloat{T}(hi, lo)
end

# The first normal binade and the subnormals have the same spacing.
# Half that spacing cannot be stored as a low word.
@inline _high_word_step_limit(::Type{T}) where {T<:IEEEFloat} =
    reinterpret(_uinttype(T), floatmin(T)) << 1

@inline function Base.nextfloat(x::DoubleFloat{T}) where {T<:IEEEFloat}
    if !isfinite(x)
        isnan(x) && return x
        signbit(x) ? -floatmax(DoubleFloat{T}) : x
    elseif !iszero(LO(x))
        DoubleFloat{T}(HI(x)) + nextfloat(LO(x))
    elseif _word_magnitude_bits(HI(x)) < _high_word_step_limit(T)
        DoubleFloat{T}(nextfloat(HI(x)))
    else
        _step_pair(HI(x), ulp(ulp(HI(x))))
    end
end

@inline function Base.prevfloat(x::DoubleFloat{T}) where {T<:IEEEFloat}
    if !isfinite(x)
        isnan(x) && return x
        signbit(x) ? x : floatmax(DoubleFloat{T})
    elseif !iszero(LO(x))
        DoubleFloat{T}(HI(x)) + prevfloat(LO(x))
    elseif _word_magnitude_bits(HI(x)) < _high_word_step_limit(T)
        DoubleFloat{T}(prevfloat(HI(x)))
    else
        _step_pair(HI(x), -ulp(ulp(HI(x))))
    end
end

Base.nextfloat(x::DoubleFloat, n::Integer) = _step_many(x, n, true)
Base.prevfloat(x::DoubleFloat, n::Integer) = _step_many(x, n, false)

@inline function _high_word_step_count(hi::T, remaining, forward) where {T<:IEEEFloat}
    bits = _word_magnitude_bits(hi)
    limit = _high_word_step_limit(T)
    bits <= limit || return Int64(0)
    rank = signbit(hi) ? -Int64(bits) : Int64(bits)
    # Jump to the edge of the uniform spacing interval. Base's word
    # stepping handles the sign at zero.
    available = forward ? Int64(limit) - rank : Int64(limit) + rank
    return Int64(min(remaining, available))
end

@inline function _step_low_word(hi, lo, n)
    w = nextfloat(lo, n)
    # A zero low word starts on the nominal pair grid. Leave that step
    # to the single-step method, as well as any change of high word.
    return !iszero(w) && signbit(w) == signbit(lo) && hi + w === hi ? w : lo
end

@inline _step_magnitude(n::Integer) = abs(n)
@inline _step_magnitude(n::Union{Int8,Int16,Int32,Int64,Int128}) = unsigned(abs(n))

function _step_many(x::DoubleFloat, n::Integer, forward::Bool)
    iszero(n) && return x
    forward = n > 0 ? forward : !forward
    step = forward ? nextfloat : prevfloat
    remaining = _step_magnitude(n)
    while remaining > 1
        if !isfinite(x)
            y = step(x)
            y === x && return x
            x = y
            remaining -= one(remaining)
            continue
        end
        hi, lo = HILO(x)
        if iszero(lo)
            count = _high_word_step_count(hi, remaining, forward)
            if count > 0
                x = typeof(x)(nextfloat(hi, forward ? count : -count))
                remaining -= oftype(remaining, count)
                continue
            end
        else
            count = Int(min(remaining, typemax(Int)))
            w = _step_low_word(hi, lo, forward ? count : -count)
            if w == lo
                # Jump to the last step that preserves this high word
                # and stays on the same side of a zero low word.
                left, right = 0, count - 1
                while left < right
                    mid = left + (right - left) ÷ 2 + 1
                    if _step_low_word(hi, lo, forward ? mid : -mid) == lo
                        right = mid - 1
                    else
                        left = mid
                    end
                end
                count = left
                w = _step_low_word(hi, lo, forward ? count : -count)
            end
            if count > 0
                x = unsafe_double(typeof(hi), hi, w)
                remaining -= oftype(remaining, count)
                continue
            end
        end
        x = step(x)
        remaining -= one(remaining)
    end
    return iszero(remaining) ? x : step(x)
end

@inline function intpart(x::Tuple{T,T}) where {T<:AbstractFloat}
    hi, lo = x
    ihi = modf(hi)[2]
    ilo = modf(lo)[2]
    return two_sum(ihi, ilo)
end

@inline function fracpart(x::Tuple{T,T}) where {T<:AbstractFloat}
    hi, lo = x
    fhi = modf(hi)[1]
    flo = modf(lo)[1]
    return two_sum(fhi, flo)
end

"""
    intpart(x)

Add the integer parts of the two words. Use `modf(x)` to split the full value.

```jldoctest
julia> intpart(Double64(2.5)) == Double64(2)
true
```
"""
function intpart(x::DoubleFloat{T}) where {T<:IEEEFloat}
    ihi, ilo = intpart(HILO(x))
    return unsafe_double(T, ihi, ilo)
end

"""
    fracpart(x)

Add the fractional parts of the two words. Use `modf(x)` to split the full value.

```jldoctest
julia> fracpart(Double64(2.5)) == Double64(0.5)
true
```
"""
function fracpart(x::DoubleFloat{T}) where {T<:IEEEFloat}
    fhi, flo = fracpart(HILO(x))
    return unsafe_double(T, fhi, flo)
end

"""
    modf(x::DoubleFloat)

The fractional and integer parts of `x`, as `Base.modf` defines them: both
carry the sign of `x`, the fraction is less than one in magnitude, and their
sum is `x` exactly.
"""
function Base.modf(x::DoubleFloat{T}) where {T<:IEEEFloat}
    hi, lo = HILO(x)
    isnan(hi) && return (x, x)
    signedzero = unsafe_double(T, copysign(zero(T), hi), zero(T))
    isinf(hi) && return (signedzero, x)
    fhi, ihi = modf(hi)
    if !iszero(fhi)
        # The fraction begins in the high word; the low word is all fraction
        # and smaller than the fraction of the high word.
        f = DoubleFloat{T}(fhi, lo)
        i = unsafe_double(T, ihi, zero(T))
    else
        flo, ilo = modf(lo)
        if !iszero(flo) && signbit(flo) != signbit(hi)
            # The high word is an integer and the low word pulls the value
            # just inside it: move one unit from the integer part.
            unit = copysign(one(T), hi)
            f = DoubleFloat{T}(unit, flo)
            i = DoubleFloat{T}(hi, ilo - unit)
        else
            f = unsafe_double(T, flo, zero(T))
            i = DoubleFloat{T}(hi, ilo)
        end
    end
    return (iszero(HI(f)) ? signedzero : f, iszero(HI(i)) ? signedzero : i)
end
