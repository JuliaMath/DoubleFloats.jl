"""
    hash(x::DoubleFloat, h::UInt)

The hash of the value of `x`, equal to the hash of any number that
`isequal` to it, of whatever type: a `Float64`, a `BigFloat`, a
`Rational`, a pair of another width.

A pair with a zero low word hashes as its high word does, at the cost of
hashing a machine float. Any other pair is equal to no machine float of
its word type; its hash is computed from its exact decomposition, which
allocates a `BigInt` (measured: about 120 ns for a `Double64`, against 1.2 ns).
"""
Base.hash(x::DoubleFloat, h::UInt) =
    (iszero(LO(x)) | !isfinite(HI(x))) ? hash(HI(x), h) : invoke(hash, Tuple{Real,UInt}, x, h)
