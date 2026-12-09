using Documenter, DoubleFloats, Markdown
using GenericLinearAlgebra, GenericSchur, SpecialFunctions

include("device_support.jl")

# Use the checked-in benchmark measurements regardless of file timestamps.
# Run a missing report's generator in the docs environment. Refresh the
# accuracy report when its generator is newer, then copy both reports
# into the documentation source.
for (script, report) in (("benchmarks.jl", "benchmark_report.md"), ("accuracies.jl", "accuracy_report.md"))
    scriptpath = joinpath(@__DIR__, "reports", script)
    reportpath = joinpath(@__DIR__, "reports", report)
    if !isfile(reportpath) || (report == "accuracy_report.md" && mtime(reportpath) < mtime(scriptpath))
        @info "generating $report from docs/reports/$script"
        run(`$(Base.julia_cmd()) --project=$(dirname(Base.active_project())) $scriptpath`)
    end
    text = replace(
        read(reportpath, String),
        "](../src/glossary.md#" => "](glossary.md#",
        "](../src/technicalguide.md#faster-double32-elementary-kernels)" =>
            "](technicalguide.md#Faster-Double32-elementary-kernels)",
    )
    write(joinpath(@__DIR__, "src", report), text)
end

# Ship the first paragraph of each entry with the site so hover definitions
# work for local HTML files as well as the hosted manual.
glossary = read(joinpath(@__DIR__, "src", "glossary.md"), String)
entries = eachmatch(r"(?m)^### \[.*?\]\(@id (glossary-[a-z0-9-]+)\)\n\n([^\n]+(?:\n[^\n]+)*)", glossary)
open(joinpath(@__DIR__, "src", "assets", "glossary-definitions.js"), "w") do io
    definitions = Dict{String,String}()
    for entry in entries
        id, first_paragraph = entry.captures
        haskey(definitions, id) && error("Duplicate glossary entry: " * id)
        text = replace(first_paragraph, r"\[\^[^\]]+\]" => "")
        definitions[id] = Markdown.html(Markdown.parse(text))
    end
    isempty(definitions) && error("No glossary entries found")
    print(io, "globalThis.doubleFloatsGlossary = ")
    Documenter.HTMLWriter.JSON.print(io, definitions)
    println(io, ";")
end

DocMeta.setdocmeta!(DoubleFloats, :DocTestSetup, :(using DoubleFloats, GenericLinearAlgebra, GenericSchur, SpecialFunctions); recursive = true)

makedocs(
    modules = [DoubleFloats],
    sitename = "DoubleFloats.jl",
    authors = "Jeffrey Sarnoff, Simon Byrne, Sascha Timme, and other contributors",
    # Directory-style URLs rely on a web server to resolve `page/` to
    # `page/index.html`.  Use direct HTML links for locally opened builds,
    # while retaining pretty URLs for hosted CI deployments.
    format = Documenter.HTML(
        edit_link = "main",
        prettyurls = get(ENV, "CI", "false") == "true",
        assets = [
            "assets/sidebar-subsections.css",
            "assets/sidebar-subsections.js",
            "assets/glossary-tooltips.css",
            "assets/glossary-definitions.js",
            "assets/glossary-tooltips.js",
        ],
    ),
    build = get(ENV, "DOCS_BUILD_DIR", "build"),
    checkdocs = :exports,
    pagesonly = true,
    pages = Any[
        "Overview" => "index.md",
        "Getting started" => Any[
            "Construct values" => "construction.md",
            "Display and parse values" => "stringshowparse.md",
            "Representation and precision" => "characteristics.md",
            "Upgrade from 1.12" => "upgrade.md",
        ],
        "Computing" => Any[
            "User Guide" => "userguide.md",
            "Scalar operations" => "capabilities.md",
            "Computing on devices" => "device.md",
            "Special Functions" => "special.md",
            "Linear Algebra" => "linearalgebra.md",
            "Random numbers" => "random.md",
        ],
        "Accuracy and performance" => Any[
            "Choosing and checking precision" => "appropriate.md",
            "Accuracy Report" => "accuracy_report.md",
            "Benchmark Report" => "benchmark_report.md",
        ],
        "Technical Guide" => "technicalguide.md",
        "Adding New Functions" => "addingfunctions.md",
        "API reference" => "api.md",
        "Glossary" => "glossary.md",
        "References" => "references.md",
    ],
)

deploydocs(repo = "github.com/JuliaMath/DoubleFloats.jl.git", devbranch = "main", target = "build")
