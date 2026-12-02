# FLUSHED and the word fixtures have already been loaded by eft32.jl.
include("words/pair_cases.jl")

@testset "total word operations, subnormals flushed (child process)" begin
    script = joinpath(@__DIR__, "support", "flushed.jl")
    file = joinpath(@__DIR__, "words", "pair_cases.jl")
    cmd = `$(Base.julia_cmd()) --project=$(Base.active_project()) --threads=1 $script $file`
    @test success(pipeline(cmd; stdout = devnull, stderr = stderr))
end
