# The checked tuple kernels that the branch-free kernels of
# src/arith/kernels.jl are tested against. Nothing in the package calls
# them; they are kept here as the reference forms.
module ReferenceKernels

using DoubleFloats: two_sum, two_diff, two_prod, two_hilo_sum, zero_error_result
using Base: IEEEFloat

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

end # module
