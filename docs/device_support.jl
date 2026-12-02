module DeviceSupport

using DoubleFloats, Markdown, TOML

const DF = DoubleFloats
const RECORDS = joinpath(@__DIR__, "reports", "device", "qualification.toml")
const REPOSITORY = "https://github.com/JuliaMath/DoubleFloats.jl"

function scalar_operations()
    operations = Function[]
    for method in methods(DF.routes, Tuple{Any,Type{GPUDouble32}})
        parameters = Base.unwrap_unionall(method.sig).parameters
        length(parameters) == 3 || continue
        for callable in Base.uniontypes(parameters[2])
            Base.issingletontype(callable) && callable.instance isa Function || continue
            push!(operations, callable.instance)
        end
    end
    return sort!(unique!(operations); by = string)
end

function support_table()
    return Markdown.parse(sprint() do io
        println(io, "| Operation | Guarantee tier | Error metric | Bound |")
        println(io, "|:--|:--|:--|--:|")
        for operation in scalar_operations()
            guarantee = DF.guarantee(operation, GPUDouble32)
            isnothing(guarantee) && continue
            metric = something(guarantee.metric, "—")
            bound = something(guarantee.bound, "—")
            println(io, "| `", operation, "` | ", guarantee.tier, " | ", metric, " | ", bound, " |")
        end
    end)
end

function qualification_table()
    return Markdown.parse(sprint() do io
        println(io, "| Backend | Device | Underflow | Tested revision | Evidence |")
        println(io, "|:--|:--|:--|:--|:--|")
        for record in TOML.parsefile(RECORDS)["record"]
            url = "$REPOSITORY/blob/$(record["report_revision"])/$(record["report"])"
            commit = get(record, "tested_revision", nothing)
            revision = isnothing(commit) ? "—" : "[`$(first(commit, 8))`]($REPOSITORY/commit/$commit)"
            println(io, "| ", join((record["backend"], record["device"], record["underflow"],
                revision, "[$(record["scope"])]($url)"), " | "), " |")
        end
    end)
end

end
