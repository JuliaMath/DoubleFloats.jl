# julia --project=ENV test/tools/corpusdiff.jl [--write]
#
# Subjects of the golden corpus whose checksums differ from the committed
# file, grouped by type. With --write the committed file is replaced.
using DoubleFloats, TOML

const TESTDIR = normpath(joinpath(@__DIR__, ".."))
include(joinpath(TESTDIR, "support", "splitmix.jl"))
include(joinpath(TESTDIR, "golden", "subjects.jl"))

committed = TOML.parsefile(joinpath(TESTDIR, "golden", "corpus.toml"))
fresh = golden()
changed = Dict{String,Vector{String}}()
for key in sort!(collect(keys(committed)))
    haskey(fresh, key) && fresh[key] == committed[key] && continue
    subject, type = rsplit(key, "/"; limit = 2)
    push!(get!(changed, String(type), String[]), String(subject))
end
for type in sort!(collect(keys(changed)))
    println(type, " ", length(changed[type]), " ", join(changed[type], " "))
end
only_one = symdiff(keys(committed), keys(fresh))
isempty(only_one) || println("in one corpus only: ", join(sort!(collect(only_one)), " "))
isempty(changed) && isempty(only_one) && println("corpus unchanged")
if "--write" in ARGS
    run(`$(Base.julia_cmd()) --project=$(Base.active_project()) $(joinpath(TESTDIR, "golden", "generate.jl"))`)
end
