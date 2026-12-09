# The mathematical quotient is an integer derived from the exact value of
# each pair. Rounding the floating-point division first can cross an integer.

function remainder_operands(::Type{T}) where {T}
    F = wordof(T)
    p = precision(F)
    g = SplitMix64(0x44a1 + sizeof(F))
    tiny = nextfloat(zero(F))
    cases = Tuple{T,T}[
        (T(3, tiny), one(T)), (T(3, -tiny), one(T)),
        (T(ldexp(one(F), p), -eps(F)), T(0.5)),
        (T(floatmax(F)), T(floatmin(F))),
        (T(1, eps(F)/8), T(nextfloat(floatmin(F)))),
    ]
    if 2p < exponent(floatmax(F))
        push!(cases, (T(ldexp(one(F), 2p), eps(F)/8), T(0.75)))
    end
    for _ in 1:200
        a = F(1 + unitfloat!(g))
        b = F(0.5 + unitfloat!(g))
        x = T(a, F(unitfloat!(g) - 0.5) * eps(a))
        y = T(b, F(unitfloat!(g) - 0.5) * eps(b))
        push!(cases, (x, y), (x * 13, x))
    end
    grid = filter(x -> isfinite(x) && !iszero(x), arithgrid(T))
    for _ in 1:200
        i = 1 + Int(next!(g) % length(grid))
        j = 1 + Int(next!(g) % length(grid))
        push!(cases, (grid[i], grid[j]))
    end
    signed = ((sx*x, sy*y) for (x, y) in cases for sx in (1, -1), sy in (1, -1))
    return (args for (x, y) in signed for args in ((x, y), (x, HI(y)), (HI(x), y)))
end

function remainder_agrees(z::T, r, x::T, y::T, mode) where {T}
    negative = signbit(mode === RoundToZero ? x : y)
    if iszero(r)
        return iszero(z) && signbit(z) == negative
    end
    target = T(r)
    # The rounded pair may land on the magnitude of the divisor. In that
    # case the contract still requires the remainder to stay inside it.
    return abs(target) == abs(y) ? abs(z) < abs(y) && signbit(z) == negative : z === target
end

remainder_matches(z::DoubleFloat, w::Float64) = isnan(w) ? isnan(z) : isequal(Float64(HI(z)), w) && iszero(LO(z))
remainder_matches(z::Tuple, w::Tuple) = all(splat(remainder_matches), zip(z, w))
remainder_matches(z, w) = false

function remainder_special_reference(f, x, y)
    # Match the signed-zero and non-finite conventions of Julia 1.13
    # independently of the Julia version running the test.
    if !isfinite(x) || isnan(y) || iszero(y)
        q = r = NaN
    elseif isinf(y)
        q = copysign(0.0, y)
        r = x
    else
        r = if f === fld || f === mod || f === fldmod
            copysign(0.0, y)
        elseif f === cld
            copysign(0.0, -y)
        else
            x
        end
        q = (x - r) / y
    end
    return f === rem || f === mod ? r : f === divrem || f === fldmod ? (q, r) : q
end

@testset "exact division quotients and remainders" begin
    @testset "Double64 near an integer quotient" begin
        tiny = nextfloat(0.0)
        y = one(Double64)
        x = Double64(3.0, -tiny)
        @test div(x, y) === Double64(2)
        @test div(-x, y) === Double64(-2)
        @test rem(x, y) === Double64(1.0, -tiny)
        @test mod(-x, y) === Double64(tiny)

        x = Double64(-1.0, tiny)
        @test rem(x, -y) === x
        @test mod(x, -y) === x
        @test rem(x, y) === x
        @test mod(x, y) === Double64(tiny)
        @test rem(Double64(0.75, -0.0), y) === Double64(0.75)
    end

    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)
        property("arith/mod and rem are exact/" * name) do
            # An explicit boundary where nearest rounding alone can return y.
            tiny = T(nextfloat(zero(F)))
            y = T(one(F), eps(F)/4)
            below_y = T(HI(y), prevfloat(LO(y)))
            mod(-tiny, y) === below_y || return false
            all(remainder_operands(T)) do (x, y)
                a, b = exact(x), exact(y)
                tq, fq = div(a, b, RoundToZero), div(a, b, RoundDown)
                remainder_agrees(rem(x, y), a - tq*b, T(x), T(y), RoundToZero) &&
                    remainder_agrees(mod(x, y), a - fq*b, T(x), T(y), RoundDown)
            end
        end
        property("arith/div, fld, cld are exact/" * name) do
            all(remainder_operands(T)) do (x, y)
                a, b = exact(x), exact(y)
                all(((f, mode),) -> f(x, y) == T(div(a, b, mode)),
                    ((div, RoundToZero), (fld, RoundDown), (cld, RoundUp))) &&
                    divrem(x, y) === (div(x, y), rem(x, y)) &&
                    fldmod(x, y) === (fld(x, y), mod(x, y))
            end
        end
        property("arith/quotient and remainder special values/" * name) do
            values = (0.0, -0.0, 2.0, -2.0, Inf, -Inf, NaN)
            all((div, fld, cld, rem, mod, divrem, fldmod)) do f
                all(Iterators.product(values, values)) do (x, y)
                    isfinite(x) && isfinite(y) && !iszero(x) && !iszero(y) && return true
                    remainder_matches(f(T(x), T(y)), remainder_special_reference(f, x, y))
                end
            end
        end
    end
end
