@testset "narrow corpus arithmetic stays at its declared width" begin
    script = joinpath(@__DIR__, "tools", "tripwire.jl")
    # The tripwire installs instrumented Base methods in its own process.
    cmd = `$(Base.julia_cmd()) --project=$(Base.active_project()) $script --check`
    @test success(pipeline(cmd; stdout = stdout, stderr = stderr))
end
