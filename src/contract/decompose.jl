# Exact views of a pair: as an integer times a power of two, and as a
# rational.

"""
    Base.decompose(x::DoubleFloat) -> (n, p, s)

Integers with `x == s * n * 2^p` exactly, as `Base.decompose` gives for a
machine float: `n` is not negative and `s` carries the sign. `n` is a
`BigInt` when the low word is not zero. A value that is not finite
decomposes as its high word does.

`Base.decompose` is not part of Julia's public interface. Hashing and
comparison of real numbers of different types are built on it, which is
why a real type must supply it.
"""
function Base.decompose(x::DoubleFloat)
    hi, lo = HILO(x)
    (iszero(lo) | !isfinite(hi)) && return Base.decompose(hi)
    n1, p1, s1 = Base.decompose(hi)
    n2, p2, s2 = Base.decompose(lo)
    q = min(p1, p2)
    n = s1 * (BigInt(n1) << (p1 - q)) + s2 * (BigInt(n2) << (p2 - q))
    return abs(n), q, sign(n)
end

# `Rational(::Float64)` is a `Rational{Int64}`, which cannot hold a pair in
# general, so the untyped form is a `Rational{BigInt}`.
Base.Rational{T}(x::DoubleFloat) where {T<:Integer} = _rational(Rational{T}, x)
Base.Rational{BigInt}(x::DoubleFloat) = _rational(Rational{BigInt}, x)   # Base has this one for any AbstractFloat
Base.Rational(x::DoubleFloat) = _rational(Rational{BigInt}, x)

_rational(::Type{R}, x::DoubleFloat) where {R<:Rational} =
    isfinite(HI(x)) ? R(HI(x)) + R(LO(x)) : throw(InexactError(:Rational, R, x))
