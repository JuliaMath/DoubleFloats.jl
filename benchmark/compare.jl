# Compare the speed of two versions of DoubleFloats on this machine.
#
#     julia benchmark/compare.jl A B [THRESHOLD] [ROUNDS] [LIMITS]
#
# A and B each name a version: a registered version number, `rev:NAME` for a
# branch, tag, or commit of the GitHub repository, or `path:DIR` for a local
# checkout. The suite in benchmarks.jl (this copy of it) is run against each,
# alternately, ROUNDS times (default 2), and the minimum time of each
# benchmark is kept. A stored baseline is not used: timings from another
# machine are not comparable.
#
# Prints B/A ratios and exits with status 1 if any ratio exceeds its limit.
# THRESHOLD defaults to 1.2. An optional LIMITS TOML file supplies ratios
# for individual benchmark names under [limits].
#
#     julia benchmark/compare.jl rev:release-1.13 path:.

using TOML

const REPOSITORY = "https://github.com/JuliaMath/DoubleFloats.jl"

function worker(output)
    include(joinpath(@__DIR__, "benchmarks.jl"))
    Base.invokelatest() do
        # A quick calibration in place of `tune!`, which takes minutes here:
        # choose evaluations per sample so that a sample lasts about 20 μs
        # and the fastest benchmarks are not at the timer's resolution.
        for (_, benchmark) in BenchmarkTools.leaves(SUITE)
            warmup(benchmark)
            estimate = minimum(run(benchmark; samples = 5, evals = 1)).time
            benchmark.params.evals = clamp(ceil(Int, 20_000 / estimate), 1, 1000)
        end
        results = run(SUITE; seconds = 0.4, samples = 400)
        open(output, "w") do io
            for (path, trial) in BenchmarkTools.leaves(results)
                println(io, join(path, " / "), '\t', minimum(trial).time)
            end
        end
    end
end

function addcommand(spec)
    if startswith(spec, "path:")
        return "Pkg.develop(path = $(repr(abspath(spec[6:end]))); io = devnull)"
    elseif startswith(spec, "rev:")
        return "Pkg.add(url = $(repr(REPOSITORY)), rev = $(repr(spec[5:end])); io = devnull)"
    else
        return "Pkg.add(name = \"DoubleFloats\", version = $(repr(spec)); io = devnull)"
    end
end

function environment(spec)
    env = mktempdir()
    run(
        `$(Base.julia_cmd()) --project=$env -e "using Pkg; $(addcommand(spec)); Pkg.add(\"BenchmarkTools\"; io = devnull)"`,
    )
    return env
end

function measure!(best, env)
    output = tempname()
    run(`$(Base.julia_cmd()) --project=$env $(@__FILE__) --worker $output`)
    for line in eachline(output)
        key, time = split(line, '\t')
        best[key] = min(get(best, key, Inf), parse(Float64, time))
    end
    return best
end

function read_limits(path)
    limits = Dict{String,Float64}()
    for (name, limit) in TOML.parsefile(path)["limits"]
        limit isa Union{Integer,AbstractFloat} && !(limit isa Bool) && isfinite(limit) && limit >= 1 ||
            throw(ArgumentError("invalid benchmark limit for $(repr(name)): $limit"))
        limits[name] = limit
    end
    return limits
end

function driver(a, b, threshold, rounds, limits)
    enva, envb = environment(a), environment(b)
    besta, bestb = Dict{String,Float64}(), Dict{String,Float64}()
    for _ in 1:rounds
        measure!(besta, enva)
        measure!(bestb, envb)
    end
    println(
        "A: `",
        a,
        "`. B: `",
        b,
        "`. Julia ",
        VERSION,
        ", ",
        Sys.CPU_NAME,
        ". Minimum of ",
        rounds,
        " rounds; times are for one pass over each benchmark's inputs.\n",
    )
    slower = report(stdout, besta, bestb, threshold, limits)
    isempty(slower) || exit(1)
end

function report(io, besta, bestb, threshold, limits)
    shared = intersect(keys(besta), keys(bestb))
    unknown = setdiff(keys(limits), shared)
    isempty(unknown) || throw(ArgumentError("limits without a matching benchmark: " * join(sort!(collect(unknown)), ", ")))
    println(io, "| Benchmark | A (μs) | B (μs) | B/A | Limit | Result |")
    println(io, "|:--|--:|--:|--:|--:|:--|")
    slower = String[]
    for key in sort!(collect(shared))
        ratio = bestb[key] / besta[key]
        limit = get(limits, key, threshold)
        mark = ratio > limit ? "over limit" : ratio > threshold ? "within individual limit" : ratio < 1 / threshold ? "faster" : ""
        ratio > limit && push!(slower, key)
        println(
            io,
            "| ",
            key,
            " | ",
            round(besta[key] / 1000; digits = 2),
            " | ",
            round(bestb[key] / 1000; digits = 2),
            " | ",
            round(ratio; digits = 2),
            " | ",
            limit,
            " | ",
            mark,
            " |",
        )
    end
    for key in sort!(collect(symdiff(keys(besta), keys(bestb))))
        println(
            io,
            "| ",
            key,
            " | ",
            haskey(besta, key) ? "present" : "absent",
            " | ",
            haskey(bestb, key) ? "present" : "absent",
            " | | | |",
        )
    end
    println(io, "\n", length(slower), " benchmarks exceeded their limit. Default limit: ", threshold, " times A.")
    return slower
end

if abspath(PROGRAM_FILE) == @__FILE__
    if length(ARGS) == 2 && ARGS[1] == "--worker"
        worker(ARGS[2])
    elseif 2 <= length(ARGS) <= 5
        driver(
            ARGS[1],
            ARGS[2],
            length(ARGS) >= 3 ? parse(Float64, ARGS[3]) : 1.2,
            length(ARGS) >= 4 ? parse(Int, ARGS[4]) : 2,
            length(ARGS) == 5 ? read_limits(ARGS[5]) : Dict{String,Float64}(),
        )
    else
        println(stderr, "usage: julia benchmark/compare.jl A B [THRESHOLD] [ROUNDS] [LIMITS]")
        exit(1)
    end
end
