# Word suites: the error-free transformations in both underflow modes.

const FLUSHED = false
include("words/eft_cases.jl")

@testset "error-free transformations, subnormals flushed (child process)" begin
    script = joinpath(@__DIR__, "support", "flushed.jl")
    file = joinpath(@__DIR__, "words", "eft_cases.jl")
    cmd = `$(Base.julia_cmd()) --project=$(Base.active_project()) --threads=1 $script $file`
    @test success(pipeline(cmd; stdout = devnull, stderr = stderr))
end
