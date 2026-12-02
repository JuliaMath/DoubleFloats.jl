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

SpecialFunctions.besselj0(x::Double32) = Double32Float128(besselj0, x)
SpecialFunctions.besselj1(x::Double32) = Double32Float128(besselj1, x)
SpecialFunctions.bessely0(x::Double32) = Double32Float128(bessely0, x)
SpecialFunctions.bessely1(x::Double32) = Double32Float128(bessely1, x)
SpecialFunctions.besselj(n::Integer, x::Double32) = Double32(besselj(n, Float128(x)))
SpecialFunctions.bessely(n::Integer, x::Double32) = Double32(bessely(n, Float128(x)))

SpecialFunctions.besselj0(x::Double16) = Double16Float128(besselj0, x)
SpecialFunctions.besselj1(x::Double16) = Double16Float128(besselj1, x)
SpecialFunctions.bessely0(x::Double16) = Double16Float128(bessely0, x)
SpecialFunctions.bessely1(x::Double16) = Double16Float128(bessely1, x)
SpecialFunctions.besselj(n::Integer, x::Double16) = Double16(besselj(n, Float128(x)))
SpecialFunctions.bessely(n::Integer, x::Double16) = Double16(bessely(n, Float128(x)))
