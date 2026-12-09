# julia benchmark/studies/gpu32/gate4.jl RELEASE_ENV CANDIDATE_ENV [LANES]
# Each environment must have CUDA and its own DoubleFloats revision.
using TOML

const LANES_PER_GROUP = 32
const CHAIN_LENGTH = 64

function evaluate_floors(release, candidate)
    results = Dict{String,Dict{String,Float64}}()
    for op in ("add", "multiply", "fma")
        normal = candidate["ordinary"][op]
        results[op] = Dict(
            "versus_release" => normal / release["ordinary"][op],
            "with_zero_lane" => candidate["one_zero_lane"][op] / normal,
            "versus_word_kernel" => normal / candidate["words"][op],
        )
    end
    return results
end

function meets_floors(results)
    return all(values(results)) do row
        row["versus_release"] >= 4 &&
            row["with_zero_lane"] >= 0.9 &&
            row["versus_word_kernel"] >= 0.9
    end
end

function run_comparison(release_env, candidate_env, lanes)
    lanes > 0 && iszero(lanes % LANES_PER_GROUP) ||
        throw(ArgumentError("lane count must be a positive multiple of 32"))
    script = abspath(@__FILE__)
    mktempdir() do dir
        paths = (joinpath(dir, "release.toml"), joinpath(dir, "candidate.toml"))
        for (kind, env, path) in zip(("release", "candidate"), (release_env, candidate_env), paths)
            run(`$(Base.julia_cmd()) --startup-file=no --project=$(abspath(env)) $script --worker $kind $lanes $path`)
        end
        release, candidate = TOML.parsefile.(paths)
        release["device"] == candidate["device"] || error("Use the same CUDA device for both runs.")
        for (title, data) in (("Release throughput", release), ("Candidate throughput", candidate))
            println(title, " (lanes/s)")
            TOML.print(stdout, data; sorted = true)
        end
        ratios = evaluate_floors(release, candidate)
        println("Gate 4 CUDA ratios")
        TOML.print(stdout, ratios; sorted = true)
        return meets_floors(ratios)
    end
end

if abspath(PROGRAM_FILE) == (@__FILE__) && !isempty(ARGS) && first(ARGS) == "--worker"
    @eval using CUDA, DoubleFloats
    @eval begin
        @inline function chain(f::F, x, y, z) where {F}
            a = x
            for _ in 1:CHAIN_LENGTH
                a = f(a, y, z)
            end
            return a
        end

        @inline carrier_add(a, b, _) = a + b
        @inline carrier_mul(a, b, _) = a * b
        @inline word_add(a, b, _) = DoubleFloats.add_w(a..., b...)
        @inline word_mul(a, b, _) = DoubleFloats.mul_w(a..., b...)
        @inline word_fma(a, b, c) = DoubleFloats.fma_w(a..., b..., c...)

        function throughputs(operations, x, y, z)
            out = similar(x)
            result = Dict{String,Float64}()
            for (name, f) in zip(("add", "multiply", "fma"), operations)
                CUDA.@sync out .= chain.(Ref(f), x, y, z)
                seconds = minimum(1:15) do _
                    CUDA.@elapsed CUDA.@sync out .= chain.(Ref(f), x, y, z)
                end
                result[name] = length(x) / seconds
            end
            return result
        end

        function worker(kind, lanes, output)
            CUDA.functional() || error("Gate 4 performance floors require the CUDA control device.")
            CUDA.versioninfo()
            release = kind == "release"
            if release
                Base.pkgversion(DoubleFloats) == v"1.13.3" ||
                    error("The baseline environment must load DoubleFloats 1.13.3.")
            end
            T = release ? Double32 : GPUDouble32
            x = [T(1f0 + Float32(i % 251 - 125) * Float32(0x1p-15), Float32(0x1p-27)) for i in 1:lanes]
            y = reverse(x)
            z = fill(T(Float32(0x1p-12)), lanes)
            ops = (carrier_add, carrier_mul, fma)
            result = Dict{String,Any}(
                "device" => CUDA.name(CUDA.device()),
                "julia" => string(VERSION),
                "cuda" => string(Base.pkgversion(CUDA)),
                "doublefloats" => string(Base.pkgversion(DoubleFloats)),
                "chain_length" => CHAIN_LENGTH,
                "lanes" => lanes,
                "ordinary" => throughputs(ops, CuArray{T}(x), CuArray{T}(y), CuArray{T}(z)),
            )
            if !release
                result["words"] = throughputs((word_add, word_mul, word_fma),
                    CuArray(HILO.(x)), CuArray(HILO.(y)), CuArray(HILO.(z)))
                for i in LANES_PER_GROUP:LANES_PER_GROUP:lanes
                    x[i] = y[i] = z[i] = zero(T)
                end
                result["one_zero_lane"] = throughputs(ops, CuArray{T}(x), CuArray{T}(y), CuArray{T}(z))
            end
            open(io -> TOML.print(io, result; sorted = true), output, "w")
        end
    end

    _, kind, n, output = ARGS
    worker(kind, parse(Int, n), output)
elseif abspath(PROGRAM_FILE) == @__FILE__
    2 <= length(ARGS) <= 3 || error("usage: julia gate4.jl RELEASE_ENV CANDIDATE_ENV [LANES]")
    lanes = length(ARGS) == 3 ? parse(Int, ARGS[3]) : 1 << 22
    run_comparison(ARGS[1], ARGS[2], lanes) || exit(1)
end
