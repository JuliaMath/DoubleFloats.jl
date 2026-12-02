_macro_prefix(::Type{Float64}) = "df64"
_macro_prefix(::Type{Float32}) = "df32"
_macro_prefix(::Type{Float16}) = "df16"

function Base.show(io::IO, x::DoubleFloat{F}) where {F<:IEEEFloat}
    if get(io, :compact, false)::Bool
        _print_compact(io, x)
    elseif get(io, :typeinfo, Any) === typeof(x)
        print(io, x)
    else
        print(io, _macro_prefix(F), '"', x, '"')
    end
    return nothing
end

Base.show(io::IO, ::MIME"text/plain", x::DoubleFloat) = print(io, x)

Base.print(io::IO, x::GPUDouble32) = print(io, Double32(x))
Base.show(io::IO, ::MIME"text/plain", x::GPUDouble32) = print(io, x)

function Base.show(io::IO, x::GPUDouble32)
    if get(io, :compact, false)::Bool
        _print_compact(io, Double32(x))
    elseif get(io, :typeinfo, Any) === GPUDouble32
        print(io, x)
    else
        print(io, "gpu32\"", x, '"')
    end
    return nothing
end

function Base.show(io::IO, x::Complex{<:DoubleFloat})
    if get(io, :compact, false)::Bool
        _print_complex(io, x, _print_compact)
    elseif get(io, :typeinfo, Any) === typeof(x)
        print(io, x)
    else
        print(io, "Complex(")
        show(io, real(x))
        print(io, ", ")
        show(io, imag(x))
        print(io, ')')
    end
    return nothing
end

Base.show(io::IO, ::MIME"text/plain", x::Complex{<:DoubleFloat}) = print(io, x)

"""
    showtyped([io::IO], x)

Print the constructor expression returned by `stringtyped(x)`.

```jldoctest
julia> sprint(showtyped, Double64(2)) == stringtyped(Double64(2))
true
```
"""
showtyped(io::IO, x::Union{DoubleFloat,Complex{<:DoubleFloat}}) = print(io, stringtyped(x))
showtyped(x::Union{DoubleFloat,Complex{<:DoubleFloat}}) = showtyped(Base.stdout, x)
