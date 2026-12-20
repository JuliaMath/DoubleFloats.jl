# The regression suite. It defines `SUITE`, in the layout PkgBenchmark and
# AirspeedVelocity expect, and uses only names that exist in every version it
# is asked to compare. Each benchmark is one pass over a vector.
#
# To compare two versions on this machine, see compare.jl.

using BenchmarkTools
using DoubleFloats
using LinearAlgebra

const SUITE = BenchmarkGroup()
const N = 1024

# Deterministic inputs that do not depend on Julia's random streams.
function uniform(n, lo, hi, seed)
    state = UInt64(seed)
    out = Vector{Float64}(undef, n)
    for i in 1:n
        state = state * 0x5851f42d4c957f2d + 0x14057b7ef767814f
        out[i] = lo + (hi - lo) * ((state >> 11) * 0x1.0p-53)
    end
    return out
end

function inputs(::Type{T}, lo, hi, seed = 1) where {T}
    heads = uniform(N, lo, hi, seed)
    tails = uniform(N, -1.0, 1.0, seed + 1)
    unit = eps(HI(one(T))) / 4          # keeps the low word within the pair
    return T[T(h) + T(h) * T(t) * unit for (h, t) in zip(heads, tails)]
end

function sumover(f::F, xs; init = zero(eltype(xs))) where {F}
    acc = init
    @inbounds for x in xs
        acc += f(x)
    end
    return acc
end

function sumover(f::F, xs, ys) where {F}
    acc = zero(eltype(xs))
    @inbounds for i in eachindex(xs, ys)
        acc += f(xs[i], ys[i])
    end
    return acc
end

function countover(f::F, xs, ys) where {F}
    acc = 0
    @inbounds for i in eachindex(xs, ys)
        acc += f(xs[i], ys[i])
    end
    return acc
end

# Function => the range its inputs are drawn from.
const UNARY = (
    exp => (-5.0, 5.0),
    exp2 => (-5.0, 5.0),
    exp10 => (-3.0, 3.0),
    expm1 => (-0.3, 0.3),
    log => (0.1, 20.0),
    log2 => (0.1, 20.0),
    log10 => (0.1, 20.0),
    log1p => (-0.3, 0.3),
    sin => (-3.0, 3.0),
    cos => (-3.0, 3.0),
    tan => (-1.5, 1.5),
    sinpi => (-1.0, 1.0),
    cospi => (-1.0, 1.0),
    asin => (-0.9, 0.9),
    acos => (-0.9, 0.9),
    atan => (-5.0, 5.0),
    sinh => (-3.0, 3.0),
    cosh => (-3.0, 3.0),
    tanh => (-3.0, 3.0),
    asinh => (-5.0, 5.0),
    acosh => (1.1, 9.0),
    atanh => (-0.9, 0.9),
    sqrt => (0.1, 20.0),
    cbrt => (0.1, 20.0),
    inv => (0.1, 20.0),
    abs => (-5.0, 5.0),
    floor => (-50.0, 50.0),
    round => (-50.0, 50.0),
)

const WIDE = (
    "sin, 10 to 100" => (sin, (10.0, 100.0)),
    "cos, 10 to 100" => (cos, (10.0, 100.0)),
    "exp, -600 to 600" => (exp, (-600.0, 600.0)),
    "log, 1e-200 to 1e200" => (log, (1.0e-200, 1.0e200)),
    "sinh, 100 to 700" => (sinh, (100.0, 700.0)),
)

for T in (Double64, Double32)
    name = string(T)
    group = SUITE[name] = BenchmarkGroup()

    xs = inputs(T, 0.5, 2.0, 11)
    ys = inputs(T, 0.5, 2.0, 13)
    zs = inputs(T, 0.5, 2.0, 17)
    arithmetic = group["arithmetic"] = BenchmarkGroup()
    for f in (+, -, *, /, hypot, min)
        arithmetic[string(f)] = @benchmarkable sumover($f, $xs, $ys)
    end
    arithmetic["fma"] = @benchmarkable begin
        acc = zero($T)
        @inbounds for i in eachindex($xs)
            acc += fma($xs[i], $ys[i], $zs[i])
        end
        acc
    end
    # The accumulator takes the type the mixed operation returns.
    mixed_add_zero = zero(typeof(first(xs) + 1.5))
    mixed_mul_zero = zero(typeof(first(xs) * 1.5))
    arithmetic["x + Float64"] = @benchmarkable sumover(x -> x + 1.5, $xs; init = $mixed_add_zero)
    arithmetic["x * Float64"] = @benchmarkable sumover(x -> x * 1.5, $xs; init = $mixed_mul_zero)
    if T === Double32
        # Use the same result and accumulator type on both revisions.
        # Keep the widening inside the timed operation.
        arithmetic["Double64(x) * Float64"] =
            @benchmarkable sumover(x -> Double64(x) * 1.5, $xs; init = zero(Double64))
    end
    arithmetic["x ^ 3"] = @benchmarkable sumover(x -> x^3, $xs)
    arithmetic["x ^ y"] = @benchmarkable sumover(^, $xs, $ys)
    arithmetic["sum"] = @benchmarkable sum($xs)
    arithmetic["from words"] = @benchmarkable sumover(x -> $T(HI(x), LO(x)), $xs)

    compare = group["compare"] = BenchmarkGroup()
    for f in (==, <, isless, isequal)
        compare[string(f)] = @benchmarkable countover($f, $xs, $ys)
    end
    compare["sort"] = @benchmarkable sort($xs)
    compare["x < Float64"] = @benchmarkable countover(<, $xs, $(HI.(ys)))

    scalar = group["scalar"] = BenchmarkGroup()
    batch = group["batch"] = BenchmarkGroup()
    for (f, (lo, hi)) in UNARY
        v = inputs(T, lo, hi, 19)
        scalar[string(f)] = @benchmarkable sumover($f, $v)
        dest = similar(v)
        batch[string(f)] = @benchmarkable DoubleFloats.simdmap!($f, $dest, $v)
    end
    for (label, (f, (lo, hi))) in WIDE
        T === Double32 && hi > 80 && continue
        v = inputs(T, lo, hi, 23)
        scalar[label] = @benchmarkable sumover($f, $v)
    end
    scalar["atan(y, x)"] = @benchmarkable sumover(atan, $xs, $ys)
    broadcastdest = similar(xs)
    batch["broadcast exp"] = @benchmarkable $broadcastdest .= exp.($xs)

    text = group["text"] = BenchmarkGroup()
    short = xs[1:64]
    # Both revisions parse the same decimal data. The text produced by
    # each revision is timed separately in the string benchmark.
    strings = [string(h, "50123456789012") for h in uniform(64, 0.5, 2.0, 11)]
    text["string"] = @benchmarkable foreach(string, $short)
    text["parse"] = @benchmarkable foreach(s -> parse($T, s), $strings)
    # Summed as Float64: a pair accumulator would time the conversion of
    # each Float64 back to the pair as well.
    if T === Double64
        text["Float64"] = @benchmarkable sumover(Float64, $xs; init = 0.0)
    end
    text["BigFloat"] = @benchmarkable foreach(BigFloat, $short)

    matrices = group["matrix"] = BenchmarkGroup()
    A = reshape(inputs(T, -1.0, 1.0, 29)[1:256], 16, 16)
    B = reshape(inputs(T, -1.0, 1.0, 31)[1:256], 16, 16)
    v = inputs(T, -1.0, 1.0, 37)[1:16]
    matrices["A * B, 16"] = @benchmarkable $A * $B
    matrices["A * v, 16"] = @benchmarkable $A * $v
    matrices["dot, 1024"] = @benchmarkable dot($xs, $ys)
    matrices["exp(A), 8"] = @benchmarkable exp($(A[1:8, 1:8]))
    matrices["lu, 16"] = @benchmarkable lu($A)
    matrices["A \\ v, 16"] = @benchmarkable $A \ $v

    # Operations the 2.0.0 reassessment (docs/reassessed.md) targets.
    more = group["reassess"] = BenchmarkGroup()
    M = reshape(inputs(T, -1.0, 1.0, 41)[1:1024], 32, 32)
    A64 = [M M; M M]
    B64 = [M' M; M M']
    v64 = inputs(T, -1.0, 1.0, 43)[1:64]
    y64 = similar(v64)
    more["A' * B, 64"] = @benchmarkable $A64' * $B64
    more["mul!(y, A, x), 64"] = @benchmarkable mul!($y64, $A64, $v64)
    more["hash"] = @benchmarkable foldl((h, x) -> hash(x, h), $xs; init = UInt(0))
    wide = inputs(T, -3.0, 3.0, 47)
    more["coth"] = @benchmarkable sumover(coth, $(inputs(T, 0.1, 5.0, 53)))
    more["cot"] = @benchmarkable sumover(cot, $(inputs(T, 0.1, 3.0, 59)))
    more["cis"] = @benchmarkable sumover(x -> real(cis(x)), $wide)
    more["mod2pi"] = @benchmarkable sumover(mod2pi, $(inputs(T, 7.0, 1000.0, 61)))
    more["mod2pi, negative"] = @benchmarkable sumover(mod2pi, $(inputs(T, -1000.0, -7.0, 67)))
    zs = Complex{T}.(wide, inputs(T, -3.0, 3.0, 71))
    for f in (sin, cos, exp)
        more["complex " * string(f)] = @benchmarkable sumover(z -> real($f(z)), $zs; init = zero($T))
    end
    more["clamp.(v, Float64, Float64)"] = @benchmarkable clamp.($wide, -1.0, 1.0)
    more["x - Float64"] = @benchmarkable sumover(x -> x - 1.5, $xs; init = $mixed_add_zero)
    ints = round.(inputs(T, -1.0e6, 1.0e6, 73))
    more["Int128"] = @benchmarkable sum(Int128, $ints)
end

let more = SUITE["words"] = BenchmarkGroup()
    a = uniform(N, 0.5, 2.0, 79)
    b = uniform(N, 0.5, 2.0, 83)
    dest = Vector{Double64}(undef, N)
    for (name, f) in (("add2", DoubleFloats.add2), ("mul2", DoubleFloats.mul2))
        more[name] = @benchmarkable map!($f, $dest, $a, $b)
    end
end

let more = SUITE["random"] = BenchmarkGroup()
    for T in (Double64, Double32)
        dest = Vector{T}(undef, N)
        more[string(T)] = @benchmarkable (for i in eachindex($dest); @inbounds $dest[i] = rand($T); end)
    end
end

let T = Double16, more = SUITE["Double16"] = BenchmarkGroup()
    xs = T.(uniform(N, 0.5, 2.0, 89))
    ys = T.(uniform(N, 0.5, 2.0, 97))
    more["-"] = @benchmarkable sumover(-, $xs, $ys)
    more["fld"] = @benchmarkable sumover(fld, $xs, $ys)
    more["mod"] = @benchmarkable sumover(mod, $xs, $ys)
end

if isdefined(DoubleFloats, :GPUDouble32)
    let T = DoubleFloats.GPUDouble32, more = SUITE["GPUDouble32 host"] = BenchmarkGroup()
        xs = T.(inputs(Double32, 0.5, 2.0, 101))
        ys = T.(inputs(Double32, 0.5, 2.0, 103))
        dest = similar(xs)
        more["^"] = @benchmarkable map!(^, $dest, $xs, $ys)
        for f in (sin, sinh, tanh)
            more[string(f)] = @benchmarkable map!($f, $dest, $xs)
        end
    end
end
