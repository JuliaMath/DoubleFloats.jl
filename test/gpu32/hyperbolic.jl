# julia --project=ENV test/gpu32/hyperbolic.jl [samples per band] [flush]
include("trig.jl")

const HYPERBOLIC = (sinh, cosh, tanh, asinh, acosh, atanh, acsch, asech, acoth, csch, sech, coth)
const RECIPROCAL_CIRCULAR = (csc, sec, cot)

function check_hyperbolic(samples)
    rng = SplitMix64(0x3279a)
    setprecision(BigFloat, 512) do
        for band in (:dense, :wide, :endpoint, :shoulder)
            worst = zeros(length(HYPERBOLIC) + length(RECIPROCAL_CIRCULAR))
            for _ in 1:samples
                h = band === :dense ? Float32(4 * unitfloat!(rng)) :
                    band === :wide ? ldexp(Float32(1 + unitfloat!(rng)), Int(next!(rng) % UInt64(250)) - 125) :
                    band === :endpoint ? 1f0 : Float32(85 + 21 * unitfloat!(rng))
                l = Float32((unitfloat!(rng) - 0.5) * Float64(eps(h)))
                band === :endpoint && (l = ldexp(l, -Int(next!(rng) % UInt64(126))))
                x = GPUDouble32(h, l)
                isodd(next!(rng)) && (x = -x)
                a, b = HILO(x)
                bx = scaled_bigword(a) + scaled_bigword(b)
                small, large = abs(bx) < 1, abs(bx) > 1
                bounded = abs(bx) < 120
                nan, infinity = BigFloat(NaN), BigFloat(Inf)
                reference = (
                    bounded ? sinh(bx) : copysign(infinity, bx), bounded ? cosh(bx) : infinity,
                    bounded ? tanh(bx) : sign(bx), asinh(bx),
                    bx >= 1 ? acosh(bx) : nan,
                    small ? atanh(bx) : large ? nan : copysign(infinity, bx),
                    asinh(inv(bx)),
                    0 <= bx <= 1 ? acosh(inv(bx)) : nan,
                    large ? atanh(inv(bx)) : small ? nan : copysign(infinity, bx),
                    bounded ? inv(sinh(bx)) : copysign(BigFloat(0), bx),
                    bounded ? inv(cosh(bx)) : BigFloat(0),
                    bounded ? inv(tanh(bx)) : sign(bx),
                    inv(sin(bx)), inv(cos(bx)), inv(tan(bx)),
                )
                for (i, f) in enumerate((HYPERBOLIC..., RECIPROCAL_CIRCULAR...))
                    worst[i] = max(worst[i], check_value(f(x), reference[i]))
                end
            end
            println((band, samples, worst))
            @test maximum(worst) <= 2.225
        end
    end
end

function check_hyperbolic_cuts()
    setprecision(BigFloat, 512) do
        for (h, l, _) in (DF._GPU32_HYPERBOLIC_OVERFLOW, DF._GPU32_RECIP_HYPERBOLIC_ZERO)
            for low in (prevfloat(l, 2), prevfloat(l), l, nextfloat(l), nextfloat(l, 2))
                for sign in (-1f0, 1f0)
                    x = GPUDouble32(sign * abs(h), sign * (signbit(h) ? -low : low))
                    bx = BigFloat(x)
                    @test check_value(sinh(x), sinh(bx)) <= 2.225
                    @test check_value(cosh(x), cosh(bx)) <= 2.225
                    @test check_value(csch(x), inv(sinh(bx))) <= 2.225
                    @test check_value(sech(x), inv(cosh(bx))) <= 2.225
                end
            end
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    @assert Base.set_zero_subnormals("flush" in ARGS)
    @testset "Float32 hyperbolic and reciprocal functions" begin
        check_hyperbolic_cuts()
        check_hyperbolic(isempty(ARGS) ? 10_000 : parse(Int, first(ARGS)))
        @test isequal(HI(sinh(GPUDouble32(-0f0))), -0f0)
        @test HI(cosh(GPUDouble32(-0f0))) == 1f0
        @test HI(coth(GPUDouble32(-0f0))) == -Inf32
        @test HI(csch(GPUDouble32(-0f0))) == -Inf32
        @test all(isnan(f(GPUDouble32(NaN32))) for f in (HYPERBOLIC..., RECIPROCAL_CIRCULAR...))
    end
end
