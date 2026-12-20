# Generates accuracy_report.md (in this directory).
#
# From the repository root: julia --project=docs docs/reports/accuracies.jl
# The active environment must point its DoubleFloats dependency at this checkout.
# Every function is compared against a 512-bit BigFloat reference over
# random in-domain samples.  Errors are reported in units of the tested type's
# working precision ("ulps" below). The report covers a subset of the API.

using DoubleFloats, LinearAlgebra, Random, Printf
using Dates
using GenericLinearAlgebra, GenericSchur
using SpecialFunctions: erf, erfc, gamma, ellipk

# The last commit that changed the code this report measures.
const srccommit = let root = joinpath(@__DIR__, "..", "..")
    try
        readchomp(`git -C $root log -1 --format=%h -- src ext`)
    catch
        "unknown"
    end
end

setprecision(BigFloat, 512)
Random.seed!(20260718)

const NSAMPLES = 10_000

# Relative error of a DoubleFloat result against the BigFloat truth, in ulps.
function ulps(got, want::BigFloat, ulp::BigFloat)
    iszero(want) && return Float64(abs(BigFloat(got)))
    return Float64(abs(BigFloat(got) - want) / abs(want) / ulp)
end

"""
    accrow(name, fn, bigfn, sampler; domain) -> markdown table row

`sampler()` yields a tested-format point; errors are measured against
`bigfn(BigFloat(x))` over NSAMPLES points.
"""
function accrow(name, fn, bigfn, sampler, ulp; domain = "")
    errs = Float64[]
    for _ in 1:NSAMPLES
        x = sampler()
        got = fn(x)
        (isnan(got) || isinf(got)) && continue
        want = bigfn(BigFloat(x))
        (isnan(want) || !isfinite(want)) && continue
        push!(errs, ulps(got, want, ulp))
    end
    return accuracy_row(name, domain, errs)
end

accrow(name, fn, sampler, ulp; domain = "") = accrow(name, fn, fn, sampler, ulp; domain)

function accuracy_row(name, domain, errs)
    isempty(errs) && return "| `$name` | $domain | 0 | — | — |"
    sort!(errs)
    med = errs[(end + 1) ÷ 2]
    return @sprintf("| `%s` | %s | %d | %.2f | %.2f |", name, domain, length(errs), med, errs[end])
end

# Separate rounding on the inherited absolute lattice from ordinary
# relative accuracy. Classify by the reference even when a result is zero.
function exponential_results(op, inputs, ::Type{D}) where {D}
    T = typeof(HI(one(D)))
    step = BigFloat(nextfloat(zero(T)))
    normal_min = BigFloat(floatmin(T))
    unit = BigFloat(eps(D))
    quantization_limit = step / unit
    overflow_limit = BigFloat(floatmax(T)) + BigFloat(eps(floatmax(T))) / 2

    ordinary = Float64[]
    grid_errors = (Float64[], Float64[])
    agreements = zeros(Int, 2)
    counts = zeros(Int, 2)
    zeros_out = overflow_out = invalid = mismatches = 0
    for input in inputs
        ref = op(BigFloat(input))
        got = op(input)
        is_zero = iszero(got)
        is_overflow = isinf(got)
        zeros_out += is_zero
        overflow_out += is_overflow
        invalid += isnan(got)
        mismatches += is_zero != (ref <= step / 2) || is_overflow != (ref >= overflow_limit)
        bucket = ref < normal_min ? 1 : ref < quantization_limit ? 2 : 0
        bucket != 0 && (counts[bucket] += 1)
        isfinite(got) || continue
        if bucket == 0
            push!(ordinary, ulps(got, ref, unit))
        else
            value = BigFloat(got)
            push!(grid_errors[bucket], Float64(abs(value - ref) / step))
            agreements[bucket] += value == round(BigInt, ref / step) * step
        end
    end
    maxstep = map(xs -> isempty(xs) ? "—" : @sprintf("%.6f", maximum(xs)), grid_errors)
    maxabs = map(xs -> isempty(xs) ? "—" : @sprintf("%.4e", maximum(xs) * step), grid_errors)
    summary = "| `$op` | $(length(inputs)) | $(counts[1]) | $(counts[2]) | $zeros_out | $overflow_out | $invalid | $mismatches |"
    nearest = [iszero(counts[i]) ? "—" : "$(agreements[i])/$(counts[i])" for i in 1:2]
    grids = [
        "| `$op` | $label | $(nearest[i]) | $(maxstep[i]) | $(maxabs[i]) |" for
        (i, label) in enumerate(("Subnormal range", "Quantization-limited normal range"))
    ]
    return (; ordinary, summary, grids)
end

function exponential_boundary_inputs(inverse, ::Type{D}) where {D}
    T = typeof(HI(one(D)))
    step = BigFloat(nextfloat(zero(T)))
    first_normal = BigFloat(floatmin(T)) / step
    inputs = D[]
    for k in (0, 1, 2, 57, first_normal - 1, first_normal + 1, 4 * first_normal)
        x = D(inverse((BigFloat(k) + BigFloat(0.5)) * step))
        h, l = HILO(x)
        append!(inputs, (D(h, prevfloat(l)), x, D(h, nextfloat(l))))
    end
    push!(inputs, D(inverse(step / 4)), D(inverse(2 * BigFloat(floatmax(T)))))
    return inputs
end

function exponential_accuracy_table(cohort, results)
    summaries = join((r.summary for r in results), "\n")
    grids = join(Iterators.flatten(r.grids for r in results), "\n")
    return """
#### $cohort

| Function | Inputs | Subnormal | Grid-limited normal | Zero | Infinite | NaN | Outcome disagreements |
|:---|---:|---:|---:|---:|---:|---:|---:|
$summaries

| Function | Reference range | Nearest lattice agreements | Worst lattice steps | Worst absolute error |
|:---|:---|---:|---:|---:|
$grids
"""
end

function exponential_rounding_section(D, random_exp, random_exp2)
    # A low component can be one subnormal step away from an exact
    # integer input. Keep that perturbation in the reference evaluation.
    boundaries = setprecision(BigFloat, 1536) do
        (
            exponential_results(exp, exponential_boundary_inputs(log, D), D),
            exponential_results(exp2, exponential_boundary_inputs(log2, D), D),
        )
    end
    return """
### Exponential rounding near the format limits

For `exp` and `exp2`, the main table reports relative working-precision
units for finite results with reference at or above
[`Δ`](../src/glossary.md#glossary-rounding-grid) divided by [`eps(D)`](../src/glossary.md#glossary-eps) for type D.
The threshold here is `Δ / eps($D)`.
The [least positive subnormal](../src/glossary.md#glossary-subnormal) of the underlying float is Δ.
The subnormal range lies below the underlying float's minimum normal.
The [quantization-limited normal range](../src/glossary.md#glossary-grid-limited) lies between that minimum and
`Δ / eps($D)`.

The lattice tables compare the sum of the two returned components with
the nearest multiple of `Δ` in these two ranges. They also show [absolute error](../src/glossary.md#glossary-absolute-error) and error measured in steps of `Δ`. Output outcome counts describe
the returned values and can overlap the reference range counts. A zero
or overflow disagreement compares the outcome with [round-to-nearest](../src/glossary.md#glossary-rounding)
thresholds for the underlying format. Targeted probes use 1536-bit
references to resolve low components as small as the underlying
subnormal spacing.

$(exponential_accuracy_table("Random samples from the main table", (random_exp, random_exp2)))

$(exponential_accuracy_table("Targeted midpoint, zero, and overflow probes", boundaries))
"""
end

# -------------------------------------------------------------- sections --

function scalar_rows(T)
    ulp = BigFloat(eps(T))
    unit() = T(rand())
    sym() = T(2rand() - 1)
    wide() = T((2rand() - 1) * 100)
    positive() = T(rand() * 100 + 1e-6)
    above1() = T(1 + rand() * 100)
    near1() = T(1 + (rand() - 0.5) * 2.0^-30)
    tiny() = T((2rand() - 1) * 2.0^-40)
    nearone() = T(1.0, T === Double64 ? rand() * 2.0^-54 : rand() * 2.0^-25)
    dom2() = T((2rand() - 1) * 2)
    dom9() = T((2rand() - 1) * 9)

    # Double32 results below exp(-70) enter the grid-limited range, where
    # relative working-precision errors are not comparable to ordinary ones.
    exp_sample() = T === Double32 ? T(-70 + 150rand()) : wide()
    exp_domain = T === Double32 ? "(-70, 80) ordinary range" : "(-100, 100) ordinary range"
    exp_results = exponential_results(exp, [exp_sample() for _ in 1:NSAMPLES], T)
    expm1_row = accrow("expm1", expm1, sym, ulp; domain = "(-1, 1)")
    exp2_results = exponential_results(exp2, [wide() for _ in 1:NSAMPLES], T)
    explog = [
        accuracy_row("exp", exp_domain, exp_results.ordinary),
        expm1_row,
        accuracy_row("exp2", "(-100, 100) ordinary range", exp2_results.ordinary),
        accrow("log", log, positive, ulp; domain = "(0, 100)"),
        accrow("log", log, near1, ulp; domain = "1 ± 2⁻³¹"),
        accrow("log1p", log1p, sym, ulp; domain = "(-1, 1)"),
        accrow("log2", log2, positive, ulp; domain = "(0, 100)"),
    ]
    trig = [
        accrow("sin", sin, wide, ulp; domain = "(-100, 100)"),
        accrow("cos", cos, wide, ulp; domain = "(-100, 100)"),
        accrow("tan", tan, sym, ulp; domain = "(-1, 1)"),
        accrow("sin", sin, () -> T(1.47 + 0.2rand()), ulp; domain = "near π/2"),
        accrow("cos", cos, () -> T(1.47 + 0.2rand()), ulp; domain = "near π/2"),
        accrow("cos", cos, () -> T(3.04 + 0.2rand()), ulp; domain = "near π"),
    ]
    arctrig = [
        accrow("asin", asin, sym, ulp; domain = "(-1, 1)"),
        accrow("acos", acos, sym, ulp; domain = "(-1, 1)"),
        accrow("atan", atan, wide, ulp; domain = "(-100, 100)"),
    ]
    hyp = [
        accrow("sinh", sinh, dom2, ulp; domain = "(-2, 2)"),
        accrow("sinh", sinh, dom9, ulp; domain = "(-9, 9)"),
        accrow("cosh", cosh, dom2, ulp; domain = "(-2, 2)"),
        accrow("cosh", cosh, dom9, ulp; domain = "(-9, 9)"),
        accrow("tanh", tanh, dom2, ulp; domain = "(-2, 2)"),
        accrow("tanh", tanh, dom9, ulp; domain = "(-9, 9)"),
        accrow("asinh", asinh, wide, ulp; domain = "(-100, 100)"),
        accrow("asinh", asinh, tiny, ulp; domain = "±2⁻⁴⁰"),
        accrow("acosh", acosh, above1, ulp; domain = "(1, 101)"),
        accrow("acosh", acosh, nearone, ulp; domain = "1 + ε"),
        accrow("atanh", atanh, sym, ulp; domain = "(-1, 1)"),
        accrow("atanh", atanh, tiny, ulp; domain = "±2⁻⁴⁰"),
    ]
    special = [
        accrow("erf", erf, sym, ulp; domain = "(-1, 1)"),
        accrow("erfc", erfc, sym, ulp; domain = "(-1, 1)"),
        accrow("gamma", gamma, () -> T(0.1 + 9.9rand()), ulp; domain = "(0.1, 10)"),
        accrow(
            "ellipk",
            ellipk,
            x -> big(pi) / (2 * DoubleFloats.agm(big"1.0", sqrt(1 - x))),
            unit,
            ulp;
            domain = "(0, 1)",
        ),
        accrow(
            "ellipk",
            ellipk,
            x -> big(pi) / (2 * DoubleFloats.agm(big"1.0", sqrt(1 - x))),
            () -> T(1) - T(2)^T(-20 - 30rand()),
            ulp;
            domain = "1 - 2⁻²⁰⁻⁵⁰",
        ),
    ]
    return explog, trig, arctrig, hyp, special, exponential_rounding_section(T, exp_results, exp2_results)
end

# ---------------------------------------------------- matrix functions --

# Residual-style accuracy for matrix routines: how well defining identities
# hold, in units of the tested format's working precision.
function matres(name, resfn; n = 8, samples = 25)
    errs = Float64[]
    try
        for _ in 1:samples
            push!(errs, resfn(n))
        end
    catch err
        @warn "matrix accuracy row unavailable" name exception = (err, catch_backtrace())
        return @sprintf("| `%s` | %d×%d | — | unavailable | unavailable |", name, n, n)
    end
    sort!(errs)
    return @sprintf("| `%s` | %d×%d | %d | %.2f | %.2f |", name, n, n, samples, errs[(end + 1) ÷ 2], errs[end])
end

resid(T, M) = Float64(BigFloat(maximum(abs.(M))) / BigFloat(eps(T)))

function matrix_rows(T)
    return [
        matres("eigen residual  ‖AV−VΛ‖", n -> begin
            A = rand(T, n, n) .- T(0.5)
            F = eigen(A)
            resid(T, A * F.vectors - F.vectors * Diagonal(F.values)) / n
        end),
        matres("exp∘log roundtrip", n -> begin
            A = rand(T, n, n) .+ Diagonal(fill(T(n), n))
            resid(T, exp(log(A)) - A) / Float64(maximum(abs.(A))) / n
        end),
        matres("sqrt squared", n -> begin
            A = rand(T, n, n) .+ Diagonal(fill(T(n), n))
            resid(T, sqrt(A)^2 - A) / Float64(maximum(abs.(A))) / n
        end),
        matres("sin²+cos²−I", n -> begin
            A = rand(T, n, n) .- T(0.5)
            s, c = sincos(A)
            resid(T, s * s + c * c - I) / n
        end),
    ]
end

function batch32_accuracy()
    rng = MersenneTwister(0x32e1)
    unit = BigFloat(eps(Double32))
    cases = (
        (log2, 0.125f0, 0.875f0),
        (log2, 1.125f0, 8.0f0),
        (log1p, -0.0625f0, 0.0625f0),
        (atan, -1.0f0, 1.0f0),
        (tan, -0.5f0, 0.5f0),
        (sinh, -1.0f0, 1.0f0),
        (tanh, -1.0f0, 1.0f0),
    )
    rows = map(cases) do (f, a, b)
        x = map(1:4096) do i
            h = a + (b - a) * rand(rng, Float32)
            l = i % 8 == 0 ? copysign(Float32(0x1p-90), h) : (rand(rng, Float32) - 0.5f0) * eps(h)
            Double32(h, l)
        end
        y = DoubleFloats.simdmap!(f, similar(x), x)
        errs = [ulps(got, f(BigFloat(t)), unit) for (got, t) in zip(y, x)]
        accuracy_row(string(f), "($a, $b)", errs)
    end
    return scalar_table(rows)
end

# -------------------------------------------------------------- assemble --

vinfo = string(VERSION)
hdr = "| function | domain | samples | median (units) | worst (units) |\n|:---------|:-------|--------:|--------------:|-------------:|"
function sample_table(header, rows)
    counts = [strip(split(row, '|')[4]) for row in rows]
    if all(==(first(counts)), counts) && all(isdigit, first(counts))
        count = first(counts)
        without_count(line) = join(deleteat!(split(line, '|'), 4), '|')
        note = count == string(NSAMPLES) ? "" : "Each row uses $count samples.\n\n"
        return note * join(without_count.(split(header, '\n')), "\n") * "\n" *
               join(without_count.(rows), "\n")
    end
    return header * "\n" * join(rows, "\n")
end
scalar_table(rows) = sample_table(hdr, rows)
mhdr = "| identity | size | samples | median (units) | worst (units) |\n|:---------|:-----|--------:|--------------:|-------------:|"
explog64, trig64, arctrig64, hyp64, special64, rounding64 = scalar_rows(Double64)
matrix64 = matrix_rows(Double64)
explog32, trig32, arctrig32, hyp32, special32, rounding32 = scalar_rows(Double32)
matrix32 = matrix_rows(Double32)

function accuracy_section(name, ulptext, explog, trig, arctrig, hyp, special, rounding, matrix)
    return """
## $name

Scalar errors use a 512-bit [`BigFloat`](../src/glossary.md#glossary-bigfloat)
[reference](../src/glossary.md#glossary-reference-result).
For nonzero references, divide [relative error](../src/glossary.md#glossary-relative-error)
by the [working-precision unit](../src/glossary.md#glossary-working-unit), **one working unit = $ulptext relative**. Each worst value is the
maximum over the listed samples.

### Exponentials and Logarithms

$(scalar_table(explog))

$rounding

### Trigonometric Functions

$(scalar_table(trig))

### Inverse Trigonometric Functions

$(scalar_table(arctrig))

### Hyperbolic and Inverse Hyperbolic Functions

$(scalar_table(hyp))

### Special Functions

[`erf`](../src/glossary.md#glossary-erf), `erfc`, and [`gamma`](../src/glossary.md#glossary-gamma)
are computed via [`Float128`](../src/glossary.md#glossary-float128) before conversion
back to the tested type. The errors below include both steps.

$(scalar_table(special))

### Matrix Functions (identity residuals)

The [eigen residual `AV−VΛ`](../src/glossary.md#glossary-eigen-residual) compares
each computed eigenpair with its defining equation. The matrix rows measure how closely the results satisfy the listed
identities on random matrices. Each residual uses the largest entry
magnitude, divided by dimension and working epsilon. The logarithm
and square root rows also divide by the largest input entry magnitude.
An unavailable row indicates an error during that measurement.

$(sample_table(mhdr, matrix))
"""
end

double64_section = accuracy_section(
    "Double64",
    "2⁻¹⁰⁴ (about 4.9e-32)",
    explog64,
    trig64,
    arctrig64,
    hyp64,
    special64,
    rounding64,
    matrix64,
)
double32_section = accuracy_section(
    "Double32",
    "2⁻⁴⁶ (about 1.4e-14)",
    explog32,
    trig32,
    arctrig32,
    hyp32,
    special32,
    rounding32,
    matrix32,
)

report = """
# DoubleFloats Accuracy Report

*Generated by `docs/reports/accuracies.jl` on Julia $vinfo, $(Dates.today()),
from the source at commit `$srccommit`.*

This report samples a representative subset; **it does not cover all
available functions**.
Each scalar accuracy row uses $NSAMPLES samples unless a different count is shown.

$double64_section

$double32_section
### Double32 vector kernels

These rows use dense, disjoint vectors passed to `DoubleFloats.simdmap!`.
The inputs are sampled by high word, with a low word of magnitude
`2^-90` on every eighth element. The comparison includes both words
of each input in the 512-bit reference. The
[Technical Guide](../src/technicalguide.md#faster-double32-elementary-kernels)
describes the scalar and batch ranges.

$(batch32_accuracy())
"""

outpath = joinpath(@__DIR__, "accuracy_report.md")
open(outpath, "w") do io
    println(io, rstrip(report))
end
println("wrote ", outpath)
