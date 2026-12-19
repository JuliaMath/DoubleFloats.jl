# Every result is stored in the documented form: a zero low word for an
# infinity or a NaN, and `hi == RN(hi + lo)` otherwise.

const CANONICAL_UNARY = (exp, exp2, exp10, expm1, log, log2, log10, log1p, sqrt, cbrt, sin, cos, tan, csc, sec,
    cot, sinpi, cospi, asin, acos, atan, acsc, asec, acot, sinh, cosh, tanh, csch, sech, coth, asinh, acosh,
    atanh, acsch, asech, acoth, abs, -, inv, floor, ceil, round, trunc, nextfloat, prevfloat, square, cube,
    sincos, significand)
const CANONICAL_BINARY = (+, -, *, /, ^, hypot, atan, mod, rem, min, max, copysign)

# The value, or `nothing` where the call throws.
canonical_attempt(f, args...) =
    try
        f(args...)
    catch
        nothing
    end

@testset "canonical stored form" begin
    for T in CONFORMANCE_TYPES
        name = typename(T)
        xs = special_arguments(T)
        for f in CANONICAL_UNARY
            property("canonical/" * string(f) * "/" * name) do
                all(x -> iscanonical(canonical_attempt(f, x)), xs)
            end
        end
        for f in CANONICAL_BINARY
            property("canonical/" * string(f) * "2/" * name) do
                all(x -> all(y -> iscanonical(canonical_attempt(f, x, y)), xs), xs)
            end
        end
        property("canonical/from Float128/" * name) do
            all(q -> iscanonical(T(q)), (Float128(Inf), -Float128(Inf), Float128(NaN), Float128(1e300) * 1e300,
                -Float128(1e300), Float128(1e300), Float128(pi)))
        end
    end
end
