"""
    MultipartFloat <: AbstractFloat

Supertype of the floating-point types this package builds from several
machine words.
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
    s, e = two_sum(hi, lo)
    # Leave the words as given when the low word is zero: adding it would
    # turn a high word of -0.0 into 0.0 and discard the sign of the low word.
    asgiven = iszero(lo) | !isfinite(hi)
    high = ifelse(asgiven, hi, s)
    low = ifelse(iszero(lo), lo, ifelse(isfinite(high), e, zero(T)))
    return unsafe_double(T, high, low)
end
DoubleFloat(hi::T, lo::T) where {T<:IEEEFloat} = DoubleFloat{T}(hi, lo)

const Double64 = DoubleFloat{Float64}
const Double32 = DoubleFloat{Float32}
const Double16 = DoubleFloat{Float16}

const ComplexDF64 = Complex{DoubleFloat{Float64}}
const ComplexDF32 = Complex{DoubleFloat{Float32}}
const ComplexDF16 = Complex{DoubleFloat{Float16}}


ComplexDF64(x::T) where {T<:Real} = ComplexDF64(x, zero(T))
ComplexDF32(x::T) where {T<:Real} = ComplexDF32(x, zero(T))
ComplexDF16(x::T) where {T<:Real} = ComplexDF16(x, zero(T))

@inline HI(x::T) where {T<:IEEEFloat} = x
@inline LO(x::T) where {T<:IEEEFloat} = zero(x)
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

# overload Base._precision_with_base_2 or Base._precision to support the base keyword in Julia 1.8
let precision =
        isdefined(Base, :_precision_with_base_2) ? :_precision_with_base_2 :
        isdefined(Base, :_precision) ? :_precision : :precision
    @eval Base.$precision(::Type{DoubleFloat{T}}) where {T<:IEEEFloat} = 2*Base.$precision(T)
end

Base.eltype(::Type{Double64}) = Double64
Base.eltype(::Type{Double32}) = Double32
Base.eltype(::Type{Double16}) = Double16
Base.eltype(x::Double64) = Double64
Base.eltype(x::Double32) = Double32
Base.eltype(x::Double16) = Double16

# a type specific hash function helps the type to 'just work'
const hash_double_lo = (UInt === UInt64) ? 0x9bad5ebab034fe78 : 0x72da40cb
const hash_0_double_lo = hash(zero(UInt), hash_double_lo)

@inline Base.hash(z::DoubleFloat{T}, h::UInt) where {T<:IEEEFloat} = hash(z.hi, h) ⊻ hash(z.lo)

Base.precision(::DoubleFloat{T}) where {T<:IEEEFloat} = 2 * precision(T)

function Base.decompose(x::Double64)
    return decompose(BigFloat(x))
end
function Base.decompose(x::D) where {D<:Union{Double32,Double16}}
    return decompose(Float64(x))
end
