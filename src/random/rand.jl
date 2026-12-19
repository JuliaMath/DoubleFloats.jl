# Uniform random pairs.

# `p` random bits as an integer, drawn from the generator's integer stream.
# The number of random bits in `rand(rng, Float64)` depends on the
# generator; the number here does not.
@inline _randbits(rng::AbstractRNG, ::Type{Float64}) = rand(rng, UInt64) >>> 11     # 53 bits
@inline _randbits(rng::AbstractRNG, ::Type{Float32}) = rand(rng, UInt32) >>> 8      # 24 bits
@inline _randbits(rng::AbstractRNG, ::Type{Float16}) = rand(rng, UInt16) >>> 5      # 11 bits

# 2^-p and 2^-2p. For Float16 the second is subnormal, and every product
# with it is a multiple of it.
@inline _rand_steps(::Type{Float64}) = (0x1p-53, 0x1p-106)
@inline _rand_steps(::Type{Float32}) = (Float32(0x1p-24), Float32(0x1p-48))
@inline _rand_steps(::Type{Float16}) = (Float16(0x1p-11), Float16(0x1p-22))

"""
    rand([rng], DoubleFloat{F})

Uniform on the multiples of `2^-2p` in `[0, 1)`, `p = precision(F)`: two
draws of `p` bits, the first for the bits above `2^-p` and the second
for those below. Every such multiple is a pair, and each is equally
likely.

The value is below one. Its high word can be exactly one, with a
negative low word, so `x < 1` holds where `Float64(x) < 1` may not.
"""
function Base.rand(rng::AbstractRNG, ::Random.SamplerTrivial{Random.CloseOpen01{DoubleFloat{F}}}) where {F<:IEEEFloat}
    a, b = _rand_steps(F)
    hi = F(_randbits(rng, F)) * a
    lo = F(_randbits(rng, F)) * b
    # Both products are exact, and |lo| < 2^-p <= |hi| unless hi is zero,
    # where the sum is exact in any order.
    return unsafe_double(F, two_hilo_sum_(hi, lo)...)
end

"""
    randpm([rng], T)
    randpm([rng], T, n)

Apply an independent random sign to a `rand` sample. For a complex type,
draw both components independently. With `n`, return a vector of samples.

```jldoctest
julia> length(randpm(Double64, 4)) == 4
true
```
"""
function randpm(rng::AbstractRNG, ::Type{DoubleFloat{F}}) where {F<:IEEEFloat}
    r = rand(rng, DoubleFloat{F})
    return rand(rng, Bool) ? r : -r
end
randpm(rng::AbstractRNG, ::Type{Complex{DoubleFloat{F}}}) where {F<:IEEEFloat} =
    Complex{DoubleFloat{F}}(randpm(rng, DoubleFloat{F}), randpm(rng, DoubleFloat{F}))
randpm(rng::AbstractRNG, ::Type{T}, n::Integer) where {T<:Union{DoubleFloat,Complex{<:DoubleFloat}}} =
    T[randpm(rng, T) for _ in 1:n]
randpm(::Type{T}) where {T<:Union{DoubleFloat,Complex{<:DoubleFloat}}} = randpm(Random.default_rng(), T)
randpm(::Type{T}, n::Integer) where {T<:Union{DoubleFloat,Complex{<:DoubleFloat}}} = randpm(Random.default_rng(), T, n)

# normal variates

"""
    randn([rng], DoubleFloat{F})

A standard normal variate by the polar method: a point uniform in the unit
disc gives two independent normal variates of variance one half, and this
is their sum. The uniform draws are those of `rand`, on a grid of
`2^-2p`. Its tails are those of the method at that grid and are not
otherwise characterized.
"""
function Base.randn(rng::AbstractRNG, ::Type{DoubleFloat{F}}) where {F<:IEEEFloat}
    T = DoubleFloat{F}
    # The Float16 exponent range cannot hold all squared radii (or the
    # quotient used to scale them) from the Double16 sampling grid.
    W = F === Float16 ? Double32 : T
    while true
        u = W(rand(rng, T))
        v = W(rand(rng, T))
        u = u + u - 1
        v = v + v - 1
        s = u * u + v * v
        if !(s >= 1 || iszero(s))
            return T((u + v) * sqrt(-log(s) / s))
        end
    end
end
