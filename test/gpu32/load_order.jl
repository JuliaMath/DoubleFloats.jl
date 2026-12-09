using DoubleFloats, Test

const HOST_CALLS = ((acosh, Tuple{Double32}), (asech, Tuple{Double32}), (atan, Tuple{Complex{Double32}}))
const HOST_METHODS = map(((f, types),) -> which(f, types), HOST_CALLS)

@test Base.get_extension(DoubleFloats, :DoubleFloatsCUDAExt) === nothing

using CUDA

@testset "CUDA loaded after DoubleFloats" begin
    @test Base.get_extension(DoubleFloats, :DoubleFloatsCUDAExt) !== nothing
    @test map(((f, types),) -> which(f, types), HOST_CALLS) === HOST_METHODS
    @test_throws DomainError acosh(Double32(0))
    @test_throws DomainError asech(Double32(-1))
end
