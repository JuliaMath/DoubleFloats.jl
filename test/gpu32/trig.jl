# julia --project=ENV test/gpu32/trig.jl [samples per band] [flush]
using DoubleFloats, Test

include("../support/reference.jl")
include("../support/splitmix.jl")

const DF = DoubleFloats
const UNIT = workingunit(GPUDouble32)

function scaled_bigword(x::Float32)
    if issubnormal(x)
        y = ldexp(BigFloat(reinterpret(UInt32, abs(x))), -149)
        return signbit(x) ? -y : y
    end
    return BigFloat(x)
end

function oracle(h, l, pi2)
    x = scaled_bigword(h) + scaled_bigword(l)
    n = round(BigInt, x / pi2)
    return Int(mod(n, 4)), x - n * pi2, x
end

function inputs(rng, band)
    h = if band === :cody_waite
        Float32(0.25 + 2047.5 * unitfloat!(rng))
    else
        ldexp(Float32(1.0 + 0.9999 * unitfloat!(rng)), 12 + Int(next!(rng) % UInt64(115)))
    end
    l = Float32((unitfloat!(rng) - 0.5) * Float64(eps(h)))
    if band === :cody_waite
        l = Float32(round(Float64(l) * 0x1p48) * 0x1p-48)
    elseif iszero(next!(rng) & 0x7)
        l = ldexp(l, -30)
    end
    x = GPUDouble32(h, l)
    return isodd(next!(rng)) ? x : -x
end

function check_value(computed, expected)
    value = BigFloat(computed)
    isequal(value, expected) && return 0.0
    overflow = BigFloat(floatmax(Float32)) + ldexp(BigFloat(1), 103)
    abs(expected) >= overflow && return isinf(value) && signbit(value) == signbit(expected) ? 0.0 : Inf
    mode = Base.get_zero_subnormals() ? :flush : :gradual
    floor = BigFloat(DF.floatmin_full(GPUDouble32, mode))
    if abs(expected) < floor
        delta = mode === :flush ? BigFloat(floatmin(Float32)) : ldexp(BigFloat(1), -149)
        return Float64(abs(value - expected) / (delta + UNIT * abs(expected)))
    end
    return Float64(abs(value - expected) / (UNIT * abs(expected)))
end

function assess(samples)
    rng = SplitMix64(0x32f51)
    setprecision(BigFloat, 768) do
        pi2 = BigFloat(pi) / 2
        for band in (:cody_waite, :payne_hanek)
            accepted = 0
            reduction_error, worst = 0.0, zeros(3)
            while accepted < samples
                x = inputs(rng, band)
                args = HILO(x)
                band === :cody_waite && !DF._gpu32_cw_admits(args...) && continue
                k, (rh, rl), e = DF._gpu32_reduce(args...)
                q, r, exact_x = oracle(args..., pi2)
                k == q || error("quadrant mismatch: $(args), $k, $q")
                wanted = abs(r)
                converted = ldexp(scaled_bigword(rh) + scaled_bigword(rl), e)
                err = Float64(abs(converted - r) / (UNIT * wanted))
                reduction_error = max(reduction_error, err)
                got = sincos(x)
                for (j, y, target) in ((1, got[1], sin(exact_x)), (2, got[2], cos(exact_x)), (3, tan(x), tan(exact_x)))
                    value = check_value(y, target)
                    if value > worst[j]
                        worst[j] = value
                    end
                end
                accepted += 1
            end
            println((band, accepted, reduction_error, worst...))
            @test reduction_error <= DF._ELEMENTARY_FORWARD_LIMIT
            @test maximum(worst) <= DF._ELEMENTARY_FORWARD_LIMIT
        end
        for power in -149:127
            h = power < -126 ? reinterpret(Float32, UInt32(1) << (power + 149)) : ldexp(1f0, power)
            for (a, b) in ((h, 0f0), (-h, 0f0))
                k, (rh, rl), e = DF._gpu32_reduce(a, b)
                q, r, _ = oracle(a, b, pi2)
                @test k == q
                @test abs(ldexp(scaled_bigword(rh) + scaled_bigword(rl), e) - r) <= 2.225 * UNIT * abs(r)
            end
        end
        for j in 1:1303
            x = round(BigFloat(j) * pi2 * 0x1p48) / 0x1p48
            h = Float32(x)
            l = Float32(x - BigFloat(h))
            k, (rh, rl), e = DF._gpu32_reduce(h, l)
            q, r, _ = oracle(h, l, pi2)
            @test k == q
            @test abs(ldexp(scaled_bigword(rh) + scaled_bigword(rl), e) - r) <= 2.225 * UNIT * abs(r)
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    @assert Base.set_zero_subnormals("flush" in ARGS)
    @testset "Float32 trigonometric reduction" begin
        assess(isempty(ARGS) ? 10_000 : parse(Int, first(ARGS)))
        @test isequal(HI(sin(GPUDouble32(-0f0))), -0f0)
        @test isequal(HI(tan(GPUDouble32(-0f0))), -0f0)
        @test cos(GPUDouble32(-0f0)) == one(GPUDouble32)
        @test all(isnan, sincos(GPUDouble32(Inf32)))
    end
end
