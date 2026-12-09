# julia --project=ENV test/tools/conformance.jl
#
# The conformance suite alone. Exits with status 1 if a property fails or
# a property listed in broken.txt now holds.
using DoubleFloats, Test, Printf, Random, LinearAlgebra, Quadmath
using Base: IEEEFloat

const TESTDIR = normpath(joinpath(@__DIR__, ".."))
include(joinpath(TESTDIR, "support", "splitmix.jl"))
include(joinpath(TESTDIR, "support", "reference.jl"))
include(joinpath(TESTDIR, "support", "canonical.jl"))
cd(TESTDIR) do
    include(joinpath(TESTDIR, "conformance.jl"))
end
