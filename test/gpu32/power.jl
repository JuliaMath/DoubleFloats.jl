# julia --project=ENV test/gpu32/power.jl [samples per class] [flush]
include("trig.jl")
using TOML

power_exact(x) = sum(scaled_bigword, HILO(x))
power_pair(x) = GPUDouble32(Double32(x))

function power_error(result, reference)
    got = power_exact(result)
    isequal(got, reference) && return 0.0

    # Compare both classes at the permitted boundary and use the packed
    # reference on the finite plateau.
    limit = ldexp(BigFloat(1), 128) - ldexp(BigFloat(1), 103)
    maximum = power_exact(floatmax(GPUDouble32))
    midzero = ldexp(BigFloat(1), -150)
    delta = 2midzero
    magnitude = abs(reference)
    if magnitude >= limit * (1 + 8UNIT)
        return isinf(got) && signbit(got) == signbit(reference) ? 0.0 : Inf
    elseif isinf(got)
        return magnitude >= limit * (1 - 8UNIT) && signbit(got) == signbit(reference) ? 0.0 : Inf
    elseif magnitude < midzero * (1 - 8UNIT)
        return iszero(got) ? 0.0 : Inf
    elseif magnitude <= midzero * (1 + 8UNIT) && abs(got) in (zero(delta), delta)
        return 0.0
    end
    want = copysign(min(magnitude, maximum), reference)
    mode = Base.get_zero_subnormals() ? :flush : :gradual
    quantum = mode === :flush ? BigFloat(floatmin(Float32)) : delta
    error = max(abs(got - want) - quantum / 2, zero(BigFloat))
    return Float64(error / (abs(want) * UNIT))
end

function power_inputs(rng, region)
    h = Float32(1.25 + 0.5 * unitfloat!(rng))
    l = Float32((unitfloat!(rng) - 0.5) * Float64(eps(h)))
    if region === :near_one
        h = 1f0
        l = ldexp(copysign(Float32(1 + unitfloat!(rng)), l), -25 - Int(next!(rng) % UInt64(96)))
    elseif region === :wide
        shift = Int(next!(rng) % UInt64(216)) - 108
        h, l = ldexp(h, shift), ldexp(l, shift)
    end
    x = GPUDouble32(h, l)
    cut = region === :overflow ? log2(ldexp(BigFloat(1), 128) - ldexp(BigFloat(1), 103)) :
          region === :underflow ? BigFloat(-150) : nothing
    z = if cut !== nothing
        cut + ldexp(BigFloat(2 * unitfloat!(rng) - 1), -Int(next!(rng) % UInt64(61)))
    elseif region === :subnormal
        BigFloat(-126 + (2 * unitfloat!(rng) - 1))
    elseif region === :subnormal_base
        h = reinterpret(Float32, UInt32(next!(rng) & 0x007fffff) | UInt32(1))
        x = GPUDouble32(h)
        BigFloat(276 * unitfloat!(rng) - 149)
    else
        BigFloat(276 * unitfloat!(rng) - 149)
    end
    bx = power_exact(x)
    return x, power_pair(z / log2(bx))
end

function assess_power(samples)
    rng = SplitMix64(0xf70a)
    setprecision(BigFloat, 640) do
        @testset "Three-word real power" begin
            for region in (:dense, :near_one, :wide, :overflow, :underflow, :subnormal, :subnormal_base)
                worst = 0.0
                for _ in 1:samples
                    x, y = power_inputs(rng, region)
                    want = exp2(power_exact(y) * log2(power_exact(x)))
                    got = x^y
                    worst = max(worst, power_error(got, want))
                end
                @show region samples worst
                @test worst <= 2.225
            end
            for e in (-149, -127, -126, -102, -78, -25)
                l = e < -126 ? reinterpret(Float32, UInt32(1) << (e + 149)) : ldexp(1f0, e)
                for s in (-1f0, 1f0)
                    x = DF.unsafe_gpudouble(1f0, copysign(l, s))
                    y = GPUDouble32(ldexp(1f0, min(127, -e)))
                    @test power_error(x^y, exp2(power_exact(y) * log2(power_exact(x)))) <= 2.225
                end
            end
            for n in -20:20, h in (-1.125f0, -0.875f0, 0.875f0, 1.125f0)
                x = GPUDouble32(h)
                bx = power_exact(x)
                product = foldl(*, Iterators.repeated(n < 0 ? inv(bx) : bx, abs(n)); init = one(bx))
                @test power_error(x^GPUDouble32(n), product) <= 2.225
                if abs(n) <= 3
                    repeated = foldl(*, Iterators.repeated(n < 0 ? inv(x) : x, abs(n)); init = one(x))
                    @test abs(power_exact(x^GPUDouble32(n)) - power_exact(repeated)) <=
                        2.225 * UNIT * abs(power_exact(repeated))
                end
            end
            @test isnan(GPUDouble32(-2)^GPUDouble32(reinterpret(Float32, 0x00000001)))
            for (base, cases) in TOML.parsefile(joinpath(@__DIR__, "power_specials.toml")), (y, want) in cases
                @test HILO(parse(GPUDouble32, base)^parse(GPUDouble32, y)) === HILO(parse(GPUDouble32, want))
            end
            @test DoubleFloats.guarantee(^, GPUDouble32).bound == 2.225
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    @assert Base.set_zero_subnormals("flush" in ARGS)
    assess_power(isempty(ARGS) ? 10_000 : parse(Int, first(ARGS)))
end
