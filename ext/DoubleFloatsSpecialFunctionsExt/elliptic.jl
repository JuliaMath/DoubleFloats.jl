"""
    ellipk(m)

Return the complete elliptic integral of the first kind for a pair parameter in `[0, 1]`.

```jldoctest
julia> Float64(ellipk(Double64(0))) ≈ pi / 2
true
```
"""
function SpecialFunctions.ellipk(x::DoubleFloat{T}) where {T<:IEEEFloat}
    !(-0.0 <= x <= 1.0) && throw(DomainError(x, "ellipk(x) is defined only for 0 <= x <= 1"))
    isone(x) && return DoubleFloat{T}(Inf)
    return DoubleFloat{T}(_ellipk(Double64(x)))
end

# The square root, the mean, and the quotient each lose part of a unit, so
# a narrower pair is evaluated in Double64 and rounded once: 0.2 unit
# against 3.0 for Double32 in its own arithmetic.
function _ellipk(x::Double64)
    k = sqrt(abs(x - 1.0))
    k = agm1(k)
    return Double64(pi) / 2 / k
end
