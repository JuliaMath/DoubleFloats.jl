Base.print(io::IO, x::DoubleFloat) = _print_decimal(io, _shortest(x))

function _print_complex(io::IO, x::Complex{<:DoubleFloat}, display_part)
    re, im = reim(x)
    display_part(io, re)
    negative = signbit(im) && !isnan(im)
    print(io, negative ? " - " : " + ")
    display_part(io, negative ? -im : im)
    isfinite(im) || print(io, '*')      # Inf*im and NaN*im, as Base writes them
    return print(io, "im")
end

Base.print(io::IO, x::Complex{<:DoubleFloat}) = _print_complex(io, x, print)

"""
    stringtyped(x)

Return the constructor expression for a pair, displaying both machine
words. Complex values display the words of both components.

```jldoctest
julia> stringtyped(Double64(2))
"Double64(2.0, 0.0)"
```
"""
function stringtyped(x::DoubleFloat)
    T = typeof(x)
    name = T === Double64 ? "Double64" : T === Double32 ? "Double32" : "Double16"
    return string(name, '(', HI(x), ", ", LO(x), ')')
end

function stringtyped(x::Complex{<:DoubleFloat})
    T = typeof(x)
    name = T === ComplexDF64 ? "ComplexDF64" : T === ComplexDF32 ? "ComplexDF32" : "ComplexDF16"
    return string(name, '(', stringtyped(real(x)), ", ", stringtyped(imag(x)), ')')
end
