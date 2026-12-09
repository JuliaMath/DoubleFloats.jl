"""
    hash(x::DoubleFloat, h::UInt)

The hash of the value of `x`, equal to the hash of any number that
`isequal` to it, of whatever type: a `Float64`, a `BigFloat`, a
`Rational`, a pair of another width.

A pair with a zero low word hashes as its high word does, at the cost of
hashing a machine float. Smaller pairs that fit exactly in `Float64`
also hash as a machine float. The remaining pairs hash an exact
decomposition, with a 128-bit numerator when the two words are within
70 binary places of each other.
"""
function Base.hash(x::DoubleFloat{F}, h::UInt) where {F}
    hi, lo = HILO(x)
    (iszero(lo) | !isfinite(hi)) && return hash(hi, h)
    if F !== Float64
        high, low = Float64(hi), Float64(lo)
        combined = high + low
        combined - high == low && return hash(combined, h)
    end
    n1, p1, s1 = Base.decompose(hi)
    n2, p2, s2 = Base.decompose(lo)
    d = p1 - p2
    if 0 <= d <= 70
        # The numerator fits in 128 bits, so Base's algorithm runs without a BigInt.
        n = (Int128(n1) << d) + (s1 == s2 ? Int128(n2) : -Int128(n2))
        return invoke(hash, Tuple{Real,UInt}, _ExactValue(n, p2, s1), h)
    end
    return invoke(hash, Tuple{Real,UInt}, x, h)
end

# The value s * n * 2^p, for Base's hash of a Real, which reads a number
# only through Base.decompose. Never returned or stored.
struct _ExactValue <: Real
    n::Int128
    p::Int
    s::Int
end
Base.decompose(x::_ExactValue) = (x.n, x.p, x.s)
