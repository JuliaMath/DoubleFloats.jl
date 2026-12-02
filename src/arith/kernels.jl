# Double-word kernels on tuples `(hi, lo)`. Names give the operand kinds:
# `fp` a single word, `dd` a pair as a tuple.

# --- two words in, pair out ------------------------------------------------

@inline add_fpfp_dd(x::T, y::T) where {T<:IEEEFloat} = two_sum(x, y)
@inline sub_fpfp_dd(x::T, y::T) where {T<:IEEEFloat} = two_diff(x, y)
@inline mul_fpfp_dd(x::T, y::T) where {T<:IEEEFloat} = two_prod(x, y)
@inline dvi_fpfp_dd(x::T, y::T) where {T<:IEEEFloat} = two_dvi(x, y)

# --- word and pair in, pair out --------------------------------------------

@inline function add_fpdd_dd(x::T, y::Tuple{T,T}) where {T<:IEEEFloat}
    yhi, ylo = y
    yhi, ylo = two_sum(x, yhi, ylo)
    return yhi, ylo
end

@inline function sub_fpdd_dd(x::T, y::Tuple{T,T}) where {T<:IEEEFloat}
    yhi, ylo = y
    yhi, ylo = two_diff(x, yhi, ylo)
    return yhi, ylo
end

# --- pair in, pair out -----------------------------------------------------

# inv corrected to handle zero and nonfinite values
# (a zero low word does NOT mean the reciprocal is exact -- the correction
#  in unsafe_inv_dd_dd handles yₗₒ == 0 properly, so it must not be skipped)
@inline function inv_dd_dd(y::Tuple{T,T}) where {T<:IEEEFloat}
    yₕᵢ, yₗₒ = y
    tₕᵢ = inv(yₕᵢ)
    if !isfinite(tₕᵢ) || !isfinite(yₕᵢ) || !isfinite(yₗₒ)
        zero_error_result(tₕᵢ)
    else
        unsafe_inv_dd_dd(yₕᵢ, yₗₒ)
    end
end

# Reciprocal uses the correction in the first six lines of Algorithm 18
# of Joldeş, Muller, and Popescu (2017), with the numerator equal to one.
@inline function unsafe_inv_dd_dd(yₕᵢ::T, yₗₒ::T) where {T<:IEEEFloat}
    tₕᵢ = inv(yₕᵢ)
    rₕᵢ = fma(yₕᵢ, -tₕᵢ, one(T))
    rₗₒ = -(yₗₒ * tₕᵢ)
    eₕᵢ, eₗₒ = two_hilo_sum(rₕᵢ, rₗₒ)
    dₕᵢ, dₗₒ = mul_ddfp_dd((eₕᵢ, eₗₒ), tₕᵢ)
    zₕᵢ, zₗₒ = add_ddfp_dd((dₕᵢ, dₗₒ), tₕᵢ)
    return zₕᵢ, zₗₒ
end

# branch-free hot-path variant; bit-identical for finite results.
@inline function unsafe_inv_core(yₕᵢ::T, yₗₒ::T) where {T<:IEEEFloat}
    tₕᵢ = inv(yₕᵢ)
    rₕᵢ = fma(yₕᵢ, -tₕᵢ, one(T))
    rₗₒ = -(yₗₒ * tₕᵢ)
    eₕᵢ, eₗₒ = two_hilo_sum_(rₕᵢ, rₗₒ)
    dₕᵢ, dₗₒ = mul_pair_word_core((eₕᵢ, eₗₒ), tₕᵢ)
    zₕᵢ, zₗₒ = add_pair_word_core((dₕᵢ, dₗₒ), tₕᵢ)
    return zₕᵢ, zₗₒ
end

# branch-free hot-path variant; bit-identical for finite results.
@inline function square_core(x::Tuple{T,T}) where {T<:IEEEFloat}
    p00, e00 = two_prod_(x[1], x[1])
    e00 = fma(x[1], 2x[2], e00)
    p00, e00 = two_hilo_sum_(p00, e00)
    return p00, e00
end

# Called only after proving the high limb is positive and finite.
@inline function _sqrt_positive(x, root::F) where {F}
    ahi, alo = HILO(x)
    s = root(ahi)
    d = fma(-s, s, ahi)    # ahi=s*s+d,  same order of magnitude than alo, so we can add alo safely below:
    d += alo               #  ahi+alo = s*s+d = s*s*(1+d/(s*s))   ==> sqrt(ahi+alo) = s*sqrt(1+d/s2) approx= s*(1+d/(2s2)) = s + d/(2*s)
    d = d/(s+s)
    return s, d
end

@inline _sqrt_normalized(x, root::F) where {F} = two_hilo_sum_(_sqrt_positive(x, root)...)

# --- pair and word in, pair out --------------------------------------------

@inline function add_ddfp_dd(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    hi, lo = x
    hi, lo = two_sum(hi, y, lo)
    return hi, lo
end

@inline function sub_ddfp_dd(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    hi, lo = x
    hi, lo = two_sum(hi, lo, -y)
    return hi, lo
end

"""
    mul_ddfp_dd(x, y)

Multiply a pair by a word using Joldeş, Muller, and Popescu (2017),
Algorithm 9. Recover the high product and fuse its error with the low
product before Fast2Sum. Relative error is at most `2u²` for `p ≥ 3`,
normalized finite operands, round to nearest, a correctly rounded FMA,
and no intermediate overflow or underflow.
"""
@inline function mul_ddfp_dd(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    xhi, xlo = x
    hi, lo = two_prod(xhi, y)
    t = fma(xlo, y, lo)
    hi, lo = two_hilo_sum(hi, t)
    return hi, lo
end

# branch-free hot-path variants; bit-identical for finite results.
@inline function add_pair_word_core(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    hi, lo = x
    hi, lo = two_sum3_(hi, y, lo)
    return hi, lo
end

@inline function mul_pair_word_core(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    xhi, xlo = x
    hi, lo = two_prod_(xhi, y)
    t = fma(xlo, y, lo)
    hi, lo = two_hilo_sum_(hi, t)
    return hi, lo
end

"""
    dvi_ddfp_dd(x, y)

Sampled division of a normalized pair by a finite nonzero word. The
order of the residual additions differs from Algorithm 14 in Joldeş,
Muller, and Popescu (2017). The guarded caller handles range extremes.
"""
@inline function dvi_ddfp_dd(x::Tuple{T,T}, y::T) where {T<:IEEEFloat}
    xhi, xlo = x
    hi = xhi / y
    if !isfinite(hi)
        return zero_error_result(hi)
    end
    uh, ul = two_prod(hi, y)
    lo = ((((xhi - uh) - ul) + xlo))/y
    hi, lo = two_hilo_sum(hi, lo)
    return hi, lo
end

# --- two pairs in, pair out ------------------------------------------------

"""
    add_pair_core(x, y)

Joldeş, Muller, and Popescu (2017), Algorithm 6. Sum the heads and tails
exactly, then add the two corrections in sequence with Fast2Sum. The
relative bound is `3u² + 13u³` for `p ≥ 6`, normalized finite operands,
rounding to nearest, and no intermediate overflow or underflow.
"""
@inline function add_pair_core(x::Tuple{T,T}, y::Tuple{T,T}) where {T<:IEEEFloat}
    xhi, xlo = x
    yhi, ylo = y
    hi, lo = two_sum_(xhi, yhi)
    thi, tlo = two_sum_(xlo, ylo)
    c = lo + thi
    hi, lo = two_hilo_sum_(hi, c)
    c = tlo + lo
    hi, lo = two_hilo_sum_(hi, c)
    return hi, lo
end

"""
    sub_pair_core(x, y)

Algorithm 6 applied to `x` and the exactly negated second pair. The
error-free subtractions supply the same exact sums and residuals, so the
preconditions and relative bound of [`add_pair_core`](@ref) apply.
"""
@inline function sub_pair_core(x::Tuple{T,T}, y::Tuple{T,T}) where {T<:IEEEFloat}
    xhi, xlo = x
    yhi, ylo = y
    hi, lo = two_diff_(xhi, yhi)
    thi, tlo = two_diff_(xlo, ylo)
    c = lo + thi
    hi, lo = two_hilo_sum_(hi, c)
    c = tlo + lo
    hi, lo = two_hilo_sum_(hi, c)
    return hi, lo
end

"""
    mul_pair_core(x, y)

Joldeş, Muller, and Popescu (2017), Algorithm 11. Form the exact high
product, round the first cross product, fuse the second cross product
with it, add the two corrections, and normalize with Fast2Sum.

Muller and Rideau (2022), Theorem 2.7, bounds this schedule by `5u²`
for `p ≥ 5`, normalized operands, rounding to nearest, correctly rounded
FMA, and no intermediate overflow or underflow. The low-low product
belongs to the distinct Algorithm 12.
"""
@inline function mul_pair_core(x::Tuple{T,T}, y::Tuple{T,T}) where {T<:IEEEFloat}
    xhi, xlo = x
    yhi, ylo = y
    hi, lo = two_prod_(xhi, yhi)
    return two_hilo_sum_(hi, lo + fma(xlo, yhi, xhi * ylo))
end

"""
    div_pair_core(x, y)

Sampled quotient correction. With a finite nonzero divisor, divide the
heads, correct the residual of the head product, fuse the divisor tail
into the residual, divide the correction, and normalize. Algorithm 17
of Joldeş, Muller, and Popescu (2017) instead forms a double-word
approximation to the quotient head times the full divisor first.
The measured bound and range are in `docs/reports/arithmetic.md`.
"""
@inline function div_pair_core(x::Tuple{T,T}, y::Tuple{T,T}) where {T<:IEEEFloat}
    xhi, xlo = x
    yhi, ylo = y
    q = xhi / yhi
    p, e = two_prod_(q, yhi)
    residual = ((xhi - p) - e) + xlo
    return two_hilo_sum_(q, fma(-q, ylo, residual) / yhi)
end
