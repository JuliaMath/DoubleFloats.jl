"""
    besselj0(x)

Evaluate the Bessel function of the first kind at order 0 and a pair argument.

```jldoctest
julia> besselj0(Double64(0)) == Double64(1)
true
```
"""
SpecialFunctions.besselj0(x::Double64) = Double64Float128(besselj0, x)
"""
    besselj1(x)

Evaluate the Bessel function of the first kind at order 1 and a pair argument.

```jldoctest
julia> iszero(besselj1(Double64(0)))
true
```
"""
SpecialFunctions.besselj1(x::Double64) = Double64Float128(besselj1, x)
"""
    bessely0(x)

Evaluate the Bessel function of the second kind at order 0 and a pair argument.

```jldoctest
julia> bessely0(Double64(1)) > 0
true
```
"""
SpecialFunctions.bessely0(x::Double64) = Double64Float128(bessely0, x)
"""
    bessely1(x)

Evaluate the Bessel function of the second kind at order 1 and a pair argument.

```jldoctest
julia> bessely1(Double64(1)) < 0
true
```
"""
SpecialFunctions.bessely1(x::Double64) = Double64Float128(bessely1, x)
"""
    besselj(n, x)

Evaluate the Bessel function of the first kind at an integer order and a pair argument.

```jldoctest
julia> iszero(besselj(1, Double64(0)))
true
```
"""
SpecialFunctions.besselj(n::Integer, x::Double64) = Double64(besselj(n, Float128(x)))
"""
    bessely(n, x)

Evaluate the Bessel function of the second kind at an integer order and a pair argument.

```jldoctest
julia> bessely(1, Double64(1)) < 0
true
```
"""
SpecialFunctions.bessely(n::Integer, x::Double64) = Double64(bessely(n, Float128(x)))

# The narrower pairs take the same route through Float128.
for (D, widened) in ((Double32, Double32Float128), (Double16, Double16Float128))
    for f in (:besselj0, :besselj1, :bessely0, :bessely1)
        @eval SpecialFunctions.$f(x::$D) = $widened($f, x)
    end
    for f in (:besselj, :bessely)
        @eval SpecialFunctions.$f(n::Integer, x::$D) = $D($f(n, Float128(x)))
    end
end
