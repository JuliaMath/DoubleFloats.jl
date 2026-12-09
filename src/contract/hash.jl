"""
    hash(x::DoubleFloat, h::UInt)

The hash of the value of `x`, equal to the hash of any number that
`isequal` to it, of whatever type: a `Float64`, a `BigFloat`, a
`Rational`, a pair of another width.

A pair with a zero low word hashes as its high word does, at the cost of
hashing a machine float. Smaller pairs that fit exactly in `Float64`
also hash as a machine float. The remaining pairs use exact decomposition.
"""
function Base.hash(x::DoubleFloat{F}, h::UInt) where {F}
    hi, lo = HILO(x)
    (iszero(lo) | !isfinite(hi)) && return hash(hi, h)
    if F !== Float64
        high, low = Float64(hi), Float64(lo)
        combined = high + low
        combined - high == low && return hash(combined, h)
    end
    return invoke(hash, Tuple{Real,UInt}, x, h)
end
