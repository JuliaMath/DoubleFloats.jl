module GPUComplexAtanTests

using DoubleFloats, Test

include("../support/splitmix.jl")

function atan_cases()
    T = GPUDouble32
    z(x, y) = complex(T(x), T(y))
    cases = [
        z(x, y) for x in (0.0f0, -0.0f0, 0.25f0, -0.25f0) for
        y in (0.0f0, -0.0f0, 0.5f0, -0.5f0, 1.0f0, -1.0f0, 2.0f0, -2.0f0)
    ]
    append!(
        cases,
        [
            z(1.0f-20, 1.0f0),
            z(1.0f-35, 1.0f0),
            z(-1.0f-35, -1.0f0),
            z(Float32(0x1p-141), T(1.0f0, -Float32(0x1p-38))),
            z(nextfloat(0.0f0), T(1.0f0, -nextfloat(0.0f0))),
            z(-0.0f0, T(1.0f0, nextfloat(0.0f0))),
            z(0.0f0, T(1.0f0, Float32(0x1p-80))),
            z(-0.0f0, T(1.0f0, -Float32(0x1p-80))),
            z(1.0f20, 2.0f20),
            z(-1.0f20, -2.0f20),
            z(floatmax(Float32), floatmax(Float32)),
            z(Inf32, -2.0f0),
            z(-Inf32, 2.0f0),
            z(0.0f0, Inf32),
            z(-0.0f0, -Inf32),
            z(NaN32, 0.0f0),
            z(NaN32, Inf32),
            z(Inf32, NaN32),
            z(0.0f0, NaN32),
        ],
    )
    neighbors(x) = (prevfloat(x), x, nextfloat(x))
    for x in neighbors(Float32(0x1p-26))
        push!(cases, z(x, x / 2.0f0), z(-x / 2.0f0, x))
    end
    for radius in (Float32(0x1p-52), Float32(0x1p-32)), d in neighbors(radius), s in (-1.0f0, 1.0f0)
        push!(cases, z(d, T(1.0f0, s * d)), z(-d / 2.0f0, T(1.0f0, s * d)))
    end
    for x in neighbors(Float32(0x1p60))
        push!(cases, z(x, -x / 2.0f0), z(-x / 2.0f0, x))
    end
    for a in neighbors(Float32(0x1p-102)), b in neighbors(sqrt(Float32(0x1p25)))
        push!(cases, z(-a, b))
    end

    rng = SplitMix64(0x32a7c0)
    signed(x) = isodd(next!(rng)) ? x : -x
    for _ in 1:128
        mantissa() = Float32(1 + unitfloat!(rng))
        wide() = signed(ldexp(mantissa(), Int(next!(rng) % UInt64(272)) - 145))
        near() = signed(ldexp(mantissa(), -Int(next!(rng) % UInt64(122)) - 24))
        push!(
            cases,
            z(signed(Float32(2 * unitfloat!(rng))), signed(Float32(2 * unitfloat!(rng)))),
            z(wide(), wide()),
            z(near(), T(1.0f0, near())),
        )
    end
    return cases
end

atan_reference(cases) = setprecision(BigFloat, 512) do
    [atan(complex(BigFloat(real(z)), BigFloat(imag(z)))) for z in cases]
end

function check_atan(cases, out; reference = atan_reference(cases), flush = false)
    @test length(out) == length(reference)
    tiny = BigFloat(flush ? floatmin(Float32) : nextfloat(0.0f0))
    for (ref, got) in zip(reference, out)
        for (a, b) in ((real(got), real(ref)), (imag(got), imag(ref)))
            if iszero(b) || !isfinite(b)
                @test isequal(HI(a), Float32(b))
            else
                @test abs(BigFloat(a) - b) <= 8 * ldexp(abs(b), -46) + tiny
            end
        end
    end
end

function check_atan_flush(cases)
    previous = Base.get_zero_subnormals()
    try
        Base.set_zero_subnormals(false) || return
        ref = atan_reference(cases)
        Base.set_zero_subnormals(true) || return
        out = atan.(cases)
        Base.set_zero_subnormals(false)
        check_atan(cases, out; reference = ref, flush = true)
    finally
        Base.set_zero_subnormals(previous)
    end
end

end # module
