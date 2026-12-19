"""
    GPUDouble32

A normalized pair of `Float32` words with arithmetic that uses only
`Float32` and fixed-width integers. Construct values on the host with
`GPUDouble32(x::Double32)` or `gpu32"…"`, then upload them with
`GPUDouble32` as the device array element type.

```jldoctest
julia> HILO(gpu32"0.5")
(0.5f0, 0.0f0)
```
"""
struct GPUDouble32 <: MultipartFloat
    hi::Float32
    lo::Float32

    global unsafe_gpudouble(hi::Float32, lo::Float32) = new(hi, lo)
end

@inline HI(x::GPUDouble32) = x.hi
@inline LO(x::GPUDouble32) = x.lo
@inline HILO(x::GPUDouble32) = (x.hi, x.lo)
@inline words(x::Union{DoubleFloat,GPUDouble32}) = HILO(x)

@inline pack(::Type{GPUDouble32}, (h, l)::NTuple{2,Float32}) = unsafe_gpudouble(h, l)

@inline function _gpu_from_words((h, l)::NTuple{2,Float32})
    return unsafe_gpudouble(h, ifelse(isfinite(h), l, 0f0))
end

@inline GPUDouble32(x::GPUDouble32) = x
@inline GPUDouble32(h::Float32) = unsafe_gpudouble(h, 0f0)
@inline GPUDouble32(h::Float32, l::Float32) = _gpu_from_words(_normalize_words(h, l))
@inline GPUDouble32(x::Double32) = _gpu_from_words(words(x))
@inline GPUDouble32(x::Bool) = GPUDouble32(Float32(x))

@inline Double32(x::GPUDouble32) = unsafe_double(Float32, words(x)...)
@inline Base.Float32(x::GPUDouble32) = HI(x)
Base.Float64(x::GPUDouble32) = Float64(Double32(x))
Base.Float16(x::GPUDouble32) = Float16(Double32(x))
Base.BigFloat(x::GPUDouble32) = BigFloat(Double32(x))

# Every other float converts as it does to Double32, and the carrier
# converts to another pair as Double32 does. These run on the host; a
# device kernel that reaches one needs Float64 arithmetic on the device.
GPUDouble32(x::Union{Float16,Float64,BigFloat,Double16,Double64}) = GPUDouble32(Double32(x))
DoubleFloat{F}(x::GPUDouble32) where {F<:IEEEFloat} = DoubleFloat{F}(Double32(x))

# Any other real operand is converted to the carrier, as `GPUDouble32(x)`
# converts it. With Double64 the wider pair is the result.
Base.promote_rule(::Type{GPUDouble32}, ::Type{I}) where {I<:Union{Float16,Float32,Float64,BigFloat,Bool,Base.BitInteger}} = GPUDouble32
Base.promote_rule(::Type{GPUDouble32}, ::Type{T}) where {T<:Union{Double16,Double32}} = GPUDouble32
Base.promote_rule(::Type{GPUDouble32}, ::Type{Double64}) = Double64
# Base promotes BigFloat with any AbstractFloat to BigFloat.
Base.promote_rule(::Type{BigFloat}, ::Type{GPUDouble32}) = GPUDouble32

# Comparison with a Float64 or a BigFloat is exact, as it is for Double32:
# equality that rounded the other operand first would disagree with `hash`.
for op in (:(==), :<, :<=), T in (Float64, BigFloat)
    @eval Base.$op(x::GPUDouble32, y::$T) = $op(Double32(x), y)
    @eval Base.$op(x::$T, y::GPUDouble32) = $op(x, Double32(y))
end

@generated function GPUDouble32(::I) where {I<:Irrational}
    return GPUDouble32(Double32(I()))
end

@inline function _float32_integer_mod(::Type{U}, x::Float32) where {U<:Unsigned}
    bits = reinterpret(UInt32, x)
    e = Int32((bits >> 23) & 0xff) - Int32(127)
    e < 0 && return zero(U)
    significand = (bits & 0x007fffff) | 0x00800000
    return e < Int32(23) ? (significand >> (Int32(23) - e)) % U : (significand % U) << (e - Int32(23))
end

@inline function GPUDouble32(x::I) where {I<:Base.BitInteger}
    negative = x < zero(I)
    magnitude = negative ? -unsigned(x) : unsigned(x)
    h = Float32(magnitude)
    isfinite(h) || return GPUDouble32(copysign(h, negative ? -1f0 : 1f0))
    # The rounded head may equal 2^width. Converting its bits modulo the
    # integer width still gives the exact difference in that case.
    rounded = _float32_integer_mod(typeof(magnitude), h)
    rounded_up = (iszero(rounded) && !iszero(h)) || rounded > magnitude
    l = rounded_up ? -Float32(rounded - magnitude) : Float32(magnitude - rounded)
    return negative ? GPUDouble32(-h, iszero(l) ? 0f0 : -l) : GPUDouble32(h, l)
end

@inline Base.zero(::Type{GPUDouble32}) = GPUDouble32(0f0)
@inline Base.one(::Type{GPUDouble32}) = GPUDouble32(1f0)
@inline Base.isfinite(x::GPUDouble32) = isfinite(HI(x))
@inline Base.isinf(x::GPUDouble32) = isinf(HI(x))
@inline Base.isnan(x::GPUDouble32) = isnan(HI(x))
@inline Base.iszero(x::GPUDouble32) = iszero(HI(x))
@inline Base.signbit(x::GPUDouble32) = signbit(HI(x))
@inline Base.sign(x::GPUDouble32) = GPUDouble32(sign(HI(x)))
@inline Base.isinteger(x::GPUDouble32) = isfinite(x) & (trunc(HI(x)) == HI(x)) & (trunc(LO(x)) == LO(x))
@inline isnormalized(x::GPUDouble32) = !isfinite(x) | (HI(x) + LO(x) == HI(x))

@static if isdefined(Base, :_precision_with_base_2)
    Base._precision_with_base_2(::Type{GPUDouble32}) = 48
else
    Base._precision(::Type{GPUDouble32}) = 48
end
Base.precision(::GPUDouble32) = 48
Base.eps(::Type{GPUDouble32}) = GPUDouble32(Float32(0x1p-46))
Base.floatmin(::Type{GPUDouble32}) = GPUDouble32(floatmin(Float32))
Base.floatmax(::Type{GPUDouble32}) = GPUDouble32(floatmax(Double32))
Base.typemin(::Type{GPUDouble32}) = GPUDouble32(-Inf32)
Base.typemax(::Type{GPUDouble32}) = GPUDouble32(Inf32)
floatmin_full(::Type{GPUDouble32}, mode::Symbol = :gradual) = GPUDouble32(_full_floor(Float32, mode))

@inline Base.:(-)(x::GPUDouble32) = pack(GPUDouble32, (-HI(x), _negate_low_word(LO(x))))
@inline Base.abs(x::GPUDouble32) = ifelse(signbit(x) & !isnan(x), -x, x)
@inline Base.copysign(x::GPUDouble32, y::GPUDouble32) = ifelse(signbit(x) == signbit(y), x, -x)
@inline Base.:(==)(x::GPUDouble32, y::GPUDouble32) = (HI(x) == HI(y)) & (LO(x) == LO(y))
@inline Base.:(<)(x::GPUDouble32, y::GPUDouble32) = (HI(x) < HI(y)) | ((HI(x) == HI(y)) & (LO(x) < LO(y)))
@inline Base.:(<=)(x::GPUDouble32, y::GPUDouble32) = (HI(x) < HI(y)) | ((HI(x) == HI(y)) & (LO(x) <= LO(y)))
@inline Base.isequal(x::GPUDouble32, y::GPUDouble32) = isequal(HI(x), HI(y)) & (LO(x) == LO(y))
@inline Base.isless(x::GPUDouble32, y::GPUDouble32) =
    (x < y) | ((HI(x) == HI(y)) & signbit(x) & !signbit(y)) | (!isnan(x) & isnan(y))
Base.hash(x::GPUDouble32, seed::UInt) = hash(Double32(x), seed)
Base.:(==)(x::GPUDouble32, y::Double32) = Double32(x) == y
Base.:(==)(x::Double32, y::GPUDouble32) = x == Double32(y)
Base.isequal(x::GPUDouble32, y::Double32) = isequal(Double32(x), y)
Base.isequal(x::Double32, y::GPUDouble32) = isequal(x, Double32(y))
