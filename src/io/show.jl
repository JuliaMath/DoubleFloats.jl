import Printf: ini_dec, fix_dec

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
"""
showtyped(io::IO, x::Union{DoubleFloat,Complex{<:DoubleFloat}}) = print(io, stringtyped(x))
showtyped(x::Union{DoubleFloat,Complex{<:DoubleFloat}}) = showtyped(Base.stdout, x)

showall(x::Union{DoubleFloat,Complex{<:DoubleFloat}}) = print(Base.stdout, x)

fix_dec(x::Double64, n::Int, digits) = fix_dec(Float64(x), n, digits)
fix_dec(x::Double32, n::Int, digits) = fix_dec(Float64(x), n, digits)
fix_dec(x::Double16, n::Int, digits) = fix_dec(Float32(x), n, digits)
ini_dec(x::Double64, n::Int, digits) = ini_dec(Float64(x), n, digits)
ini_dec(x::Double32, n::Int, digits) = ini_dec(Float64(x), n, digits)
ini_dec(x::Double16, n::Int, digits) = ini_dec(Float32(x), n, digits)
