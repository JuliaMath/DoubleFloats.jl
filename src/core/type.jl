"""
    MultipartFloat <: AbstractFloat

Supertype of the floating-point types this package builds from several
machine words.

```jldoctest
julia> Double64 <: MultipartFloat
true
```
"""
abstract type MultipartFloat <: AbstractFloat end

"""
    DoubleFloat{T<:IEEEFloat} <: MultipartFloat

A number held as two machine floats of type `T`, a high word and a low
word, whose value is their exact sum. A finite value is normalized: the
high word is that sum rounded to nearest, so the low word is at most half
a unit in the last place of the high word.

`Double16`, `Double32`, `Double64` are aliases for
`DoubleFloat{Float16}`, `DoubleFloat{Float32}`, and
`DoubleFloat{Float64}`, respectively. `T` is a machine float: a pair of
pairs cannot be named.

```jldoctest
julia> HILO(DoubleFloat(1.5, 0.0))
(1.5, 0.0)
```
"""
struct DoubleFloat{T<:IEEEFloat} <: MultipartFloat
    hi::T
    lo::T

    # The only way to build a pair without normalizing it. Internal: for code
    # that has already established `hi == RN(hi + lo)`.
    global unsafe_double(::Type{T}, hi::T, lo::T) where {T<:IEEEFloat} = new{T}(hi, lo)
end

# Words of another machine type are converted to `T` first, one by one.
unsafe_double(::Type{T}, hi::Union{IEEEFloat,Integer}, lo::Union{IEEEFloat,Integer}) where {T<:IEEEFloat} =
    unsafe_double(T, T(hi), T(lo))

"""
    DoubleFloat{T}(hi::T, lo::T)
    DoubleFloat(hi::T, lo::T)

The pair of words `(hi, lo)`, normalized: the stored high word is `hi + lo`
rounded to nearest and the stored low word is the rounding error. A pair
that is already normalized is returned unchanged, signed zeros included.

A high word that is not finite is the value, whatever `lo` holds, and the
low word is stored as zero. So is a sum that is not finite.
"""
@inline function DoubleFloat{T}(hi::T, lo::T) where {T<:IEEEFloat}
    return unsafe_double(T, _normalize_words(hi, lo)...)
end

@inline function _normalize_words(hi::T, lo::T) where {T<:IEEEFloat}
    s, e = T === Float16 ? two_sum_ord_(hi, lo) : two_sum(hi, lo)
    # Leave the words as given when the low word is zero: adding it would
    # turn a high word of -0.0 into 0.0 and discard the sign of the low word.
    asgiven = iszero(lo) | !isfinite(hi)
    high = ifelse(asgiven, hi, s)
    low = ifelse(iszero(lo), lo, ifelse(isfinite(high), e, zero(T)))
    return high, low
end
DoubleFloat(hi::T, lo::T) where {T<:IEEEFloat} = DoubleFloat{T}(hi, lo)

"""
    Double64

A normalized pair of `Float64` words.

```jldoctest
julia> Double64(2) isa DoubleFloat{Float64}
true
```
"""
const Double64 = DoubleFloat{Float64}
"""
    Double32

A normalized pair of `Float32` words.

```jldoctest
julia> Double32(2) isa DoubleFloat{Float32}
true
```
"""
const Double32 = DoubleFloat{Float32}
"""
    Double16

A normalized pair of `Float16` words.

```jldoctest
julia> Double16(2) isa DoubleFloat{Float16}
true
```
"""
const Double16 = DoubleFloat{Float16}

"""
    ComplexDF64

A complex number with `Double64` components.

```jldoctest
julia> real(ComplexDF64(2, 3)) isa Double64
true
```
"""
const ComplexDF64 = Complex{DoubleFloat{Float64}}
"""
    ComplexDF32

A complex number with `Double32` components.

```jldoctest
julia> real(ComplexDF32(2, 3)) isa Double32
true
```
"""
const ComplexDF32 = Complex{DoubleFloat{Float32}}
"""
    ComplexDF16

A complex number with `Double16` components.

```jldoctest
julia> real(ComplexDF16(2, 3)) isa Double16
true
```
"""
const ComplexDF16 = Complex{DoubleFloat{Float16}}


Complex{DoubleFloat{F}}(x::T) where {F<:IEEEFloat,T<:Real} = Complex{DoubleFloat{F}}(x, zero(T))

"""
    HI(x)

Return the high word.

```jldoctest
julia> HI(Double64(1.0, 0x1p-54))
1.0
```
"""
@inline HI(x::T) where {T<:IEEEFloat} = x
"""
    LO(x)

Return the low word.

```jldoctest
julia> LO(Double64(1.0, 0x1p-54))
5.551115123125783e-17
```
"""
@inline LO(x::T) where {T<:IEEEFloat} = zero(x)
"""
    HILO(x)

Return the high and low words as a tuple.

```jldoctest
julia> HILO(Double64(1.0, 0x1p-54))
(1.0, 5.551115123125783e-17)
```
"""
@inline HILO(x::T) where {T<:IEEEFloat} = x, zero(x)

@inline HI(x::T) where {F<:IEEEFloat,T<:DoubleFloat{F}} = x.hi
@inline LO(x::T) where {F<:IEEEFloat,T<:DoubleFloat{F}} = x.lo
@inline HILO(x::T) where {F<:IEEEFloat,T<:DoubleFloat{F}} = x.hi, x.lo

@inline HI(x::Tuple{T,T}) where {T<:IEEEFloat} = x[1]
@inline LO(x::Tuple{T,T}) where {T<:IEEEFloat} = x[2]
@inline HILO(x::Tuple{T,T}) where {T<:IEEEFloat} = x

@inline HI(x::Tuple{T1,T2}) where {T1,T2} = x[1]
@inline LO(x::Tuple{T1,T2}) where {T1,T2} = x[2]
@inline HILO(x::Tuple{T1,T2}) where {T1,T2} = x

# Words of another machine type, or integers, are converted to `T` one by
# one and then normalized.
@inline DoubleFloat{T}(hi::Union{IEEEFloat,Integer}, lo::Union{IEEEFloat,Integer}) where {T<:IEEEFloat} =
    DoubleFloat{T}(T(hi), T(lo))

# Two words given without a type: the wider of the two machine types.
DoubleFloat(hi::IEEEFloat, lo::Union{IEEEFloat,Integer}) = DoubleFloat(promote(hi, lo)...)
DoubleFloat(hi::Integer, lo::IEEEFloat) = DoubleFloat(promote(hi, lo)...)

ComplexDF64(x::ComplexDF64) = x
ComplexDF32(x::ComplexDF32) = x
ComplexDF16(x::ComplexDF16) = x
