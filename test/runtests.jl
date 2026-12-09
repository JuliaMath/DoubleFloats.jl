using DoubleFloats, LinearAlgebra
using GenericLinearAlgebra, GenericSchur, SpecialFunctions
using Quadmath
using Test

using Base: IEEEFloat

using Printf
using Random

include("support/constants.jl")
include("support/reference.jl")
include("support/canonical.jl")
include("support/reference_kernels.jl")
include("support/splitmix.jl")
include("support/selftest.jl")

include("golden.jl")
include("layering.jl")
include("quality.jl")
include("conformance.jl")
include("routes.jl")
include("contraction.jl")
include("generated32.jl")
include("eft32.jl")
include("pair32.jl")
include("devicecheck.jl")
include("tripwire.jl")

include("unit/specialvalues.jl")
include("unit/deprecated.jl")
include("unit/construct.jl")
include("unit/compare.jl")
include("unit/promote.jl")

include("unit/prearith.jl")
include("unit/arithmetic.jl")
include("unit/guarded_kernels.jl")
include("unit/fma.jl")
include("unit/modrem.jl")
include("unit/functions.jl")
include("unit/trigpi.jl")

include("gpu32/complex_atan.jl")
@testset "Complex GPUDouble32 atan" begin
    cases = GPUComplexAtanTests.atan_cases()
    GPUComplexAtanTests.check_atan(cases, atan.(cases))
    GPUComplexAtanTests.check_atan_flush(cases)
end

module RealPowerTests
include("gpu32/power.jl")
assess_power(2_000)
end
include("unit/explog_boundaries.jl")
include("unit/elementary_fast_paths.jl")
include("unit/double32_fast_paths.jl")
include("unit/simd_elementary.jl")
include("unit/matmul.jl")
include("unit/complex.jl")

include("unit/linearalgebra.jl")
include("unit/eigen.jl")
include("unit/matrixfunctions.jl")
include("unit/special_functions.jl")

include("unit/concrete_accuracy.jl")
include("unit/function_accuracy.jl")

include("unit/coverage.jl")
include("unit/op_.jl")

include("unit/string.jl")
include("unit/parse.jl")

include("unit/legacy.jl")
