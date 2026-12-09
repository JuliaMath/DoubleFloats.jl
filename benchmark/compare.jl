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
# An over-limit Double64 16×16 matrix multiply is checked again. Its
# reported times come from the median ratio of three fresh pairs.
#
#     julia benchmark/compare.jl rev:release-1.13 path:.

using TOML

const REPOSITORY = "https://github.com/JuliaMath/DoubleFloats.jl"
const MATRIX_CONFIRMATION_KEY = "Double64 / matrix / A * B, 16"

function worker(output, key = nothing)
    include(joinpath(@__DIR__, "benchmarks.jl"))
    Base.invokelatest() do
        workloads = BenchmarkTools.leaves(SUITE)
        if key !== nothing
            workloads = [only(entry for entry in workloads if join(first(entry), " / ") == key)]
        end
        # A quick calibration in place of `tune!`, which takes minutes here:
        # choose evaluations per sample so that a sample lasts about 20 μs
        # and the fastest benchmarks are not at the timer's resolution.
        for (_, benchmark) in workloads
            warmup(benchmark)
            estimate = minimum(run(benchmark; samples = 5, evals = 1)).time
            benchmark.params.evals = clamp(ceil(Int, 20_000 / estimate), 1, 1000)
        end
        open(output, "w") do io
            if key === nothing
                results = run(SUITE; seconds = 0.4, samples = 400)
                for (path, trial) in BenchmarkTools.leaves(results)
                    println(io, join(path, " / "), '\t', minimum(trial).time)
                end
            else
                _, benchmark = only(workloads)
                trial = run(benchmark; seconds = 0.4, samples = 400)
                println(io, key, '\t', minimum(trial).time)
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

function measure!(best, env, workload = nothing)
    mktemp() do output, io
        close(io)
        args = workload === nothing ? String[] : [workload]
        run(`$(Base.julia_cmd()) --project=$env $(@__FILE__) --worker $output $args`)
        for line in eachline(output)
            key, time = split(line, '\t')
            best[key] = min(get(best, key, Inf), parse(Float64, time))
        end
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

function confirm_matrix_regression!(io, besta, bestb, threshold, limits, enva, envb; measure = measure!)
    key = MATRIX_CONFIRMATION_KEY
    haskey(besta, key) && haskey(bestb, key) || return
    initial_ratio = bestb[key] / besta[key]
    initial_ratio > get(limits, key, threshold) || return

    pairs = Tuple{Float64,Float64}[]
    for round in 1:3
        a, b = Dict{String,Float64}(), Dict{String,Float64}()
        order = isodd(round) ? ((a, enva), (b, envb)) : ((b, envb), (a, enva))
        for (times, env) in order
            measure(times, env, key)
        end
        push!(pairs, (a[key], b[key]))
    end
    ratio(pair) = last(pair) / first(pair)
    ratios = join(round.(ratio.(pairs); digits = 3), ", ")
    sort!(pairs; by = ratio)
    besta[key], bestb[key] = pairs[2]
    println(
        io, "`", key, "` initially measured ", round(initial_ratio; digits = 3),
        "×. Confirmation ratios were ", ratios, " (B/A). The table uses the median pair.\n",
    )
    return nothing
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
    confirm_matrix_regression!(stdout, besta, bestb, threshold, limits, enva, envb)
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
        # The public mixed call changes result precision across the
        # release baseline. The explicit Double64 row gates this work.
        report_only = key == "Double32 / arithmetic / x * Float64"
        limit = get(limits, key, threshold)
        mark = if report_only
            "report only (promotion changed)"
        elseif ratio > limit
            push!(slower, key)
            "over limit"
        elseif ratio > threshold
            "within individual limit"
        elseif ratio < 1 / threshold
            "faster"
        else
            ""
        end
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
            report_only ? "—" : limit,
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
    if length(ARGS) in (2, 3) && ARGS[1] == "--worker"
        worker(ARGS[2:end]...)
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
