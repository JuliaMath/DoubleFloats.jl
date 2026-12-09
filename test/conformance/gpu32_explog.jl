module GPUExpLogConformance

using DoubleFloats, Test, TOML
using ..Main: SplitMix64, next!, unitfloat!
include("../words/fixtures.jl")

function bigwords(x::GPUDouble32)
    h, l = HILO(x)
    return isfinite(h) ? BigFloat(exactword(h) + exactword(l); precision = 256) : BigFloat(h)
end

@testset "Float32-only exponentials and logarithms" begin
    T = GPUDouble32
    table = TOML.parsefile(joinpath(@__DIR__, "..", "gpu32", "specials.toml"))
    for (name, cases) in table
        f = getproperty(Base, Symbol(name))
        @testset "$name specials" for (x, want) in cases
            got, expected = f(parse(T, x)), parse(T, want)
            @test isnan(expected) ? isnan(got) && LO(got) === 0f0 : HILO(got) === HILO(expected)
        end
    end

    rng = SplitMix64(0xe812)
    unit = BigFloat(Float32(0x1p-46))
    flushed = get_zero_subnormals()
    lattice = BigFloat(exactword(flushed ? floatmin(Float32) : nextfloat(0f0)))
    limit = bigwords(DoubleFloats.floatmin_full(T, flushed ? :flush : :gradual))
    for (f, left, right) in ((exp, -105, 89), (exp2, -150, 128), (exp10, -45, 39), (expm1, -20, 80),
            (log, 0.01, 4), (log2, 0.01, 4), (log10, 0.01, 4), (log1p, -0.99, 4))
        worst = 0.0
        @testset "$f reference" begin
            cases = [begin
                h = Float32(left + (right-left) * unitfloat!(rng))
                T(h, Float32((unitfloat!(rng)-0.5) * eps(h) / 2))
            end for _ in 1:10_000]
            if f in (log, log2, log10)
                append!(cases, (T(1f0, Float32(s) * ldexp(1f0, -e)) for s in (-1, 1) for e in (25, 36, 60, 100, 149)))
                append!(cases, T[reinterpret(Float32, 0x1 % UInt32), reinterpret(Float32, 0x007fffff)])
            elseif f === log1p
                push!(cases, T(-1f0, reinterpret(Float32, 0x1 % UInt32)))
            end
            for x in cases
                want = f(bigwords(x))
                got = f(x)
                if abs(want) >= BigFloat(Float32(0x1.fffffep127)) + BigFloat(Float32(0x1p103))
                    @test isinf(got) && signbit(got) == signbit(want) && LO(got) === 0f0
                else
                    error = abs(bigwords(got) - want)
                    if abs(want) >= limit
                        worst = max(worst, Float64(error / (abs(want) * unit)))
                        @test error <= DoubleFloats._ELEMENTARY_FORWARD_LIMIT * abs(want) * unit
                    else
                        @test error <= 4 * lattice
                    end
                end
            end
            @info "Float32-word forward maximum" f worst
        end
    end
end

end # module
