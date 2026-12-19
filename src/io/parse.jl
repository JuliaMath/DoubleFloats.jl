# Text to a value. This is the only place a pair is read from text.
#
# The text is read as a `BigFloat` at a precision chosen from the text
# itself, with enough bits to hold every digit given and never fewer than
# the pair needs, and that value is converted to the nearest pair. No
# global is read or set: the precision is passed to the parser.

"""
    tryparse(DoubleFloat{F}, s; base = 10)

The pair nearest the number written in `s`, or `nothing` when `s` is not
a number. Use `base = 0` for prefix detection, or a base from 2 through 62.
"""
function Base.tryparse(::Type{DoubleFloat{F}}, s::AbstractString; base::Integer = 10) where {F<:IEEEFloat}
    (base == 0 || 2 <= base <= 62) || throw(ArgumentError("base must be 0 or between 2 and 62"))
    # Prefix detection permits binary and hexadecimal as well as decimal.
    bits_per_digit = base == 0 ? 4.0 : log2(Int(base))
    prec = max(4 * precision(F) + 64, ceil(Int, ncodeunits(s) * bits_per_digit) + 64)
    b = tryparse(BigFloat, s; base = base, precision = prec, rounding = Base.MPFR.MPFRRoundNearest)
    return b === nothing ? nothing : DoubleFloat{F}(b)
end

function Base.parse(::Type{DoubleFloat{F}}, s::AbstractString; base::Integer = 10) where {F<:IEEEFloat}
    x = tryparse(DoubleFloat{F}, s; base = base)
    x === nothing && throw(ArgumentError(string("cannot parse ", repr(s), " as ", DoubleFloat{F})))
    return x
end

DoubleFloat{F}(s::AbstractString) where {F<:IEEEFloat} = parse(DoubleFloat{F}, s)

"""
    df64"decimal"

Parse the decimal text as a `Double64` at macro expansion time.

```jldoctest
julia> df64"0.5" == Double64(0.5)
true
```
"""
macro df64_str(val::AbstractString)
    parse(DoubleFloat{Float64}, val)
end
"""
    df32"decimal"

Parse the decimal text as a `Double32` at macro expansion time.

```jldoctest
julia> df32"0.5" == Double32(0.5)
true
```
"""
macro df32_str(val::AbstractString)
    parse(DoubleFloat{Float32}, val)
end
"""
    df16"decimal"

Parse the decimal text as a `Double16` at macro expansion time.

```jldoctest
julia> df16"0.5" == Double16(0.5)
true
```
"""
macro df16_str(val::AbstractString)
    parse(DoubleFloat{Float16}, val)
end

"""
    gpu32"decimal"

Parse a decimal literal into a `GPUDouble32` pair at macro expansion time.

```jldoctest
julia> gpu32"0.5" isa GPUDouble32
true
```
"""
macro gpu32_str(val::AbstractString)
    return GPUDouble32(parse(Double32, val))
end

# A complex value prints a non-finite imaginary part as Inf*im or NaN*im,
# as Base does. Base's parser does not read that form, so the star is
# removed before it sees the text.
_complex_text(s::AbstractString) = replace(s, "*im" => "im")
Base.parse(::Type{Complex{DoubleFloat{F}}}, s::AbstractString) where {F<:IEEEFloat} =
    invoke(parse, Tuple{Type{<:Complex},AbstractString}, Complex{DoubleFloat{F}}, _complex_text(s))
Base.tryparse(::Type{Complex{DoubleFloat{F}}}, s::AbstractString) where {F<:IEEEFloat} =
    invoke(tryparse, Tuple{Type{Complex{S}},AbstractString} where {S<:Real}, Complex{DoubleFloat{F}}, _complex_text(s))

Base.parse(::Type{GPUDouble32}, s::AbstractString; base::Integer = 10) = GPUDouble32(parse(Double32, s; base))
function Base.tryparse(::Type{GPUDouble32}, s::AbstractString; base::Integer = 10)
    x = tryparse(Double32, s; base)
    return isnothing(x) ? nothing : GPUDouble32(x)
end

GPUDouble32(s::AbstractString) = parse(GPUDouble32, s)

# A complex number: Base splits the text and parses each part with the
# method above.
Complex{DoubleFloat{F}}(s::AbstractString) where {F<:IEEEFloat} = parse(Complex{DoubleFloat{F}}, s)
