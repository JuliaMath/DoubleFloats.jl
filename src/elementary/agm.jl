"""
    agm(x, y)

Return the arithmetic–geometric mean of the arguments.

```jldoctest
julia> agm(Double64(2), Double64(2)) == Double64(2)
true
```
"""
function agm(x::T, y::T) where {T<:Real}
    signbit(x) != signbit(y) && throw(DomainError((x, y), "agm(x, y) is defined only for x and y of the same sign"))
    (iszero(x) || iszero(y)) && return zero(T)

    a, b = x, y
    d = abs(a - b)
    while true
        c = (a + b) * T(0.5)    # a Float64 literal would widen a narrower pair
        b = sqrt(a * b)
        a = c
        dnew = abs(a - b)
        # a NaN gap means an intermediate overflowed; propagate it
        isnan(dnew) && return a + b
        # quadratic convergence ends at the roundoff floor, where the gap
        # stops shrinking; a fixed tolerance taken from the initial operands
        # can lie below that floor and stall the loop forever
        (iszero(dnew) || dnew >= d) && break
        d = dnew
    end

    return a
end

"""
    agm1(x)

Return `agm(one(x), x)`.

```jldoctest
julia> agm1(Double64(1)) == Double64(1)
true
```
"""
agm1(x::T) where {T<:Real} = agm(one(T), x)
