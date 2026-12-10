# julia --project=ENV test/tools/qualify32.jl F LO HI [--abs] [--n=200000]
# julia --project=ENV test/tools/qualify32.jl --report > docs/reports/double32-float64.md
#
# Evidence for sending `F(x::Double32)` through `Float64` when the high
# word of `x` is in [LO, HI] (with --abs: when its magnitude is, for
# either sign). Prints one Markdown section:
#
#   - the fraction of arguments whose two words add exactly in a Float64,
#     which is what the route requires;
#   - the largest and the mean error of the present `F(x)` and of the
#     Float64 route, `split(F(Float64(hi) + Float64(lo)))`, against a
#     512-bit BigFloat, over the admitted arguments, and the argument at
#     which each is worst;
#   - how many Float64-route results the route must not produce: a
#     negative zero, an infinity, a NaN, a magnitude beyond
#     floatmax(Float32), an exception, or a zero where the present result
#     is not +0.
#
# Errors are in units of the spacing of pairs at the exact result:
# 2^-46 times its magnitude, or the smallest subnormal Float32 where
# that is larger (the unit of docs/reports/routes.jl).
#
# A range is fit to adopt when the last line reports none and the largest
# error of the Float64 route is below 0.15. With --report, every adopted
# range is qualified and the exit status says whether all pass; the
# output is kept as docs/reports/double32-float64.md.

using DoubleFloats, Printf, Random

setprecision(BigFloat, 512)

const UNIT = ldexp(1.0, -46)
const QUANTUM = Float64(nextfloat(0.0f0))
units(got, want) = Float64(abs(BigFloat(got) - want) / max(UNIT * abs(want), QUANTUM))

# The pair the route stores for a Float64 result.
function split32(y::Float64)
    h = Float32(y)
    return Double32(h, Float32(y - Float64(h)))
end

# A high word in the range: half of the draws uniform, half uniform in
# the exponent, so both ends of a wide range are covered.
function high(rng, lo, hi, both)
    a = if lo > 0 && rand(rng, Bool)
        exp2(log2(lo) + (log2(hi) - log2(lo)) * rand(rng))
    elseif lo <= 0 && rand(rng, Bool)
        m = max(abs(lo), abs(hi))
        copysign(exp2(log2(m) - 40 * rand(rng)), rand(rng, Bool) ? lo : hi)
    else
        lo + (hi - lo) * rand(rng)
    end
    h = clamp(Float32(a), Float32(lo), Float32(hi))
    return both && rand(rng, Bool) ? -h : h
end

# Low words: a full one, none, a short one, and one far below the high
# word, which no Float64 holds together with it.
function low(rng, h, kind)
    half = eps(h) / 2
    kind == 0 && return (rand(rng, Float32) - 0.5f0) * 2 * half
    kind == 1 && return 0.0f0
    kind == 2 && return Float32(rand(rng, -8:8)) / 16 * half
    return ldexp(rand(rng, Float32) - 0.5f0, exponent(half) - rand(rng, 6:40))
end

function arguments(lo, hi, both, n)
    rng = Xoshiro(20261209)
    xs = Double32[]
    for i in 1:n
        h = high(rng, lo, hi, both)
        push!(xs, Double32(h, low(rng, h, i % 8 < 5 ? 0 : i % 8 - 4)))
    end
    for k in (Float32(lo), Float32(hi)), s in (both ? (-1, 1) : (1,)), l in (-1, 0, 1)
        push!(xs, Double32(s * k, l * eps(k) / 2))
    end
    return xs
end

function qualify(io, f, lo, hi, both, n)
    xs = arguments(lo, hi, both, n)
    admitted = 0
    worst = [0.0, 0.0]
    total = [0.0, 0.0]
    at = [zero(Double32), zero(Double32)]
    flags = Dict(k => 0 for k in ("negative zero", "infinite", "NaN", "beyond floatmax(Float32)", "throws", "present throws",
        "zero where the present result is not +0"))
    first_flag = nothing
    for x in xs
        a, b = Float64(HI(x)), Float64(LO(x))
        v = a + b
        v - a == b || continue
        admitted += 1
        r = try
            f(v)
        catch
            flags["throws"] += 1
            first_flag === nothing && (first_flag = x)
            continue
        end
        bad = isnan(r) ? "NaN" : isinf(r) ? "infinite" : (iszero(r) && signbit(r)) ? "negative zero" :
              abs(r) > floatmax(Float32) ? "beyond floatmax(Float32)" : nothing
        if bad !== nothing
            flags[bad] += 1
            first_flag === nothing && (first_flag = x)
            continue
        end
        present = try
            f(x)
        catch
            flags["present throws"] += 1
            continue
        end
        if iszero(r) && !(iszero(HI(present)) && !signbit(HI(present)))
            flags["zero where the present result is not +0"] += 1
            first_flag === nothing && (first_flag = x)
            continue
        end
        want = f(BigFloat(x))
        for (k, got) in enumerate((present, split32(r)))
            e = units(got, want)
            total[k] += e
            e > worst[k] && ((worst[k], at[k]) = (e, x))
        end
    end
    measured = admitted - sum(values(flags))
    range = both ? @sprintf("%g <= |hi| <= %g", lo, hi) : @sprintf("%g <= hi <= %g", lo, hi)
    println(io, "### `", f, "`, ", range, "\n")
    @printf(io, "%d arguments, %d admitted (%.1f%%), %d measured.\n\n", length(xs), admitted, 100 * admitted / length(xs), measured)
    println(io, "| Route | Largest error | Mean error | Worst argument (high, low) |")
    println(io, "|:--|--:|--:|:--|")
    for (k, name) in enumerate(("present", "through Float64"))
        @printf(io, "| %s | %.3f | %.3f | `%s` |\n", name, worst[k], total[k] / max(measured, 1), repr(HILO(at[k])))
    end
    found = [string(v, " ", k) for (k, v) in sort!(collect(flags); by = first) if v > 0]
    println(io, "\nResults the route must not produce: ",
        isempty(found) ? "none." : string(join(found, ", "), "; first at `", repr(HILO(first_flag)), "`."))
    println(io)
    return worst[2], isempty(found)
end

# The ranges of `_double32_range` in src/elementary/double32.jl, as
# (function, low, high, either sign). `--report` qualifies each one.
const TINY = 0x1p-40
const ADOPTED = (
    (exp, -64.0, 80.0, false), (exp2, -96.0, 112.0, false), (exp10, -5.0, 5.0, false),
    (expm1, TINY, 20.0, true),
    (log, 0.125, 0.875, false), (log, 1.125, 1.0e6, false),
    (log2, 0.125, 0.875, false), (log2, 1.125, 1.0e6, false),
    (log10, 0.0625, 1.0e6, false),
    (log1p, TINY, 0.0625, true), (log1p, 0.0625, 50.0, false), (log1p, -0.5, -0.0625, false),
    (sin, 0x1p-10, 4.0, true), (cos, 0x1p-10, 4.0, true), (tan, TINY, 4.0, true),
    (cot, 0x1p-10, 4.0, true), (csc, 0x1p-10, 4.0, true), (sec, -4.0, 4.0, false),
    (sinpi, TINY, 0.999, true), (sinpi, 1.001, 1.999, true), (sinpi, 2.001, 2.999, true),
    (cospi, -3.0, 3.0, false),
    (asin, TINY, 0.999, true), (acos, -0.999, 0.999, false), (atan, TINY, 1000.0, true),
    (acot, TINY, 20.0, true), (acsc, 1.01, 20.0, true),
    (sinh, TINY, 20.0, true), (cosh, TINY, 20.0, true), (tanh, TINY, 12.0, true),
    (coth, 0x1p-10, 12.0, true), (csch, 0x1p-10, 20.0, true), (sech, -20.0, 20.0, false),
    (asinh, TINY, 1000.0, true), (acosh, 1.01, 1000.0, false), (atanh, TINY, 0.999, true),
)

function report(io, n)
    commit = try
        readchomp(`git -C $(@__DIR__) log -1 --format=%h -- ../../src ../../ext`)
    catch
        "unknown"
    end
    print(io, """
        # `Double32` through `Float64`: qualification of each range

        Generated by `test/tools/qualify32.jl --report` at source commit `$commit`,
        Julia $VERSION. Do not edit.

        A `Double32` whose two words add exactly in a `Float64` can be evaluated
        by the `Float64` function and split back into two words. Each section
        is the evidence for one range of the high word on which
        `src/elementary/double32.jl` does that: $n arguments drawn from the
        range, with full, absent, short, and distant low words. "Present" is
        the package's result at the commit above; once a range is adopted the
        two rows coincide on it. Errors are in units of the spacing of pairs
        at the exact result, `2^-46` times its magnitude.

        A range is adopted when the route produces no negative zero, infinity,
        NaN, or magnitude beyond `floatmax(Float32)`, and its largest error is
        below 0.15.

        """)
    ok = true
    for (f, lo, hi, both) in ADOPTED
        worst, clean = qualify(io, f, lo, hi, both, n)
        ok &= clean && worst < 0.15
    end
    println(io, ok ? "Every range qualifies." : "**A range above does not qualify.**")
    return ok
end

function main(args)
    opts = filter(startswith("--"), args)
    n = something(map(o -> startswith(o, "--n=") ? parse(Int, o[5:end]) : nothing, opts)..., 200_000)
    "--report" in opts && return exit(report(stdout, n) ? 0 : 1)
    name, lo, hi = filter(!startswith("--"), args)
    qualify(stdout, getfield(Base, Symbol(name)), parse(Float64, lo), parse(Float64, hi), "--abs" in opts, n)
end

abspath(PROGRAM_FILE) == @__FILE__() && main(ARGS)
