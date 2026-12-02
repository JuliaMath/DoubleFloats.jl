# julia --project=ENV test/tools/tripwire.jl
#
# Where does a Double32 or a Double16 meet a wider machine float in + - * /?
# Since promotion never narrows, such a meeting widens the computation to
# Double64 and back: slower, and different in the last bit. In code generic
# over the word type it is nearly always a Float64 literal.
#
# Methods for those operand types are defined here, each recording the
# line of the package that called it, and every corpus subject for the two
# narrow types is run. It sees only what the corpus exercises. Prints one
# line per site with its count, or nothing.
using DoubleFloats, TOML, LinearAlgebra
const TESTDIR = normpath(joinpath(@__DIR__, ".."))
include(joinpath(TESTDIR, "support", "splitmix.jl"))
include(joinpath(TESTDIR, "golden", "subjects.jl"))
const SITES = Dict{String,Int}()
function note()
    for fr in stacktrace()[3:end]
        f = string(fr.file)
        if occursin("DoubleFloats.jl/src", f)
            k = string(replace(f, r".*/src/" => ""), ":", fr.line, " ", fr.func)
            SITES[k] = get(SITES, k, 0) + 1
            return
        end
    end
    SITES["(outside src)"] = get(SITES, "(outside src)", 0) + 1
end
for op in (:+, :-, :*, :/)
    for (P, W) in ((Float32, Float64), (Float16, Float64), (Float16, Float32))
        @eval Base.$op(x::DoubleFloat{$P}, y::$W) = (note(); $op(DoubleFloat{promote_type($P, $W)}(x), DoubleFloat{promote_type($P, $W)}(y)))
        @eval Base.$op(x::$W, y::DoubleFloat{$P}) = (note(); $op(DoubleFloat{promote_type($P, $W)}(x), DoubleFloat{promote_type($P, $W)}(y)))
    end
end
for s in subjects()
    occursin("Double64", s.key) && continue
    s.results()
end
for (k, v) in sort(collect(SITES); by = last, rev = true)
    println(rpad(v, 8), k)
end
"--check" in ARGS && !isempty(SITES) && exit(1)
