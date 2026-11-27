# Run a test file with subnormal numbers flushed to zero.
#
#     julia --project=ENV test/support/flushed.jl FILE
#
# The mode belongs to the thread, so the file runs in a process of its own
# with one thread. The file sees `FLUSHED == true`. The process exits with
# status 1 if a test fails.

using Test
using Base: IEEEFloat
include(joinpath(@__DIR__, "splitmix.jl"))

set_zero_subnormals(true) || error("this processor cannot flush subnormal numbers")
const FLUSHED = true
# The mode is on: the least subnormal number, read at run time, is zero.
@assert iszero(Base.inferencebarrier(floatmin(Float32)) * 0.5f0)
include(ARGS[1])
