# julia --project=ENV test/gpu32/trigpi.jl [samples per band] [flush]
include("trig.jl")

function check_scaled_trig(samples)
    rng = SplitMix64(0x32f60)
    setprecision(BigFloat, 512) do
        for band in (:dense, :wide, :pole)
            worst = zeros(3)
            for _ in 1:samples
                h = band === :dense ? Float32(16 * unitfloat!(rng) - 8) :
                    band === :wide ? ldexp(Float32(1 + 0.99 * unitfloat!(rng)), 24 + Int(next!(rng) % UInt64(103))) :
                    Float32(Int(next!(rng) % UInt64(4096)) - 2048) / 2
                l = Float32((unitfloat!(rng) - 0.5) * Float64(eps(h)))
                if band !== :dense
                    l = ldexp(l, -Int(next!(rng) % UInt64(128)))
                end
                x = GPUDouble32(h, l)
                a, b = HILO(x)
                exact_x = scaled_bigword(a) + scaled_bigword(b)
                if isinteger(2 * exact_x)
                    s, c = sincospi(x)
                    @test abs(s) == (isinteger(exact_x) ? zero(x) : one(x))
                    @test abs(c) == (isinteger(exact_x) ? one(x) : zero(x))
                    continue
                end
                r = rem(exact_x, BigFloat(2))
                angle = r * BigFloat(pi)
                s, c = sincospi(x)
                for (i, result, reference) in ((1, s, sin(angle)), (2, c, cos(angle)), (3, tanpi(x), tan(angle)))
                    worst[i] = max(worst[i], check_value(result, reference))
                end
            end
            println((band, samples, worst...))
            @test maximum(worst) <= 2.225
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    @assert Base.set_zero_subnormals("flush" in ARGS)
    @testset "Float32 pi-scaled trigonometry" begin
        check_scaled_trig(isempty(ARGS) ? 10_000 : parse(Int, first(ARGS)))
        @test isequal(HI(sinpi(GPUDouble32(-0f0))), -0f0)
        @test HI(tanpi(GPUDouble32(1.5f0))) == -Inf32
        @test all(isnan, sincospi(GPUDouble32(Inf32)))
    end
end
