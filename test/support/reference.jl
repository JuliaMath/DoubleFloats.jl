# The exact reference every suite measures against.

"""
    exactbig(x::DoubleFloat)

The exact value of `x` as a `BigFloat`: the package's own conversion,
which takes a precision that holds the pair however far apart its words
lie. (This helper once added the words itself, at the current precision,
and so rounded a pair with a remote low word.)
"""
exactbig(x::Union{DoubleFloat,GPUDouble32}) = BigFloat(x)

"""
    workingunit(T)

`ε_D = 4u²` for the type: `2^-104` for `Double64`.
"""
workingunit(::Type{DoubleFloat{F}}) where {F} = ldexp(1.0, 2 - 2 * precision(F))
workingunit(::Type{GPUDouble32}) = ldexp(1.0, 2 - precision(GPUDouble32))

"""
    relerr(computed::DoubleFloat, reference::BigFloat)

Relative error of `computed` against `reference`, in units of `ε_D`.
Zero when both are zero; infinite when only the reference is.
"""
function relerr(computed::T, reference::BigFloat) where {T<:Union{DoubleFloat,GPUDouble32}}
    c = exactbig(computed)
    iszero(reference) && return iszero(c) ? 0.0 : Inf
    return Float64(abs((c - reference) / reference) / workingunit(T))
end
