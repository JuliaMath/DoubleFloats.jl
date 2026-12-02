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

    df_one = one(DoubleFloat{T})
    df_halfpi = DoubleFloat{T}(pi)/2

    k = sqrt(abs(x - df_one))
    k = agm1(k)
    k = df_halfpi / k

    return k
end
