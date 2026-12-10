@inline Base.:(+)(x::GPUDouble32, y::GPUDouble32) = pack(GPUDouble32, add_w(words(x)..., words(y)...))
@inline Base.:(-)(x::GPUDouble32, y::GPUDouble32) = pack(GPUDouble32, add_w(words(x)..., words(-y)...))
@inline Base.:(*)(x::GPUDouble32, y::GPUDouble32) = pack(GPUDouble32, mul_w(words(x)..., words(y)...))
@inline Base.:(/)(x::GPUDouble32, y::GPUDouble32) = pack(GPUDouble32, div_w(words(x)..., words(y)...))
@inline Base.inv(x::GPUDouble32) = pack(GPUDouble32, inv_w(words(x)...))
@inline square(x::GPUDouble32) = pack(GPUDouble32, square_w(words(x)...))
@inline cube(x::GPUDouble32) = pack(GPUDouble32, cube_w(words(x)...))
@inline Base.abs2(x::GPUDouble32) = square(x)
@inline Base.sqrt(x::GPUDouble32) = pack(GPUDouble32, sqrt_w(words(x)...))
@inline Base.cbrt(x::GPUDouble32) = pack(GPUDouble32, cbrt_w(words(x)...))
@inline Base.hypot(x::GPUDouble32, y::GPUDouble32) = pack(GPUDouble32, hypot_w(words(x)..., words(y)...))
@inline Base.fma(x::GPUDouble32, y::GPUDouble32, z::GPUDouble32) = pack(GPUDouble32, fma_w(words(x)..., words(y)..., words(z)...))
@inline Base.muladd(x::GPUDouble32, y::GPUDouble32, z::GPUDouble32) = fma(x, y, z)
@inline Base.:(^)(x::GPUDouble32, n::Integer) = pack(GPUDouble32, powi_w(words(x)..., n))
@inline Base.Math.ldexp(x::GPUDouble32, n::Integer) = pack(GPUDouble32, ldexp_w(words(x)..., n))
@inline function Base.Math.frexp(x::GPUDouble32)
    pair, e = frexp_w(words(x)...)
    return pack(GPUDouble32, pair), e
end

@inline Base.floor(x::GPUDouble32) = pack(GPUDouble32, floor_w(words(x)...))
@inline Base.ceil(x::GPUDouble32) = pack(GPUDouble32, ceil_w(words(x)...))
@inline Base.trunc(x::GPUDouble32) = pack(GPUDouble32, trunc_w(words(x)...))
@inline Base.round(x::GPUDouble32, ::RoundingMode{:Nearest}) = pack(GPUDouble32, round_w(words(x)...))
@inline Base.round(x::GPUDouble32, ::RoundingMode{:NearestTiesAway}) = pack(GPUDouble32, round_away_w(words(x)...))
@inline Base.round(x::GPUDouble32, ::RoundingMode{:NearestTiesUp}) = pack(GPUDouble32, round_up_w(words(x)...))
@inline Base.round(x::GPUDouble32, ::RoundingMode{:Up}) = ceil(x)
@inline Base.round(x::GPUDouble32, ::RoundingMode{:Down}) = floor(x)
@inline Base.round(x::GPUDouble32, ::RoundingMode{:ToZero}) = trunc(x)
@inline Base.round(x::GPUDouble32, ::RoundingMode{:FromZero}) = signbit(x) ? floor(x) : ceil(x)

function _gpu_integer(::Type{I}, (h, l)::NTuple{2,Float32}) where {I<:Base.BitInteger}
    isnan(h) && return zero(I)
    negative = signbit(h)
    I <: Unsigned && negative && return zero(I)
    a, b = negative ? (-h, -l) : (h, l)
    limit = ldexp(1f0, 8 * sizeof(I) - (I <: Signed))
    if !isfinite(a) || a > limit || (a == limit && b >= 0f0)
        return negative ? typemin(I) : typemax(I)
    end
    U = unsigned(I)
    head = _float32_integer_mod(U, a)
    tail = _float32_integer_mod(U, abs(b))
    magnitude = signbit(b) ? head - tail : head + tail
    return reinterpret(I, negative ? -magnitude : magnitude)
end

"""
    trunc(I, x::GPUDouble32)

Truncate the pair toward zero and saturate to the nearest endpoint of
the fixed-width integer type `I`. A NaN becomes zero.
"""
Base.trunc(::Type{I}, x::GPUDouble32) where {I<:Base.BitInteger} = _gpu_integer(I, trunc_w(words(x)...))
Base.floor(::Type{I}, x::GPUDouble32) where {I<:Base.BitInteger} = _gpu_integer(I, floor_w(words(x)...))
Base.ceil(::Type{I}, x::GPUDouble32) where {I<:Base.BitInteger} = _gpu_integer(I, ceil_w(words(x)...))
Base.round(::Type{I}, x::GPUDouble32, mode::RoundingMode = RoundNearest) where {I<:Base.BitInteger} =
    _gpu_integer(I, words(round(x, mode)))

(::Type{I})(x::GPUDouble32) where {I<:Base.BitInteger} = trunc(I, x)

# `convert` is exact or an `InexactError`, as for `Double32` and for a
# machine float. It is a host method: a device kernel uses the constructor
# or `trunc`, `floor`, `ceil`, `round`, which saturate and do not throw.
Base.convert(::Type{I}, x::GPUDouble32) where {I<:Base.BitInteger} = I(Double32(x))
