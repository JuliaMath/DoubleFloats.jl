# Relative speed of the CPU math functions in two versions of DoubleFloats,
# over input domains chosen from the 2.0 fast paths and from outside them.
#
#     julia benchmark/studies/relspeedup.jl A B [ROUNDS] > results.tsv
#
# A and B are versions as in benchmark/compare.jl: a registered version, `rev:NAME`,
# or `path:DIR`. Each round runs A then B in fresh processes and every entry keeps
# its minimum time. The TSV has one row per (type, function, domain): the columns are
# type, function, domain, inside, A and B in ns per call. `inside` is `in` where the
# domain lies inside the 2.0 fast path for that function and type (the ranges in
# src/elementary/double32.jl, trig.jl, hyperbolic.jl, explog.jl, fast_explog.jl and
# widened.jl), `out` where it lies outside, and `any` where the function has no
# input-dependent fast path.
#
# Run it with the Julia you want to measure, for example `julia +1.12`, pinned to
# one core with `taskset -c 2`.

using Serialization

const REPOSITORY = "https://github.com/JuliaMath/DoubleFloats.jl"

# --- domains -------------------------------------------------------------------

# (label, lo, hi, inside, spacing): spacing is :lin or :log (log-uniform in |x|).
D(label, lo, hi, inside = :in, spacing = :lin) = (label, lo, hi, inside, spacing)

const DOMAINS64 = Dict(
    "exp" => [D("-5 to 5", -5, 5), D("-600 to 600", -600, 600), D("-740 to -680", -740, -680, :out)],
    "exp2" => [D("-5 to 5", -5, 5, :any), D("-900 to 900", -900, 900, :any)],
    "exp10" => [D("-3 to 3", -3, 3, :any), D("-300 to 300", -300, 300, :any)],
    "expm1" => [D("-0.3 to 0.3", -0.3, 0.3), D("-1 to 1", -1, 1), D("1.5 to 20", 1.5, 20, :out)],
    "log" => [D("0.1 to 20", 0.1, 20), D("1e-100 to 1e100", 1e-100, 1e100, :in, :log), D("1e-300 to 1e-160", 1e-300, 1e-160, :out, :log), D("1e160 to 1e300", 1e160, 1e300, :out, :log)],
    "log2" => [D("0.1 to 20", 0.1, 20), D("1e-100 to 1e100", 1e-100, 1e100, :in, :log), D("1e-300 to 1e-160", 1e-300, 1e-160, :out, :log)],
    "log10" => [D("0.1 to 20", 0.1, 20, :any), D("1e-100 to 1e100", 1e-100, 1e100, :any, :log)],
    "log1p" => [D("-0.1 to 0.1", -0.1, 0.1), D("0.2 to 20", 0.2, 20, :out), D("1e-300 to 1e-5", 1e-300, 1e-5, :in, :log)],
    "sin" => [D("-0.09 to 0.09", -0.09, 0.09), D("-6.2 to 6.2", -6.2, 6.2), D("10 to 100", 10, 100, :out)],
    "cos" => [D("-0.09 to 0.09", -0.09, 0.09), D("-6.2 to 6.2", -6.2, 6.2), D("10 to 100", 10, 100, :out)],
    "tan" => [D("-0.5 to 0.5", -0.5, 0.5), D("0.6 to 1.5", 0.6, 1.5), D("-6.2 to 6.2", -6.2, 6.2), D("10 to 100", 10, 100, :out)],
    "sinpi" => [D("-1 to 1", -1, 1, :any), D("10 to 60", 10, 60, :any)],
    "cospi" => [D("-1 to 1", -1, 1, :any), D("10 to 60", 10, 60, :any)],
    "asin" => [D("-0.5 to 0.5", -0.5, 0.5), D("0.9 to 1", 0.9, 1.0)],
    "acos" => [D("-0.5 to 0.5", -0.5, 0.5), D("0.9 to 1", 0.9, 1.0)],
    "atan" => [D("1e-300 to 1e-17", 1e-300, 1e-17, :in, :log), D("-1 to 1", -1, 1), D("1 to 1e6", 1, 1e6, :in, :log)],
    "sinh" => [D("-1 to 1", -1, 1), D("-5 to 5", -5, 5), D("40 to 700", 40, 700), D("709 to 710", 709, 710, :out)],
    "cosh" => [D("-1 to 1", -1, 1), D("-5 to 5", -5, 5), D("40 to 700", 40, 700), D("709 to 710", 709, 710, :out)],
    "tanh" => [D("-1 to 1", -1, 1), D("1 to 3", 1, 3), D("3 to 20", 3, 20)],
    "asinh" => [D("-5 to 5", -5, 5), D("-64 to 64", -64, 64), D("1e17 to 1e300", 1e17, 1e300, :in, :log)],
    "acosh" => [D("1.0001 to 1.5", 1.0001, 1.5), D("1.5 to 64", 1.5, 64), D("1e17 to 1e300", 1e17, 1e300, :in, :log)],
    "atanh" => [D("-0.5 to 0.5", -0.5, 0.5), D("0.5 to 0.99", 0.5, 0.99), D("0.999999 to 1", 0.999999, 1 - 1e-12)],
    "sqrt" => [D("0.1 to 2", 0.1, 2, :any), D("1e-200 to 1e200", 1e-200, 1e200, :any, :log)],
    "cbrt" => [D("0.1 to 20", 0.1, 20, :any), D("1e-200 to 1e200", 1e-200, 1e200, :any, :log)],
    "inv" => [D("0.1 to 2", 0.1, 2, :any), D("1e-200 to 1e200", 1e-200, 1e200, :any, :log)],
)

const DOMAINS32 = Dict(
    "exp" => [D("-60 to 80", -60, 80), D("-87 to -65", -87, -65, :out), D("81 to 88", 81, 88, :out)],
    "exp2" => [D("-90 to 110", -90, 110), D("113 to 127", 113, 127, :out)],
    "exp10" => [D("-3 to 3", -3, 3, :any), D("-30 to 30", -30, 30, :any)],
    "expm1" => [D("-0.5 to 0.5", -0.5, 0.5), D("1 to 20", 1, 20, :out)],
    "log" => [D("0.15 to 0.85", 0.15, 0.85), D("1.2 to 8", 1.2, 8), D("0.9 to 1.1", 0.9, 1.1, :out), D("10 to 1e30", 10, 1e30, :out, :log)],
    "log2" => [D("0.15 to 0.85", 0.15, 0.85), D("1.2 to 8", 1.2, 8), D("0.9 to 1.1", 0.9, 1.1, :out), D("10 to 1e30", 10, 1e30, :out, :log)],
    "log10" => [D("0.1 to 20", 0.1, 20), D("1e-30 to 0.05", 1e-30, 0.05, :out, :log), D("50 to 1e30", 50, 1e30, :out, :log)],
    "log1p" => [D("-0.06 to 0.06", -0.06, 0.06), D("0.1 to 20", 0.1, 20, :out)],
    "sin" => [D("-4 to 4", -4, 4), D("10 to 30", 10, 30, :out), D("50 to 1000", 50, 1000, :out), D("1e-6 to 1e-4", 1e-6, 1e-4, :out, :log)],
    "cos" => [D("-4 to 4", -4, 4), D("10 to 30", 10, 30, :out), D("50 to 1000", 50, 1000, :out), D("1e-6 to 1e-4", 1e-6, 1e-4, :out, :log)],
    "tan" => [D("-0.5 to 0.5", -0.5, 0.5), D("0.6 to 1.5", 0.6, 1.5, :out)],
    "sinpi" => [D("-1 to 1", -1, 1, :any), D("10 to 60", 10, 60, :any)],
    "cospi" => [D("-1 to 1", -1, 1, :any), D("10 to 60", 10, 60, :any)],
    "asin" => [D("-0.5 to 0.5", -0.5, 0.5, :any), D("0.9 to 1", 0.9, 1.0, :any)],
    "acos" => [D("-0.5 to 0.5", -0.5, 0.5, :any), D("0.9 to 1", 0.9, 1.0, :any)],
    "atan" => [D("-1 to 1", -1, 1), D("1.5 to 10", 1.5, 10, :out), D("1e-6 to 1e-3", 1e-6, 1e-3)],
    "sinh" => [D("-1 to 1", -1, 1), D("1.5 to 10", 1.5, 10, :out), D("20 to 80", 20, 80, :out)],
    "cosh" => [D("-1 to 1", -1, 1), D("1.5 to 10", 1.5, 10, :out), D("20 to 80", 20, 80, :out)],
    "tanh" => [D("-1 to 1", -1, 1), D("1.5 to 10", 1.5, 10, :out)],
    "asinh" => [D("-5 to 5", -5, 5, :any), D("1e10 to 1e30", 1e10, 1e30, :any, :log)],
    "acosh" => [D("1.0001 to 1.5", 1.0001, 1.5, :any), D("1.5 to 64", 1.5, 64, :any)],
    "atanh" => [D("-0.5 to 0.5", -0.5, 0.5, :any), D("0.5 to 0.99", 0.5, 0.99, :any)],
    "sqrt" => [D("0.1 to 2", 0.1, 2, :any), D("1e-30 to 1e30", 1e-30, 1e30, :any, :log)],
    "cbrt" => [D("0.1 to 20", 0.1, 20, :any), D("1e-30 to 1e30", 1e-30, 1e30, :any, :log)],
    "inv" => [D("0.1 to 20", 0.1, 20), D("1e-20 to 1e-3", 1e-20, 1e-3, :out, :log), D("1e3 to 1e20", 1e3, 1e20, :out, :log)],
)

# --- worker --------------------------------------------------------------------

function load_workloads()
    Core.eval(Main, :(using DoubleFloats))
    @eval Main begin
        function uniform(n, seed)
            state = UInt64(seed)
            out = Vector{Float64}(undef, n)
            for i in 1:n
                state = state * 0x5851f42d4c957f2d + 0x14057b7ef767814f
                out[i] = (state >> 11) * 0x1.0p-53
            end
            return out
        end

        function draw(T, lo, hi, spacing, seed, n = 1024)
            u = uniform(n, seed)
            t = uniform(n, seed + 1)
            xs = if spacing === :log
                # log-uniform magnitudes between lo and hi, which are positive
                [exp(log(lo) + (log(hi) - log(lo)) * v) for v in u]
            else
                [lo + (hi - lo) * v for v in u]
            end
            F = T === Double64 ? Float64 : Float32
            unit = eps(F) / 4              # keeps the low word within the pair
            return T[T(F(x)) + T(F(x)) * T(F(2t[i] - 1)) * T(unit) for (i, x) in enumerate(xs)]
        end

        function loop!(f::F, dest, xs) where {F}
            @inbounds for i in eachindex(xs)
                dest[i] = f(xs[i])
            end
            return dest
        end

        function loop!(f::F, dest, xs, ys) where {F}
            @inbounds for i in eachindex(xs, ys)
                dest[i] = f(xs[i], ys[i])
            end
            return dest
        end

        negated(xs) = map(-, xs)

        # Keep the sum with -x away from the exact zero of the cancellation case.
        function near_cancellation(a::Vector{T}) where {T}
            F = typeof(HI(first(a)))
            return [-x * (one(T) - T(2) * T(eps(F)) * T(2 * i / length(a))) for (i, x) in enumerate(a)]
        end

        function signed(xs, seed)
            u = uniform(length(xs), seed)
            return [u[i] < 0.5 ? -xs[i] : xs[i] for i in eachindex(xs)]
        end

        # The four operations on two pairs. A pair operation runs a bare kernel and
        # takes a slower total form where the result is zero, infinite or NaN (and, for
        # division, where the numerator is below `_small` or above `_big`); the
        # `out` entries are the inputs that take it. `scale` sets the magnitudes:
        # `wide` keeps every product and quotient of the drawn values finite.
        function binary_entries(T, near_words)
            F = T === Double64 ? Float64 : Float32
            wide = T === Double64 ? (1e-100, 1e100) : (1e-15, 1e15)
            huge = (0.6 * floatmax(F), 0.9 * floatmax(F))
            big = T === Double64 ? (1e200, 1e300) : (1e20, 1e30)
            tiny = T === Double64 ? (1e-300, 1e-200) : (1e-30, 1e-20)
            a = draw(T, 0.5, 2.0, :lin, 11)
            b = draw(T, 0.5, 2.0, :lin, 13)
            wx = signed(draw(T, wide..., :log, 11), 5)
            wy = signed(draw(T, wide..., :log, 13), 7)
            hx = draw(T, huge..., :lin, 11)
            hy = draw(T, huge..., :lin, 13)
            bx = draw(T, big..., :log, 11)
            tx = draw(T, tiny..., :log, 11)
            nearneg = near_words === nothing ? near_cancellation(a) : [T(hi, lo) for (hi, lo) in near_words]
            return [
                ("+", +, a, b, "0.5 to 2", "in"),
                ("+", +, wx, wy, "wide magnitudes, random signs", "in"),
                ("+", +, a, nearneg, "near cancellation, y = -x(1 - δ)", "in"),
                ("+", +, a, negated(a), "exact cancellation, y = -x", "out"),
                ("+", +, hx, hy, "sum overflows", "out"),
                ("-", -, a, b, "0.5 to 2", "in"),
                ("-", -, wx, wy, "wide magnitudes, random signs", "in"),
                ("-", -, a, negated(nearneg), "near cancellation, y = x(1 - δ)", "in"),
                ("-", -, a, a, "exact cancellation, y = x", "out"),
                ("-", -, hx, negated(hy), "difference overflows", "out"),
                ("*", *, a, b, "0.5 to 2", "in"),
                ("*", *, wx, wy, "wide magnitudes, random signs", "in"),
                ("*", *, bx, bx, "product overflows", "out"),
                ("*", *, tx, tx, "product underflows", "out"),
                ("/", /, a, b, "0.5 to 2", "in"),
                ("/", /, wx, wy, "wide magnitudes, random signs", "in"),
                ("/", /, tx, b, "numerator below the scaling threshold", "out"),
                ("/", /, bx, tx, "quotient overflows", "out"),
                ("/", /, hx, hy, "numerator above the scaling threshold", "out"),
                ("+ word", x -> x + F(1.5), a, nothing, "Double + 1.5", "in"),
                ("- word", x -> x - F(1.5), a, nothing, "Double - 1.5", "in"),
                ("* word", x -> x * F(1.5), a, nothing, "Double * 1.5", "in"),
                ("/ word", x -> x / F(1.5), a, nothing, "Double / 1.5", "in"),
            ]
        end

        # Integer-valued quotients and remainders. 2.0 forms the quotient and
        # remainder exactly. For Double64 it divides in a 128-bit unsigned
        # integer when all four words of the operands lie within 126 bits of one
        # another, and in BigInt otherwise; for Double32 it divides in a
        # fixed-width 32-bit limb integer whatever the operands are. 1.12.0
        # truncates or floors the rounded quotient `x / y`.
        function divrem_entries(T)
            ops = ((div, "div"), (rem, "rem"), (fld, "fld"), (cld, "cld"), (mod, "mod"))
            specs = if T === Double64
                [
                    ("x 0.5 to 20, y 0.5 to 2", (0.5, 20.0, :lin), (0.5, 2.0, :lin), false, "in"),
                    ("x 0.5 to 20, y 0.5 to 2, random signs", (0.5, 20.0, :lin), (0.5, 2.0, :lin), true, "in"),
                    ("x 1e3 to 1e6, y 0.5 to 2", (1e3, 1e6, :lin), (0.5, 2.0, :lin), false, "mixed"),
                    ("x 1e6 to 1e12, y 1e-3 to 1", (1e6, 1e12, :lin), (1e-3, 1.0, :lin), false, "out"),
                    ("x 1e15 to 1e18, y 0.5 to 2", (1e15, 1e18, :lin), (0.5, 2.0, :lin), false, "out"),
                    ("x 0.5 to 2, y 1e-20 to 1e-10", (0.5, 2.0, :lin), (1e-20, 1e-10, :log), false, "out"),
                    ("wide magnitudes, random signs", (1e-100, 1e100, :log), (1e-100, 1e100, :log), true, "out"),
                ]
            else
                [
                    ("x 0.5 to 20, y 0.5 to 2", (0.5, 20.0, :lin), (0.5, 2.0, :lin), false, "any"),
                    ("x 1e3 to 1e6, y 0.5 to 2", (1e3, 1e6, :lin), (0.5, 2.0, :lin), false, "any"),
                    ("wide magnitudes, random signs", (1e-15, 1e15, :log), (1e-15, 1e15, :log), true, "any"),
                ]
            end
            entries = []
            for (label, (xlo, xhi, xsp), (ylo, yhi, ysp), signs, inside) in specs
                xs = draw(T, xlo, xhi, xsp, 11)
                ys = draw(T, ylo, yhi, ysp, 13)
                if signs
                    xs, ys = signed(xs, 5), signed(ys, 7)
                end
                for (f, name) in ops
                    push!(entries, (name, f, xs, ys, label, inside))
                end
            end
            return entries
        end

        function ns_per_call(f, xs, ys = nothing)
            dest = similar(xs)
            thunk = ys === nothing ? () -> loop!(f, dest, xs) : () -> loop!(f, dest, xs, ys)
            thunk()
            best = Inf
            for _ in 1:300
                t0 = time_ns()
                for _ in 1:4
                    thunk()
                end
                best = min(best, (time_ns() - t0) / 4)
            end
            return best / length(xs)
        end
    end
end

function foreach_workload(visit, T, domains, near_words = nothing)
    for name in sort!(collect(keys(domains)))
        f = getfield(Base, Symbol(name))
        for (label, lo, hi, inside, spacing) in domains[name]
            visit(name, label, inside, f, Main.draw(T, lo, hi, spacing, 19), nothing)
        end
    end
    wide = T === Double64 ? (1e-150, 1e150) : (1e-15, 1e15)
    for (name, f, lo, hi, spacing, label) in (
        ("hypot", hypot, 0.5, 2.0, :lin, "0.5 to 2"),
        ("hypot", hypot, wide..., :log, "wide, log-uniform"),
        ("atan(y, x)", atan, 0.5, 2.0, :lin, "0.5 to 2"),
        ("atan(y, x)", atan, -5.0, 5.0, :lin, "-5 to 5"),
    )
        xs = Main.draw(T, lo, hi, spacing, 13)
        ys = Main.draw(T, lo, hi, spacing, 17)
        visit(name, label, "any", f, xs, ys)
    end
    for (name, f, xs, ys, label, inside) in vcat(Main.binary_entries(T, near_words), Main.divrem_entries(T))
        visit(name, label, inside, f, xs, ys)
    end
end

function write_fixtures(output)
    load_workloads()
    Base.invokelatest() do
        # Save the candidate's words in a format both versions can read.
        for_type(T) = HILO.(near_cancellation(draw(T, 0.5, 2.0, :lin, 11)))
        serialize(output, (Double64 = for_type(Double64), Double32 = for_type(Double32)))
    end
end

function worker(output, fixtures)
    load_workloads()
    words = deserialize(fixtures)
    Base.invokelatest() do
        open(output, "w") do io
            for (T, domains, near_words) in ((Double64, DOMAINS64, words.Double64), (Double32, DOMAINS32, words.Double32))
                foreach_workload(T, domains, near_words) do name, label, inside, f, xs, ys
                    ns = Main.ns_per_call(f, xs, ys)
                    println(io, join((T, name, label, inside, ns), '\t'))
                end
            end
        end
    end
end

# --- driver --------------------------------------------------------------------

function addcommand(spec)
    if startswith(spec, "path:")
        return "Pkg.develop(path = $(repr(abspath(spec[6:end]))); io = devnull)"
    elseif startswith(spec, "rev:")
        return "Pkg.add(url = $(repr(REPOSITORY)), rev = $(repr(spec[5:end])); io = devnull)"
    else
        return "Pkg.add(name = \"DoubleFloats\", version = $(repr(spec)); io = devnull)"
    end
end

function environment(spec)
    env = mktempdir()
    run(`$(Base.julia_cmd()) --project=$env -e "using Pkg; $(addcommand(spec))"`)
    return env
end

function measure!(best, env, output, fixtures)
    run(`$(Base.julia_cmd()) --project=$env $(@__FILE__) --worker $output $fixtures`)
    for line in eachline(output)
        t, name, label, inside, ns = split(line, '\t')
        key = (t, name, label, inside)
        time = parse(Float64, ns)
        best[key] = min(get(best, key, Inf), time)
    end
end

function driver(a, b, rounds)
    enva, envb = environment(a), environment(b)
    besta, bestb = Dict{NTuple{4,String},Float64}(), Dict{NTuple{4,String},Float64}()
    mktempdir() do scratch
        fixtures = joinpath(scratch, "fixtures.jls")
        output = joinpath(scratch, "times.tsv")
        run(`$(Base.julia_cmd()) --project=$envb $(@__FILE__) --fixtures $fixtures`)
        for _ in 1:rounds
            measure!(besta, enva, output, fixtures)
            measure!(bestb, envb, output, fixtures)
        end
    end
    keys(besta) == keys(bestb) || error("The benchmark versions produced different workload sets")
    println("# A: ", a, ". B: ", b, ". Julia ", VERSION, ", ", Sys.CPU_NAME, ". Minimum of ", rounds, " rounds.")
    println("type\tfunction\tdomain\tinside\tA_ns\tB_ns")
    for key in sort!(collect(keys(besta)))
        println(join(key, '\t'), '\t', round(besta[key]; digits = 3), '\t', round(bestb[key]; digits = 3))
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    if length(ARGS) == 3 && ARGS[1] == "--worker"
        worker(ARGS[2], ARGS[3])
    elseif length(ARGS) == 2 && ARGS[1] == "--fixtures"
        write_fixtures(ARGS[2])
    elseif 2 <= length(ARGS) <= 3
        driver(ARGS[1], ARGS[2], length(ARGS) == 3 ? parse(Int, ARGS[3]) : 3)
    else
        println(stderr, "usage: julia benchmark/studies/relspeedup.jl A B [ROUNDS]")
        exit(1)
    end
end
