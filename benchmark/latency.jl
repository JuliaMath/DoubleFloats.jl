# First-call latency, report only. Each entry is timed in a fresh process
# after `using DoubleFloats`, so the figure is what a user waits for the
# first time. Run as `julia --project=benchmark benchmark/latency.jl`, or
# with any environment that has DoubleFloats.
#
# The second section checks that every `precompile` statement of
# src/precompile.jl matches a method: a signature that matches nothing
# returns false without an error.

const CASES = [
    "x + x" => "x = Double64(pi); @elapsed x + x",
    "x / x" => "x = Double64(pi); @elapsed x / x",
    "x ^ x" => "x = Double64(pi); @elapsed x ^ x",
    "exp(x)" => "x = Double64(pi); @elapsed exp(x)",
    "sin(x)" => "x = Double64(pi); @elapsed sin(x)",
    "mod(x, y)" => "x = Double64(pi); @elapsed mod(x, Double64(2))",
    "hash(x)" => "x = Double64(pi); @elapsed hash(x)",
    "string(x)" => "x = Double64(pi); @elapsed string(x)",
    "show(stdout, x)" => "x = Double64(pi); @elapsed show(devnull, x)",
    "print(io, x)" => "x = Double64(pi); io = IOBuffer(); @elapsed print(io, x)",
    "display in the REPL" => "x = Double64(pi); io = IOContext(IOBuffer(), :limit => true); @elapsed show(io, MIME\"text/plain\"(), x)",
    "A * A" => "A = Double64.(rand(8, 8)); @elapsed A * A",
    "inv(A)" => "A = Double64.(rand(8, 8)); @elapsed inv(A)",
    "A \\ b" => "A = Double64.(rand(8, 8)); b = A[:, 1]; @elapsed A \\ b",
    "exp(A)" => "A = Double64.(rand(8, 8)); @elapsed exp(A)",
    "Double32: x * x" => "x = Double32(pi); @elapsed x * x",
    "Double32: exp(x)" => "x = Double32(pi); @elapsed exp(x)",
    "Double32: string(x)" => "x = Double32(pi); @elapsed string(x)",
]

function first_call(body)
    code = "using DoubleFloats, LinearAlgebra; print(begin $body end)"
    cmd = `$(Base.julia_cmd()) --startup-file=no --project=$(Base.active_project()) -e $code`
    return parse(Float64, read(cmd, String))
end

println(rpad("first call", 24), "seconds")
for (name, body) in CASES
    println(rpad(name, 24), round(first_call(body); digits = 3))
end

using DoubleFloats
source = read(joinpath(pkgdir(DoubleFloats), "src", "precompile.jl"), String)
checked = replace(source, r"\bprecompile\(" => "_checked_precompile(")
failures = String[]
@eval DoubleFloats _checked_precompile(args...) =
    precompile(args...) || push!($failures, string(args))
Base.include_string(DoubleFloats, checked)
println(isempty(failures) ? "every precompile statement matched a method" :
        "precompile statements that matched nothing:\n  " * join(failures, "\n  "))
