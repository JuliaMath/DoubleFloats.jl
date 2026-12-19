# The stored form every result must have, and arguments that provoke the
# special-value exits.

"""
    iscanonical(x::DoubleFloat)

Whether `x` is stored as the type documents: the low word of an infinity
or a NaN is `+0`, and the low word of a finite value is at most half a
unit of its high word.
"""
function iscanonical(x::DoubleFloat)
    hi, lo = HILO(x)
    isfinite(hi) || return iszero(lo) && !signbit(lo)
    # A low word of exactly half a unit is a tie in the sum, and is the
    # stored form when the value itself lies just to one side of it.
    return isfinite(lo) && (hi + lo == hi || abs(lo) <= eps(hi) / 2)
end
iscanonical(z::Complex{<:DoubleFloat}) = iscanonical(real(z)) && iscanonical(imag(z))
iscanonical(t::Tuple) = all(iscanonical, t)
iscanonical(x) = true

"""
    special_arguments(T)

Zeros, ones, infinities, NaN, the extremes of the range, the smallest
subnormal, and values beside the edges of the usual real domains.
"""
function special_arguments(::Type{T}) where {F,T<:DoubleFloat{F}}
    one_ = one(F)
    words = F[0, -zero(F), 1, -1, Inf, -Inf, NaN, floatmax(F), -floatmax(F), floatmin(F), -floatmin(F),
        nextfloat(zero(F)), -nextfloat(zero(F)), prevfloat(one_), nextfloat(one_), -prevfloat(one_),
        -nextfloat(one_), 2, -2, 0.5, -0.5]
    return T[T(w) for w in words]
end

"""
    mismatches(f, g, inputs) -> (count, first three)

The inputs on which `f` and `g` do not return identical bits.
"""
function mismatches(f::F, g::G, inputs) where {F,G}
    count = 0
    first3 = eltype(inputs)[]
    for x in inputs
        a, b = f(x), g(x)
        (a === b || (a isa Tuple && isequal(map(HILO, a), map(HILO, b)))) && continue
        a isa DoubleFloat && isequal(HILO(a), HILO(b)) && continue
        count += 1
        length(first3) < 3 && push!(first3, x)
    end
    return count, first3
end

"""
    maxerr(f, reference, inputs) -> (max, mean, worst input)

Relative error of `f(x)` against `reference(exactbig(x))`, in working units.
"""
function maxerr(f::F, reference::R, inputs) where {F,R}
    worst, total, at = 0.0, 0.0, first(inputs)
    for x in inputs
        e = relerr(f(x), reference(exactbig(x)))
        total += e
        e > worst && ((worst, at) = (e, x))
    end
    return worst, total / length(inputs), at
end
