module CUDAArithmeticTests

using CUDA, DoubleFloats, Test

include("../support/splitmix.jl")
include("../golden/subjects.jl")

function arithmetic_kernel!(out, x, y, op::F) where {F}
    i = (blockIdx().x - 1) * blockDim().x + threadIdx().x
    if i <= length(out)
        @inbounds out[i] = op(x[i], y[i])
    end
    return nothing
end

function same_words(host, device)
    # As in the corpus, the payload and sign of a NaN high word may vary.
    return LO(host) === LO(device) && (HI(host) === HI(device) || (isnan(HI(host)) && isnan(HI(device))))
end

@testset "Double32 multiplication and division on CUDA" begin
    x = scalarinputs(Double32)
    devx = CuArray(x)
    out = similar(devx)
    for (op, y) in ((*, reverse(x)), (/, circshift(x, 1)))
        @testset "$op" begin
            devy = CuArray(y)
            @cuda threads=128 blocks=cld(length(x), 128) arithmetic_kernel!(out, devx, devy, op)
            @test all(same_words.(op.(x, y), Array(out)))
        end
    end
end

end # module
