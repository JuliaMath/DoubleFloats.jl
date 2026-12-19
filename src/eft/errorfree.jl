@inline _uinttype(::Type{Float16}) = UInt16
@inline _uinttype(::Type{Float32}) = UInt32
@inline _uinttype(::Type{Float64}) = UInt64

@inline _word_magnitude_bits(x::T) where {T<:IEEEFloat} = (reinterpret(_uinttype(T), x) << 1) >> 1

# LLVM can fold an inlined bitwise zero test into a floating-point
# comparison, which treats a subnormal operand as zero in flush mode.
@noinline _zero_magnitude_bits(bits::Unsigned) = iszero(bits << 1)
@inline _word_iszero(x::T) where {T<:IEEEFloat} = _zero_magnitude_bits(reinterpret(_uinttype(T), x))

@noinline zero_error_result(x::T) where {T<:AbstractFloat} = (x, zero(T))

"""
    two_sum(a, b)
Computes `hi = fl(a+b)` and `lo = err(a+b)`.
"""
@inline function two_sum(a::T, b::T) where {T<:IEEEFloat}
    s = a + b                       # rounded sum

    # --- Corner case: any non-finite input or an overflowed result ----------
    # The TwoSum error formula below subtracts quantities that become ±Inf
    # when `s` is non-finite, producing a spurious NaN (Inf - Inf). Detect
    # this and short-circuit. We branch only on the (rare) non-finite path so
    # the hot path stays branch-light and the common case is unaffected.
    if !isfinite(s)
        # Genuine overflow of a finite+finite sum. The rounding error is
        # not representable as a finite float, but NaN would wrongly
        # suggest the inputs were invalid. Report the unrepresentable
        # error as exactly 0 so callers compensating with s+e still see
        # the (saturated) ±Inf rather than NaN.
        # or
        # An input was already Inf/NaN: let `s` carry IEEE semantics
        # (incl. legitimate NaN from Inf + (-Inf)) and give a 0 error,
        # since the "error of infinity" is undefined, not NaN-worthy.
        return zero_error_result(s)
    end
    # --- Knuth TwoSum, exact when `s` is finite -----------------------------
    # bb is b reconstructed as (s - a); the part of b actually absorbed.
    bb = s - a
    # (a - (s - bb)) recovers the part of a lost in rounding, and
    # (b - bb) recovers the part of b lost. Their sum is the exact error.
    # All five subtractions here are exact under IEEE-754 (Sterbenz / Knuth),
    # including in the subnormal range, so e is exact with no extra rounding.
    e = (a - (s - bb)) + (b - bb)
    # With |b| within a rounding of floatmax, bb can round to infinity
    # though s is finite, and e is then NaN. In that case |b| >= |a|, so
    # the ordered form is exact and none of its intermediates overflows.
    isfinite(e) || return (s, a - (s - b))
    return (s, e)
end

# Promote mixed float types to a common type so the EFT guarantees still hold.
two_sum(a::AbstractFloat, b::AbstractFloat) = two_sum(promote(a, b)...)

# Convenience for non-float reals: promote to Float64.
two_sum(a::Real, b::Real) = two_sum(float(promote(a, b))...)

"""
    three_sum(a, b, c)

Computes `hi = fl(a+b+c)` and `md = err(a+b+c), lo = err(md)`.
"""
function three_sum(a::T, b::T, c::T) where {T<:IEEEFloat}
    t0, t1 = two_sum(a, b)
    hi, t2 = two_sum(t0, c)
    md, lo = two_sum(t2, t1)
    hi, md = two_hilo_sum(hi, md)
    return hi, md, lo
end

"""
    four_sum(a, b, c, d)
    
Computes `hi = fl(a+b+c+d)` and `hm = err(a+b+c+d), ml = err(hm), lo = err(ml)`.
"""
function four_sum(a::T, b::T, c::T, d::T) where {T<:IEEEFloat}
    t0, t1 = two_sum(a, b)
    t2, t3 = two_sum(c, d)
    hi, t4 = two_sum(t0, t2)
    t5, lo = two_sum(t1, t3)
    hm, ml = two_sum(t4, t5)
    ml, lo = two_hilo_sum(ml, lo)
    hm, ml = two_hilo_sum(hm, ml)
    hi, hm = two_hilo_sum(hi, hm)
    return hi, hm, ml, lo
end

"""
    two_sum(a, b, c)

Computes `hi = fl(a+b+c)` and `lo = err(a+b+c)`.
"""
function two_sum(a::T, b::T, c::T) where {T<:IEEEFloat}
    t0, t1 = two_sum(a, b)
    hi, t2 = two_sum(t0, c)
    lo = t2 + t1
    hi, lo = two_hilo_sum(hi, lo)
    return hi, lo
end

"""
    two_sum(a, b, c, d)

Computes `hi = fl(a+b+c+d)` and `lo = err(a+b+c+d)`.
"""
function two_sum(a::T, b::T, c::T, d::T) where {T<:IEEEFloat}
    t0, t1 = two_sum(a, b)
    t0, t2 = two_sum(t0, c)
    a, t3 = two_sum(t0, d)
    t0 = t1 + t2
    b = t0 + t3
    return a, b
end

function three_sum(a::T, b::T, c::T, d::T) where {T<:IEEEFloat}
    t0, t1 = two_sum(a, b)
    t0, t2 = two_sum(t0, c)
    hi, t3 = two_sum(t0, d)
    t0, t1 = two_sum(t1, t2)
    hm, t2 = two_sum(t0, t3) # here, t0 >= t3
    ml = t1 + t2
    return hi, hm, ml
end

"""
    two_diff(a, b)

Computes `hi = fl(a-b)` and `lo = err(a-b)`.
"""
@inline function two_diff(a::T, b::T) where {T<:IEEEFloat}
    hi = a - b
    if !isfinite(hi)
        return zero_error_result(hi)
    end
    a1 = hi + b
    b1 = hi - a1
    lo = (a - a1) - (b + b1)
    # As in two_sum: a1 can round to infinity when |a| is within a rounding
    # of floatmax. Then |a| >= |b| and the ordered form is exact.
    isfinite(lo) || return (hi, -(b + (hi - a)))
    return hi, lo
end

"""
    two_diff(a, b, c)

Computes `hi = fl(a-b-c)` and `lo = err(a-b-c)`.
"""
function two_diff(a::T, b::T, c::T) where {T<:IEEEFloat}
    s, t = two_diff(-b, c)
    x, u = two_sum(a, s)
    y = u + t
    x, y = two_sum(x, y)
    return x, y
end

"""
    two_hilo_sum(a, b) -> (s, e)

The sum `s = fl(a + b)` and its rounding error `e`, so that `a + b == s + e`
exactly, by Dekker's three operations in place of the six of `two_sum`.

The caller ensures `abs(a) >= abs(b)`, or that one of them is zero. The
ordering is not tested: without it `e` is wrong and nothing reports it.
With it, `s - a` is exact, in the subnormal range too.

A sum that is not finite (an overflow, an infinite operand, a NaN) is
returned with `e == 0`: the error of such a sum is not a number the caller
can compensate with, and a NaN there would suggest invalid operands.
"""
@inline function two_hilo_sum(a::T, b::T) where {T<:IEEEFloat}
    s = a + b
    if !isfinite(s)
        return zero_error_result(s)
    end
    e = b - (s - a)
    return s, e
end

function two_hilo_sum(a::T, b::T) where {T<:AbstractFloat}
    s = a + b
    isfinite(s) || return (s, zero(T))
    return (s, b - (s - a))
end

# Mixed float types: promote so the EFT exactness guarantees still hold
# in the common type (mixing precisions would break the Sterbenz lemma).
two_hilo_sum(a::AbstractFloat, b::AbstractFloat) = two_hilo_sum(promote(a, b)...)

# Non-float reals: promote to Float64.
two_hilo_sum(a::Real, b::Real) = two_hilo_sum(float(promote(a, b))...)

"""
    three_hilo_sum(a, b, c)
    
*unchecked* requirement `|a| ≥ |b| ≥ |c|`
Computes `s = fl(a+b+c)` and `e1 = err(a+b+c), e2 = err(e1)`.
"""
function three_hilo_sum(a::T, b::T, c::T) where {T<:IEEEFloat}
    s, t = two_hilo_sum(b, c)
    x, u = two_hilo_sum(a, s)
    y, z = two_hilo_sum(u, t)
    x, y = two_hilo_sum(x, y)
    return x, y, z
end

"""
    two_hilo_sum(a, b, c)
    
*unchecked* requirement `|a| ≥ |b| ≥ |c|`
Computes `s = fl(a+b+c)` and `e1 = err(a+b+c)`.
"""
function two_hilo_sum(a::T, b::T, c::T) where {T<:IEEEFloat}
    s, t = two_hilo_sum(b, c)
    x, u = two_hilo_sum(a, s)
    y = u + t
    x, y = two_hilo_sum(x, y)
    return x, y
end

"""
    four_hilo_sum(a, b, c, d)
    
*unchecked* requirement `|a| ≥ |b| ≥ |c| ≥ |d|`
Computes `s = fl(a+b+c+d)` and `e1 = err(a+b+c+d), e2 = err(e1), e3 = err(e2)`.
"""
function four_hilo_sum(a::T, b::T, c::T, d::T) where {T<:IEEEFloat}
    t0, t1 = two_hilo_sum(a, b)
    t0, t2 = two_hilo_sum(t0, c)
    hi, t3 = two_hilo_sum(t0, d)
    t0, t1 = two_hilo_sum(t1, t2)
    hm, t2 = two_hilo_sum(t0, t3) # here, t0 >= t3
    ml, lo = two_hilo_sum(t1, t2)
    return hi, hm, ml, lo
end

"""
    three_hilo_sum(a, b, c, d)
    
*unchecked* requirement `|a| ≥ |b| ≥ |c| ≥ |d|`
Computes `s = fl(a+b+c+d)` and `e1 = err(a+b+c+d), e2 = err(e1)`.
"""
function three_hilo_sum(a::T, b::T, c::T, d::T) where {T<:IEEEFloat}
    t0, t1 = two_hilo_sum(a, b)
    t0, t2 = two_hilo_sum(t0, c)
    hi, t3 = two_hilo_sum(t0, d)
    t0, t1 = two_hilo_sum(t1, t2)
    md, t2 = two_hilo_sum(t0, t3) # here, t0 >= t3
    lo = t1 + t2
    return hi, md, lo
end

"""
    two_hilo_sum(a, b, c, d)
    
*unchecked* requirement `|a| ≥ |b| ≥ |c| ≥ |d|`
Computes `s = fl(a+b+c+d)` and `e1 = err(a+b+c+d)`.
"""
function two_hilo_sum(a::T, b::T, c::T, d::T) where {T<:IEEEFloat}
    t0, t1 = two_hilo_sum(a, b)
    t0, t2 = two_hilo_sum(t0, c)
    hi, t3 = two_hilo_sum(t0, d)
    t0 = t1 + t2
    lo = t0 + t3
    return hi, lo
end

@inline function two_prod(a::T, b::T) where {T<:IEEEFloat}
    s = a * b
    if !isfinite(s)
        return zero_error_result(s)
    end
    t = fma(a, b, -s)
    return s, t
end

# ---------------------------------------------------------------------------
# Error-free transformations without tests: the cores.
#
# Each returns two words whose sum is the exact result, and contains no
# branch and no test for a result that is not finite. Each is exact inside
# the range its docstring states and makes no promise outside it; the
# functions that call them are responsible for the range. They are what the
# arithmetic kernels are built from, and what runs on a device.
#
# Two ranges are stated for each, because a device may replace a subnormal
# number by zero ("flushing"). With `p = precision(F)`:
#
#   gradual underflow   the subnormal numbers exist
#   flushing            they do not; the least magnitude is `floatmin(F)`
# ---------------------------------------------------------------------------

"""
    two_sum_(a, b) -> (s, e)

`s = RN(a + b)` and `e` with `a + b == s + e` exactly, for operands in any
order of magnitude (Knuth). Six operations.

Exact when no intermediate overflows. `s - a` is among the intermediates,
so a finite `s` near `floatmax` does not suffice: use [`two_sum_ord_`](@ref)
there. On a flushing device, exact when each operand is zero or at least
`floatmin(F) * 2^(p-1)` in magnitude, so that `e` cannot be subnormal.
"""
@inline function two_sum_(a::T, b::T) where {T<:IEEEFloat}
    s = a + b
    bb = s - a
    e = (a - (s - bb)) + (b - bb)
    return s, e
end

"""
    two_sum_ord_(a, b) -> (s, e)

As [`two_sum_`](@ref), with the operands ordered by magnitude first. No
intermediate exceeds the larger of `|s|` and the smaller operand, so the
result is exact whenever `s` is finite, the top of the range included.
Three operations and two selections.

On a flushing device the condition on the operands is that of `two_sum_`.
"""
@inline function two_sum_ord_(a::T, b::T) where {T<:IEEEFloat}
    swap = abs(b) > abs(a)
    big = ifelse(swap, b, a)
    small = ifelse(swap, a, b)
    s = big + small
    return s, small - (s - big)
end

"""
    two_diff_(a, b) -> (s, e)

`s = RN(a - b)` and `e` with `a - b == s + e` exactly. The ranges are
those of [`two_sum_`](@ref).
"""
@inline function two_diff_(a::T, b::T) where {T<:IEEEFloat}
    hi = a - b
    a1 = hi + b
    b1 = hi - a1
    lo = (a - a1) - (b + b1)
    return hi, lo
end

"""
    two_hilo_sum_(a, b) -> (s, e)

`s = RN(a + b)` and `e` with `a + b == s + e` exactly, **given**
`|a| >= |b|` or `a == 0` (Dekker). Three operations. The condition is
not checked.

Exact when `s` is finite. On a flushing device the condition on the
operands is that of [`two_sum_`](@ref).
"""
@inline function two_hilo_sum_(a::T, b::T) where {T<:IEEEFloat}
    s = a + b
    e = b - (s - a)
    return s, e
end

"""
    two_prod_(a, b) -> (p, e)

`p = RN(a * b)` and `e` with `a * b == p + e` exactly, by one fused
multiply-add.

Exact when `p` is finite and `e` is representable: with gradual underflow
when `|a * b| >= floatmin(F) * 2^(p+1)`, and on a flushing device when
`|a * b| >= floatmin(F) * 2^(2p)`. Below those the low bits of the product
are lost, to the least subnormal number in the first case and to
`floatmin(F)` in the second.
"""
@inline function two_prod_(a::T, b::T) where {T<:IEEEFloat}
    s = a * b
    t = fma(a, b, -s)
    return s, t
end

@inline function two_sum3_(a::T, b::T, c::T) where {T<:IEEEFloat}
    t0, t1 = two_sum_(a, b)
    hi, t2 = two_sum_(t0, c)
    lo = t2 + t1
    hi, lo = two_hilo_sum_(hi, lo)
    return hi, lo
end

# branch-free form of the three-term `two_diff`: `a - b - c`.
@inline function two_diff3_(a::T, b::T, c::T) where {T<:IEEEFloat}
    s, t = two_diff_(-b, c)
    x, u = two_sum_(a, s)
    return two_sum_(x, u + t)
end

