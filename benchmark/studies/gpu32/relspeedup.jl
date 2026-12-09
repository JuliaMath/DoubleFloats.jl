# Run with a CUDA environment that loads DoubleFloats from the measured checkout.
# julia --project=test/gpu32 benchmark/studies/gpu32/relspeedup.jl results.tsv

using CUDA, DoubleFloats

include(joinpath(@__DIR__, "..", "relspeedup.jl"))

const DEVICE_LENGTH = 1 << 22
const TRIALS = 15
# Use literal Float32 operands so the broadcast closure is a bitstype.
const DEVICE_WORD_OPERATIONS = Dict(
    "+ word" => (x -> x + 1.5f0),
    "- word" => (x -> x - 1.5f0),
    "* word" => (x -> x * 1.5f0),
    "/ word" => (x -> x / 1.5f0),
)

device_input(xs) = CuArray(repeat(GPUDouble32.(xs), DEVICE_LENGTH ÷ length(xs)))
exact_value(x) = BigFloat(HI(x)) + BigFloat(LO(x))

function agrees(got, want)
    gh, wh = HI(got), HI(want)
    isfinite(gh) && isfinite(wh) || return isequal(gh, wh)
    reference = exact_value(want)
    return abs(exact_value(got) - reference) <= ldexp(abs(reference), -40)
end

function measure_device(f, xs, ys)
    a = device_input(xs)
    b = ys === nothing ? nothing : device_input(ys)
    out = b === nothing ? f.(a) : f.(a, b)
    eltype(out) === GPUDouble32 || error("Unexpected device result type $(eltype(out))")
    run() = b === nothing ? (out .= f.(a)) : (out .= f.(a, b))
    CUDA.@sync run()
    elapsed = minimum(CUDA.@elapsed(CUDA.@sync(run())) for _ in 1:TRIALS)
    got = Array(view(out, 1:length(xs)))
    want = ys === nothing ? map(f, xs) : map(f, xs, ys)
    return elapsed * 1e9 / DEVICE_LENGTH, count(agrees.(got, want)), length(want)
end

function write_device_report(path)
    CUDA.functional(true) || error("CUDA is unavailable")
    load_workloads()
    Base.invokelatest() do
        open(path, "w") do io
            println(io, "# Julia ", VERSION, ", CUDA.jl ", pkgversion(CUDA), ", ", CUDA.name(CUDA.device()))
            println(io, "function\tdomain\tdevice_ns\tagree\ttotal")
            foreach_workload(Double32, DOMAINS32) do name, label, _, f, xs, ys
                ns, agree, total = measure_device(get(DEVICE_WORD_OPERATIONS, name, f), xs, ys)
                println(io, join((name, label, ns, agree, total), '\t'))
                flush(io)
            end
        end
    end
end

length(ARGS) == 1 || error("usage: relspeedup.jl OUTPUT.tsv")
write_device_report(only(ARGS))
