# The measurement of step 7.6 (reassessment item 2.21, ruling D9): how a
# batch block is admitted to its kernel.
#
#   julia --project=ENV benchmark/studies/admission.jl
#
# ENV has this checkout of DoubleFloats and BenchmarkTools. Writes
# docs/reports/batch-admission.md.
#
# Three forms of `_batch_select(::_BatchKernel, args, block)`:
#
#   present   all(predicate, block), which leaves at the first rejected lane
#   simd      an @simd reduction over the whole block, with no early exit
#   hybrid    the first lane tested alone, then the reduction over the rest
#
# For every function with a unary batch kernel for Double64 or Double32,
# on four inputs of 10^4 elements: every block admitted; every block
# rejected; 1% of the 64-element blocks holding one rejected element;
# 10% of them holding one. The results of the three forms are compared
# word for word on every input.

using DoubleFloats, BenchmarkTools, Dates, Printf, Random
const D = DoubleFloats
const N = 10_000
BenchmarkTools.DEFAULT_PARAMETERS.seconds = 0.25

const FUNCTIONS = (exp2, exp, exp10, expm1, log2, log, log10, log1p, sin, cos, tan, cot, csc, sec, sinpi, cospi,
    atan, asin, acos, acsc, asec, acot, sinh, cosh, tanh, csch, sech, coth, asinh, acosh, atanh, acsch, asech,
    acoth, sqrt, inv, abs2)

preferred(k::D._BatchKernel) = k
preferred(k::D._BatchRepair) = k.kernel
preferred(k::D._BatchAlternatives) = preferred(k.preferred)
preferred(k::Tuple) = preferred(first(k))
anykernel(k::D._BatchKernel, x) = k.eligible(x)
anykernel(k::D._BatchRepair, x) = k.kernel.eligible(x)
anykernel(k::D._BatchAlternatives, x) = anykernel(k.preferred, x) || anykernel(k.secondary, x)
anykernel(k::Tuple, x) = any(j -> anykernel(j, x), k)

finite(f, x) = try
    isfinite(f(x))
catch
    false
end

# Admitted and rejected arguments for one kernel, found by trial.
function pools(f, ::Type{T}, kernel) where {T}
    F = typeof(HI(one(T)))
    rng = Xoshiro(20261209)
    admitted, rejected = T[], T[]
    k = preferred(kernel)
    for _ in 1:400_000
        (length(admitted) >= N && length(rejected) >= N) && break
        h = F(exp2(40 * rand(rng) - 20)) * (rand(rng, Bool) ? 1 : -1)
        x = T(h, F(rand(rng, -8:8)) / 16 * eps(h) / 2)
        if k.eligible(x)
            length(admitted) < N && push!(admitted, x)
        elseif !anykernel(kernel, x) && finite(f, x)
            length(rejected) < N && push!(rejected, x)
        end
    end
    return admitted, rejected
end

function workloads(admitted, rejected)
    rng = Xoshiro(7)
    full(v) = [v[mod1(i, length(v))] for i in 1:N]
    sparse(share) = begin
        x = full(admitted)
        for block in 1:(N ÷ 64)
            rand(rng) < share || continue
            x[(block - 1) * 64 + rand(rng, 1:64)] = rejected[rand(rng, 1:length(rejected))]
        end
        x
    end
    return ("admitted" => full(admitted), "rejected" => full(rejected), "1% of blocks" => sparse(0.01), "10% of blocks" => sparse(0.10))
end

const FORMS = (
    "present" => :(@inline _batch_select(k::_BatchKernel, args, block) =
        all(i -> _batch_eligible(k, args, i), block) ? k : nothing),
    "simd" => :(@inline function _batch_select(k::_BatchKernel, args, block)
        good = true
        @inbounds @simd for i in block
            good &= _batch_eligible(k, args, i)
        end
        return good ? k : nothing
    end),
    "hybrid" => :(@inline function _batch_select(k::_BatchKernel, args, block)
        isempty(block) && return k
        _batch_eligible(k, args, first(block)) || return nothing
        good = true
        @inbounds @simd for i in (first(block) + 1):last(block)
            good &= _batch_eligible(k, args, i)
        end
        return good ? k : nothing
    end),
)

cases = []
for T in (Double64, Double32), f in FUNCTIONS
    kernel = D.routes(f, T, D._BatchCall(T))
    kernel === nothing && continue
    admitted, rejected = pools(f, T, kernel)
    (length(admitted) < 64 || isempty(rejected)) && continue
    for (label, x) in workloads(admitted, rejected)
        push!(cases, (T, f, label, x))
    end
end
println(length(cases), " workloads")

time!(f, dest, x) = @belapsed D.simdmap!($f, $dest, $x)
words(v) = map(y -> reinterpret.(UInt64, Float64.(HILO(y))), v)

results = Dict{Tuple{Int,String},Float64}()
reference = Dict{Int,Any}()
mismatches = 0
for (form, definition) in FORMS
    Core.eval(D, definition)
    for (c, (T, f, label, x)) in enumerate(cases)
        dest = similar(x)
        t = Base.invokelatest(time!, f, dest, x)
        results[(c, form)] = t / N * 1e9
        got = words(Base.invokelatest(D.simdmap!, f, similar(x), x))
        form == "present" ? (reference[c] = got) : (global mismatches += got != reference[c])
    end
    println(form, " done")
end

const commit = try
    readchomp(`git -C $(@__DIR__) log -1 --format=%h -- ../../src ../../ext`)
catch
    "unknown"
end
const LIMIT = 1.05

open(joinpath(@__DIR__, "..", "..", "docs", "reports", "batch-admission.md"), "w") do io
    slower = Dict(form => 0 for form in ("simd", "hybrid"))
    faster_admitted = Dict(form => 0 for form in ("simd", "hybrid"))
    nadmitted = count(c -> c[3] == "admitted", cases)
    rows = String[]
    for (c, (T, f, label, x)) in enumerate(cases)
        p = results[(c, "present")]
        cells = [@sprintf("%.2f", p)]
        for form in ("simd", "hybrid")
            r = results[(c, form)] / p
            r > LIMIT && (slower[form] += 1)
            label == "admitted" && r < 1 / LIMIT && (faster_admitted[form] += 1)
            push!(cells, @sprintf("%.2f (%.2f)", results[(c, form)], r))
        end
        push!(rows, string("| `", f, "` | `", T, "` | ", label, " | ", join(cells, " | "), " |"))
    end
    adopt = [form for form in ("simd", "hybrid") if slower[form] == 0 && faster_admitted[form] == nadmitted]
    print(io, """
        # Batch block admission: the measurement of step 7.6

        Generated by `benchmark/studies/admission.jl` on $(Dates.today()) with Julia $(VERSION),
        from the sources at commit `$commit`. Do not edit.

        `simdmap!` admits a block to its kernel when a predicate holds for
        every element. The present form is `all(predicate, block)`, which
        stops at the first element rejected. Two forms that vectorize the
        check were measured against it: a full `@simd` reduction, and a hybrid
        that tests the first element alone and reduces over the rest.

        $(length(cases)) workloads: each function with a unary batch kernel, for
        `Double64` and `Double32`, on $N elements with every block admitted,
        every block rejected, and 1% and 10% of the 64-element blocks holding
        one rejected element. Times are nanoseconds per element; the ratio to
        the present form is in parentheses. One run on one machine: a ratio
        within a few percent of one is noise.

        The rule of the plan: adopt a form only if no workload is slower than
        the present form beyond a ratio of $LIMIT and every all-admitted
        workload is faster.

        | Form | Workloads slower beyond $LIMIT | All-admitted workloads faster beyond $LIMIT | Results differing from the present form |
        |:--|--:|--:|--:|
        | simd | $(slower["simd"]) of $(length(cases)) | $(faster_admitted["simd"]) of $nadmitted | $mismatches in both forms together |
        | hybrid | $(slower["hybrid"]) of $(length(cases)) | $(faster_admitted["hybrid"]) of $nadmitted | |

        **Result: $(isempty(adopt) ? "neither form meets the rule; the present form stays and item 2.21 is dropped." : string("the rule is met by: ", join(adopt, ", "), "."))**

        | Function | Type | Input | present | simd | hybrid |
        |:--|:--|:--|--:|--:|--:|
        """)
    foreach(r -> println(io, r), rows)
end
println("mismatches ", mismatches)
