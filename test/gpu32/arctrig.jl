# julia --project=ENV test/gpu32/arctrig.jl [samples per band] [flush]
include("trig.jl")

function check_inverse_trig(samples)
    rng = SplitMix64(0x32a3c)
    setprecision(BigFloat, 512) do
        for band in (:dense, :wide, :endpoint)
            worst = zeros(7)
            for _ in 1:samples
                h = band === :dense ? Float32(unitfloat!(rng)) :
                    band === :wide ? ldexp(Float32(1 + unitfloat!(rng)), Int(next!(rng) % UInt64(250)) - 125) : 1f0
                l = Float32((unitfloat!(rng) - 0.5) * Float64(eps(h)))
                band === :endpoint && (l = ldexp(l, -Int(next!(rng) % UInt64(126))))
                x = GPUDouble32(h, l)
                y = GPUDouble32(Float32(unitfloat!(rng) - 0.5))
                isodd(next!(rng)) && (x = -x)
                a, b = HILO(x)
                bx = scaled_bigword(a) + scaled_bigword(b)
                by = BigFloat(y)
                small, large = abs(bx) <= 1, abs(bx) >= 1
                reference = (atan(bx), atan(by, bx), small ? asin(bx) : BigFloat(NaN),
                    small ? acos(bx) : BigFloat(NaN), large ? acos(inv(bx)) : BigFloat(NaN),
                    large ? asin(inv(bx)) : BigFloat(NaN), atan(inv(bx)))
                result = (atan(x), atan(y, x), asin(x), acos(x), asec(x), acsc(x), acot(x))
                for i in eachindex(worst)
                    worst[i] = max(worst[i], check_value(result[i], reference[i]))
                end
            end
            println((band, samples, worst))
            @test maximum(worst) <= 2.225
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    @assert Base.set_zero_subnormals("flush" in ARGS)
    @testset "Float32 inverse trigonometry" begin
        check_inverse_trig(isempty(ARGS) ? 10_000 : parse(Int, first(ARGS)))
        for y in (-Inf32, -0f0, 0f0, Inf32), x in (-Inf32, -0f0, 0f0, Inf32)
            @test isequal(Float32(atan(GPUDouble32(y), GPUDouble32(x))), atan(y, x))
        end
    end
end
