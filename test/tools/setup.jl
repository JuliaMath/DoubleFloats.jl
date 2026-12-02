# julia test/tools/setup.jl ENV
#
# An environment with this checkout developed and the test dependencies.
using Pkg
isempty(ARGS) && error("usage: julia test/tools/setup.jl ENV")
Pkg.activate(ARGS[1])
Pkg.develop(path = normpath(joinpath(@__DIR__, "..", "..")))
Pkg.add(["Quadmath", "ExplicitImports", "GenericLinearAlgebra", "GenericSchur", "SpecialFunctions"])
println("ready: julia --project=", abspath(ARGS[1]), " test/tools/conformance.jl")
