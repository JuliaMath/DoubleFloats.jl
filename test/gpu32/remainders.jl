function exact_remainders_kernel!(out, cases)
    i = threadIdx().x
    @inbounds begin
        x, y = cases[i]
        q, r = divrem(x, y)
        f, m = fldmod(x, y)
        out[i] = (q, r, f, m)
    end
    return nothing
end

@testset "Double32 exact remainders on CUDA" begin
    tiny = nextfloat(0f0)
    cases = [
        (Double32(3f0, -tiny), Double32(1)),
        (Double32(-tiny), Double32(1f0, eps(Float32) / 4)),
        (Double32(floatmax(Float32)), Double32(nextfloat(floatmin(Float32)))),
        (Double32(floatmax(Float32)), Double32(tiny)),
        (Double32(830 // 17), Double32(-71 // 7)),
        (Double32(830 // 17), Double32(17 // 7)),
        (Double32(-0f0), Double32(2)),
        (Double32(-2), Double32(Inf)),
    ]
    reference = [(divrem(x, y)..., fldmod(x, y)...) for (x, y) in cases]
    input = CuArray(cases)
    output = CuArray{NTuple{4,Double32}}(undef, length(cases))
    @cuda threads=length(cases) exact_remainders_kernel!(output, input)
    @test all(map(===, Array(output), reference))
end
