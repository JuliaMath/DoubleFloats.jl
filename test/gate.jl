# julia --project=ENV test/gate.jl [samples per input class]
# julia --project=ENV test/gate.jl --selftest
# julia --project=ENV test/gate.jl --device-power-baseline
module ReplacementGate

using DoubleFloats, Printf, Quadmath, Statistics, Test

include("support/reference.jl")
include("support/splitmix.jl")

const UNIT = workingunit(Double64)
const WIDE_LIMIT = DoubleFloats._ELEMENTARY_FORWARD_LIMIT

# Verify exact representability directly with the two words. Subtracting
# the high word from the rounded sum is exact for a normalized pair.
function fits128(x::Double64)
    h, l = Float128.(HILO(x))
    return (h + l) - h == l
end
fits128(x::ComplexDF64) = fits128(real(x)) && fits128(imag(x))
fits128(xs::Tuple) = all(fits128, xs)

function bigword(x::Float64)
    if issubnormal(x)
        m = reinterpret(UInt64, abs(x))
        y = ldexp(BigFloat(m), -1074)
        return signbit(x) ? -y : y
    end
    return BigFloat(x)
end

function exact_input(x::Double64)
    h, l = HILO(x)
    return iszero(reinterpret(UInt64, abs(l))) ? bigword(h) : bigword(h) + bigword(l)
end
exact_input(x::ComplexDF64) = complex(exact_input(real(x)), exact_input(imag(x)))
exact_input(xs::Tuple) = map(exact_input, xs)

function gate_error(got, want)
    isequal(got, want) && return 0.0
    if !isfinite(got) || !isfinite(want) || iszero(want)
        return Inf
    end
    return Float64(abs(got - want) / (UNIT * abs(want)))
end
function gate_error(got::Tuple, want::Tuple)
    return maximum(gate_error.(got, want))
end

function seam_error(left, right, want)
    isequal(left, right) && return 0.0
    iszero(want) && return Inf
    return Float64(abs(left - right) / (UNIT * abs(want)))
end
seam_error(left::Tuple, right::Tuple, want::Tuple) = maximum(seam_error.(left, right, want))

attempt(f, args) = try
    f(args...)
catch err
    err isa DomainError || rethrow()
    DomainError
end

function compare(f, args, expected)
    value = attempt(f, args)
    value === DomainError && return expected === DomainError ? 0.0 : Inf
    expected === DomainError && return Inf
    return gate_error(exact_input(value), expected)
end

# Both operands run through the same preallocated loop. Allocation by
# the kernel is still included. Alternate timing order after warming.
@noinline function sweep!(f, outputs, inputs)
    for i in eachindex(inputs)
        @inbounds outputs[i] = f(inputs[i]...)
    end
    return outputs
end

function timings(candidate, baseline, inputs; repeats = 9)
    repeats > 0 || throw(ArgumentError("repeats must be positive"))
    a = Vector{typeof(candidate(first(inputs)...))}(undef, length(inputs))
    b = Vector{typeof(baseline(first(inputs)...))}(undef, length(inputs))
    sweep!(candidate, a, inputs)
    sweep!(baseline, b, inputs)
    first_ns, second_ns = Float64[], Float64[]
    for i in 1:repeats
        if isodd(i)
            t = @elapsed sweep!(candidate, a, inputs)
            r = @elapsed sweep!(baseline, b, inputs)
        else
            r = @elapsed sweep!(baseline, b, inputs)
            t = @elapsed sweep!(candidate, a, inputs)
        end
        push!(first_ns, 1e9 * t / length(inputs))
        push!(second_ns, 1e9 * r / length(inputs))
    end
    return (; candidate_ns = median(first_ns), baseline_ns = median(second_ns),
        candidate_bytes = (@allocated sweep!(candidate, a, inputs)),
        baseline_bytes = (@allocated sweep!(baseline, b, inputs)))
end

"""
Measure a candidate on two input classes. `sample(rng, wide)` supplies
finite arguments for the requested class. Each named probe contributes to
its own class maximum. Seams are `(arguments, alternate, sum_of_bounds)`
and use the reference magnitude as the error scale. Set reference precision
high enough to hold the widest supplied input before running the oracle.
"""
function qualify(candidate, baseline, oracle, sample; samples = 1_000_000,
        probes = (), seams = (), precision = 256, seed = 0xa148fe91)
    samples > 0 || throw(ArgumentError("samples must be positive"))
    rng = SplitMix64(UInt64(seed))
    timing_inputs = [sample(rng, isodd(i)) for i in 1:min(samples, 4096)]
    maxima, baseline_maxima = zeros(2), zeros(2)
    probe_results, seam_results = Pair{String,Float64}[], Float64[]
    setprecision(BigFloat, precision) do
        function check(args, class)
            want = attempt(oracle, exact_input(args))
            err = compare(candidate, args, want)
            maxima[class] = max(maxima[class], err)
            baseline_maxima[class] = max(baseline_maxima[class], compare(baseline, args, want))
            return err
        end
        for class in 1:2, _ in 1:samples
            args = sample(rng, class == 2)
            fits128(args) == (class == 1) || error("sample belongs to the wrong input class")
            check(args, class)
        end
        for (name, args) in probes
            push!(probe_results, name => check(args, fits128(args) ? 1 : 2))
        end
        for (args, other, bound) in seams
            left, right = exact_input(candidate(args...)), exact_input(other(args...))
            want = oracle(exact_input(args)...)
            push!(seam_results, seam_error(left, right, want) / bound)
        end
    end
    speed = timings(candidate, baseline, timing_inputs)
    passed = (within_113 = maxima[1] <= 1, wide = maxima[2] <= WIDE_LIMIT,
        seams = all(<=(1), seam_results), speed = speed.candidate_ns <= speed.baseline_ns)
    return (; maxima = Tuple(maxima), baseline_maxima = Tuple(baseline_maxima),
        probe_results, seam_results, speed, passed)
end

function operand(rng, wide, a, b)
    h = fma(b - a, unitfloat!(rng), a)
    # A geometric distribution of low words across the sparse class.
    l = wide ? ldexp(h, -114 - Int(next!(rng) % UInt64(48))) :
        (0.25 + 0.24 * unitfloat!(rng)) * eps(h)
    return Double64(h, l)
end

# One-ULP neighbours on both sides of a feature, interleaved with an
# ordinary interval. Domains and singularities are supplied by each case.
function biased_operand(rng, wide, a, b, anchors)
    next!(rng) % UInt64(4) != 0 && return operand(rng, wide, a, b)
    h = anchors[1 + Int(next!(rng) % UInt64(length(anchors)))]
    h = clamp(isodd(next!(rng)) ? prevfloat(h) : nextfloat(h), nextfloat(a), prevfloat(b))
    return operand(rng, wide, h, h)
end

function print_row(name, result)
    s = result.speed
    @printf("%-17s %9.3g %9.3g %9.2f %9.2f  %s\n", name, result.maxima..., s.candidate_ns,
        s.baseline_ns, join([k for (k, v) in pairs(result.passed) if !v], ", "))
end

function calibrate(samples)
    uni(a, b, anchors) = (rng, wide) -> (biased_operand(rng, wide, a, b, anchors),)
    quad(f) = x -> Double64(f(Float128(x)))
    nearone = Double64(1.0, -0x1p-120)
    remote = Double64(1.0, 0x1p-120)
    cases = (
        ("sin, circular", sin, quad(sin), sin, uni(0.1, 6.0, (Float64(pi),)), ()),
        ("sin, wide", quad(sin), quad(sin), sin, uni(7.0, 100.0, (Float64(3pi),)), ()),
        ("asin", quad(asin), quad(asin), asin, uni(0.01, 1.0, (1.0,)), ()),
        ("acos", quad(acos), quad(acos), acos, uni(0.01, 1.0, (1.0,)), ("remote acos endpoint" => (nearone,),)),
        ("sinpi, product", quad(sinpi), quad(sinpi), sinpi, uni(0.1, 2.0, (1.0,)),
            ("remote integer offset" => (remote,),)),
        ("sinh, shoulder", x -> Double64(sinh(Float128(x))), x -> Double64(sinh(Float128(x))), sinh,
            uni(709.0, 710.47, (709.0, 710.47)), ()),
        ("atan, binary", atan, atan, atan,
            (rng, wide) -> (operand(rng, wide, 0.1, 2.0), operand(rng, wide, 0.1, 2.0)), ()),
    )
    println("Route             error≤113 error>113   cand ns   base ns  missed conditions")
    for (name, candidate, baseline, oracle, sample, probes) in cases
        print_row(name, qualify(candidate, baseline, oracle, sample; samples, probes))
    end
end

function device_power_baseline()
    pair_power(x, y) = exp2(y * log2(x))
    T = GPUDouble32
    rng = SplitMix64(0xd064)
    bases = [T(1f0 + Float32(unitfloat!(rng)), Float32((unitfloat!(rng) - 0.5) * eps(Float32)))
             for _ in 1:2048]
    original = Base.get_zero_subnormals()
    try
        for flush in (false, true)
            @assert Base.set_zero_subnormals(flush)
            @testset "Two-word power baseline, flush = $flush" begin
                for target in (-102, -100, 1, 120, 126)
                    inputs = [(x, T(Double32(target / log2(exactbig(x))))) for x in bases]
                    error = maximum(inputs) do (x, y)
                        want = exp2(exactbig(y) * log2(exactbig(x)))
                        relerr(pair_power(x, y), want)
                    end
                    result = timings(^, pair_power, inputs)
                    @printf("%4d  baseline %6.2f units, %6.2f ns/input; native %6.2f ns/input, %d bytes\n",
                        target, error, result.baseline_ns, result.candidate_ns, result.candidate_bytes)
                    @test (error <= WIDE_LIMIT) == (target == 1)
                end
            end
        end
    finally
        Base.set_zero_subnormals(original)
    end
end

function selftest()
    @testset "Float128 replacement gate" begin
        @test fits128((Double64(1, 0x1p-52),))
        @test !fits128((Double64(1, 0x1p-120),))
        @test !fits128((ComplexDF64(1, Double64(1, 0x1p-120)),))
        draw(rng, wide) = (operand(rng, wide, 0.5, 2.0),)
        widen(x) = Double64(Float128(x))
        good = qualify(identity, widen, identity, draw; samples = 32,
            seams = (((Double64(1),), identity, 2.225),))
        @test good.maxima == (0, 0)
        @test good.baseline_maxima[2] > 0
        @test good.passed.seams
        bad = qualify(widen, identity, identity, draw; samples = 32,
            probes = ("remote low word" => (Double64(1, 0x1p-114),),),
            seams = (((Double64(1),), x -> x + 1, 2.225),))
        @test bad.maxima[1] == 0
        @test bad.maxima[2] > 0
        @test !bad.passed.seams
        @test only(bad.probe_results).second > 0
        @test compare(sqrt, (Double64(-1),), DomainError) == 0
        @test gate_error(BigFloat(-0.0), BigFloat(0.0)) == Inf
        @test seam_error((big"1.0", big"0.0"), (big"1.0", big"1.0"), (big"1.0", big"0.0")) == Inf
        @test exact_input(DoubleFloats.unsafe_double(Float64, 0.0, nextfloat(0.0))) == ldexp(BigFloat(1), -1074)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    if ARGS == ["--selftest"]
        selftest()
    elseif ARGS == ["--device-power-baseline"]
        device_power_baseline()
    else
        calibrate(isempty(ARGS) ? 1_000_000 : parse(Int, only(ARGS)))
    end
end

end # module
