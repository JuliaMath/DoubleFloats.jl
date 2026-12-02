using DoubleFloats: _uinttype

# Exact values are built from the bits of each word, by integer arithmetic.
# Floating-point arithmetic on the test's side would be subject to the mode
# under test.
function exactword(x::F) where {F<:Base.IEEEFloat}
    U = _uinttype(F)
    bits = reinterpret(U, x)
    p = precision(F)
    frac = BigInt(bits & ((one(U) << (p - 1)) - one(U)))
    biased = Int((bits >> (p - 1)) & ((one(U) << (8 * sizeof(F) - p)) - one(U)))
    bias = Int((one(U) << (8 * sizeof(F) - p - 1)) - one(U))
    mag = biased == 0 ? frac // (big(2)^(bias + p - 2)) :
          (frac + (big(1) << (p - 1))) * (big(2) // 1)^(biased - bias - (p - 1))
    return signbit(x) ? -mag : mag
end

# A word with a random significand and the given exponent.
function randword(g::SplitMix64, ::Type{F}, e::Integer) where {F}
    U = _uinttype(F)
    p = precision(F)
    frac = U(next!(g) >> (64 - (p - 1)))
    bias = (one(U) << (8 * sizeof(F) - p - 1)) - one(U)
    bits = (U(e + Int(bias)) << (p - 1)) | frac
    return reinterpret(F, isodd(next!(g)) ? bits | (one(U) << (8 * sizeof(F) - 1)) : bits)
end
