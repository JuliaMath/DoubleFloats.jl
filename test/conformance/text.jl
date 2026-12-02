# Decimal text preserves normalized finite values and the sign of zero.
# Text can identify NaN without encoding a payload or a stored low zero sign.
function textcases(::Type{T}) where {T}
    F = wordof(T)
    rng = SplitMix64(0x7e87 + sizeof(F))
    xs = ordervalues(T)
    tiny = nextfloat(zero(F))
    append!(xs, (T(tiny), T(-tiny), T(prevfloat(floatmin(F))), floatmax(T), -floatmax(T),
        T(floatmax(F), tiny), T(-floatmax(F), tiny), T(one(F), tiny), T(one(F), -tiny),
        T(F(0.1)), T(one(F), -zero(F))))
    for gap in (precision(F), 2precision(F), 100, 200)
        low = ldexp(one(F), -gap)
        push!(xs, T(one(F), low), T(-one(F), low), T(one(F), -low))
    end
    for _ in 1:80
        hi = F(1 + unitfloat!(rng))
        lo = F(unitfloat!(rng) - 0.5) * eps(hi)
        push!(xs, T(hi, lo), T(-hi, lo))
    end
    emin, emax = exponent(floatmin(F)), exponent(floatmax(F))
    for _ in 1:100
        e = emin + Int(next!(rng) % (emax - emin + 1))
        hi = ldexp(F(1 + unitfloat!(rng)), e)
        isfinite(hi) || continue
        gap = Int(next!(rng) % (e - emin + 1))
        lo = ldexp(F(unitfloat!(rng) - 0.5) * eps(hi), -gap)
        push!(xs, T(hi, lo), T(-hi, lo))
    end
    return xs
end

function textvalue_matches(x::DoubleFloat, restored::DoubleFloat)
    return !isfinite(x) || (iszero(LO(x)) && signbit(LO(x))) ? isequal(x, restored) : x === restored
end

@testset "text exchange" begin
    for T in CONFORMANCE_TYPES
        n = typename(T)
        xs = textcases(T)
        property("text/string round trips/" * n) do
            all(x -> textvalue_matches(x, parse(T, string(x))), xs)
        end
        property("text/repr round trips/" * n) do
            all(x -> textvalue_matches(x, Core.eval(@__MODULE__, Meta.parse(repr(x)))), xs)
        end
        property("text/word constructors round trip/" * n) do
            all(xs) do x
                restored = Core.eval(@__MODULE__, Meta.parse(stringtyped(x)))
                isfinite(x) ? restored === x : isequal(restored, x)
            end
        end
        property("text/digit length is bounded/" * n) do
            F = wordof(T)
            lattice_bits = precision(F) - 1 - exponent(floatmin(F))
            # Every finite pair is an integer multiple of 2^-lattice_bits.
            maximum_digits = 1 + ceil(Int, (exponent(floatmax(F)) + 1) * log10(2) + lattice_bits)
            all(x -> length(DoubleFloats._shortest(x).digits) <= maximum_digits, xs)
        end
    end
end
