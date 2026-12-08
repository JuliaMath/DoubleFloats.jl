# Other parts of the Base contract touched in Stage 1.

mutable struct _PolarDraws <: Random.AbstractRNG
    draws::NTuple{4,UInt16}
    index::Int
end

function Random.rand(rng::_PolarDraws, ::Type{UInt16})
    rng.index += 1
    return rng.draws[rng.index] << 5
end

@testset "Double16 normal samples near the center of the polar disk" begin
    for (head, low, squared_radius_exponent) in ((1025, 0, -19), (1024, 1, -41))
        rng = _PolarDraws((UInt16(head), UInt16(low), UInt16(head), UInt16(low)), 0)
        result = randn(rng, Double16)
        @test isfinite(result)
        @test rng.index == 4
        reference = sqrt(-2 * log(ldexp(BigFloat(1), squared_radius_exponent)))
        @test isapprox(BigFloat(result), reference; rtol = 0x1p-20)
    end
end

@testset "approximation and random numbers" begin
    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)

        property("misc/stepping returns normalized pairs at zero and the subnormal boundary/" * name) do
            tiny = nextfloat(zero(F))
            all((zero(T), -zero(T))) do z
                nextfloat(z) === T(tiny) && nextfloat(z, 1) === T(tiny) &&
                    prevfloat(z) === T(-tiny) && prevfloat(z, 1) === T(-tiny) &&
                    nextfloat(z, 0) === z && prevfloat(z, 0) === z &&
                    nextfloat(z, -1) === T(-tiny) && prevfloat(z, -1) === T(tiny) &&
                    BigFloat(nextfloat(z)) == BigFloat(tiny)
            end && nextfloat(T(prevfloat(floatmin(F)))) === T(floatmin(F)) &&
                prevfloat(T(floatmin(F))) === T(prevfloat(floatmin(F)))
        end
        property("misc/isapprox with keywords, same type/" * name) do
            isapprox(T(1), T(1) + T(F(1e-3)); rtol = 1e-2) && !isapprox(T(1), T(2); atol = 0.5)
        end
        property("misc/isapprox with keywords, mixed types/" * name) do
            isapprox(T(1), F(1); rtol = 1e-3) && isapprox(F(1), T(1); atol = 1e-3) && isapprox(T(1), 1; rtol = 1e-3)
        end
        property("misc/isapprox default tolerance/" * name) do
            isapprox(T(1), T(1) + eps(T)) && !isapprox(T(1), T(1) + sqrt(sqrt(eps(T))))
        end
        property("misc/isapprox with NaN/" * name) do
            !isapprox(T(F(NaN)), T(F(NaN))) && isapprox(T(F(NaN)), T(F(NaN)); nans = true)
        end
        property("misc/rand is in the unit interval/" * name) do
            v = rand(Random.Xoshiro(1), T, 200)
            all(x -> 0 <= x < 1, v) && all(x -> HI(x) + LO(x) == HI(x), v)
        end
        property("misc/rand fills the low word/" * name) do
            any(x -> !iszero(LO(x)), rand(Random.Xoshiro(1), T, 200))
        end
        property("misc/rand accepts any generator/" * name) do
            rand(Random.Xoshiro(1), T) isa T &&
                rand(Random.MersenneTwister(1), T) isa T &&
                rand(Random.Xoshiro(1), T) == rand(Random.Xoshiro(1), T)
        end
        property("misc/rand is uniform on its grid/" * name) do
            p = precision(F)
            v = rand(Random.Xoshiro(7), T, 100_000)
            grid = all(x -> isinteger(exact(x) * big(2)^(2p)), v)
            m = Float64(sum(exact, v) / length(v))
            var = Float64(sum(x -> (exact(x) - 1 // 2)^2, v) / length(v))
            # five standard errors of the mean (sd 1/sqrt(12)) and of the variance (sd about 0.075)
            grid && abs(m - 0.5) < 5 * 0.2887 / sqrt(1e5) && abs(var - 1 / 12) < 5 * 0.0745 / sqrt(1e5)
        end
        property("misc/rand fills arrays and complex values/" * name) do
            a = rand(Random.Xoshiro(1), T, 3)
            b = Vector{T}(undef, 4)
            Random.rand!(Random.Xoshiro(1), b)
            a isa Vector{T} && all(x -> 0 <= x < 1, b) && rand(Random.Xoshiro(1), Complex{T}) isa Complex{T} &&
                length(DoubleFloats.randpm(Random.Xoshiro(1), T, 5)) == 5 &&
                DoubleFloats.randpm(Random.MersenneTwister(1), Complex{T}) isa Complex{T} &&
                all(x -> -1 < x < 1, DoubleFloats.randpm(T, 50))
        end
        property("misc/randn/" * name) do
            randn(Random.Xoshiro(1), T) isa T && isfinite(randn(Random.Xoshiro(2), T))
        end
        property("misc/randpm accepts any generator/" * name) do
            DoubleFloats.randpm(Random.Xoshiro(1), T) isa T
        end
        property("misc/csc and sec are Base methods/" * name) do
            x = T(F(0.5))
            which(csc, Tuple{T}).module === DoubleFloats && which(sec, Tuple{T}).module === DoubleFloats
        end
        property("misc/DomainError carries the value and a message/" * name) do
            # For Double32 and Double16 the function is computed in Double64 and
            # the error carries the value in that type: equal, not identical.
            caught(f, x) = try
                f(x)
                nothing
            catch err
                err
            end
            all(((f, x),) -> (e = caught(f, x); e isa DomainError && e.val == x && e.msg isa String && !isempty(e.msg)),
                ((sin, T(F(Inf))), (tan, T(F(-Inf))), (acosh, T(F(0.5))), (atanh, T(F(2))), (asech, T(F(2))), (acoth, T(F(0.5)))))
        end
        property("misc/clamp/" * name) do
            clamp(T(5), T(1), T(2)) == 2 && clamp(T(5), 1, 2) == 2
        end
    end
    property("misc/@via_df32 returns Float32 for one, two, and three arrays") do
        a = Float32[1, 2]
        eltype(@via_df32(sqrt, a)) === Float32 &&
            eltype(@via_df32(+, a, a)) === Float32 &&
            eltype(@via_df32(fma, a, a, a)) === Float32
    end
    property("misc/@via_df64 returns Float64 for one, two, and three arrays") do
        a = [1.0, 2.0]
        eltype(@via_df64(sqrt, a)) === Float64 &&
            eltype(@via_df64(+, a, a)) === Float64 &&
            eltype(@via_df64(fma, a, a, a)) === Float64
    end
    property("misc/no public function changes BigFloat precision") do
        before = precision(BigFloat)
        string(Double64(1) / 3)
        Double64(big(1) / 3)
        exp(Double64(1))
        precision(BigFloat) == before
    end
end
