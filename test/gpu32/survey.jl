# julia --project=test/gpu32 test/gpu32/survey.jl [--write]
# Compile runtime arguments for a fixed CUDA target. This uses the CUDA
# toolkit and LLVM's NVPTX backend and does not launch a GPU kernel.
using CUDA, DoubleFloats, GPUCompiler, LLVM, Test

include("../support/splitmix.jl")
include("../golden/subjects.jl")

function survey_kernel(out, f, args...)
    @inbounds out[1] = f(args...)
    return nothing
end

function survey_cases()
    T, F, C = Double32, Float32, Complex{Double32}
    cases = [(string(name, "(Double32)"), resolve(name), Tuple{T}) for name in UNARY]
    append!(cases, [(string(name, "(Double32,Double32)"), resolve(name), Tuple{T,T}) for name in BINARY])
    append!(cases, [(string(name, "(Complex{Double32})"), resolve(name), Tuple{C}) for name in COMPLEX_UNARY])
    for name in (:cld, :div, :divrem, :fld, :fldmod, :copysign)
        push!(cases, (string(name, "(Double32,Double32)"), resolve(name), Tuple{T,T}))
    end
    for name in (:+, :-, :*, :/, :(==), :<, :<=, :div, :fld, :cld, :rem, :mod)
        for W in (F, Int32)
            push!(cases, (string(name, "(Double32,", W, ")"), resolve(name), Tuple{T,W}))
            push!(cases, (string(name, "(", W, ",Double32)"), resolve(name), Tuple{W,T}))
        end
    end
    for name in (:round, :trunc, :floor, :ceil)
        push!(cases, (string(name, "(Int32,Double32)"), resolve(name), Tuple{Type{Int32},T}))
    end
    append!(cases, [
        ("Int32(Double32)", Int32, Tuple{T}),
        ("Double32(Float32)", T, Tuple{F}),
        ("Double32(Int32)", T, Tuple{Int32}),
        ("Double32(π)", T, Tuple{typeof(π)}),
        ("Double32(Float32,Float32)", T, Tuple{F,F}),
        ("*(π,Double32)", *, Tuple{typeof(π),T}),
        ("^(Double32,Int32)", ^, Tuple{T,Int32}),
        ("ldexp(Double32,Int32)", ldexp, Tuple{T,Int32}),
        ("frexp(Double32)", frexp, Tuple{T}),
        ("clamp(Double32,Double32,Double32)", clamp, Tuple{T,T,T}),
        ("fma(Double32,Double32,Double32)", fma, Tuple{T,T,T}),
        ("muladd(Double32,Double32,Double32)", muladd, Tuple{T,T,T}),
        ("evalpoly(Double32,NTuple{3,Double32})", evalpoly, Tuple{T,NTuple{3,T}}),
        ("*(Complex{Double32},Complex{Double32})", *, Tuple{C,C}),
        ("/(Complex{Double32},Complex{Double32})", /, Tuple{C,C}),
    ])
    for name in (:sin, :cos, :sincos, :tan, :sinpi, :cospi, :sincospi, :tanpi,
                 :asin, :acos, :atan, :asec, :acsc, :acot, :csc, :sec, :cot,
                 :sinh, :cosh, :tanh, :asinh, :acosh, :atanh, :asech, :acsch,
                 :acoth, :sech, :csch, :coth)
        push!(cases, (string(name, "(GPUDouble32)"), resolve(name), Tuple{GPUDouble32}))
    end
    push!(cases, ("atan(GPUDouble32,GPUDouble32)", atan, Tuple{GPUDouble32,GPUDouble32}))
    push!(cases, ("atan(Complex{GPUDouble32})", atan, Tuple{Complex{GPUDouble32}}))
    push!(cases, ("^(GPUDouble32,GPUDouble32)", ^, Tuple{GPUDouble32,GPUDouble32}))
    return sort!(cases; by = first)
end

survey_result_type(f, argtypes) = Core.Compiler.return_type(f, argtypes)
survey_result_type(::typeof(atan), ::Type{Tuple{Complex{T}}}) where {T<:Union{Double32,GPUDouble32}} =
    Complex{T}
survey_result_type(::Union{typeof(fma),typeof(muladd)}, ::Type{Tuple{GPUDouble32,GPUDouble32,GPUDouble32}}) =
    GPUDouble32

function device_status(f, argtypes, config; diagnostics = false, name = f)
    # A GPU kernel cannot store a non-isbits result in a device array.
    R = survey_result_type(f, argtypes)
    if R === Union{} || !isbitstype(R)
        diagnostics && println(stderr, name, ": host return-type inference gave ", R)
        return "does not compile"
    end
    input = Tuple{CUDA.CuDeviceArray{R,1,CUDA.AS.Global},Core.Typeof(f),argtypes.parameters...}
    source = GPUCompiler.methodinstance(typeof(survey_kernel), input)
    job = GPUCompiler.CompilerJob(source, config)
    ir = try
        GPUCompiler.JuliaContext() do _
            module_ir, _ = GPUCompiler.compile(:llvm, job)
            try
                string(module_ir)
            finally
                LLVM.dispose(module_ir)
            end
        end
    catch err
        (err isa GPUCompiler.InvalidIRError || err isa GPUCompiler.KernelError) || rethrow()
        if diagnostics
            println(stderr, name, ": device compilation failed")
            showerror(stderr, err, catch_backtrace())
            println(stderr)
        end
        return "does not compile"
    end
    wide_type = match(r"\b(fp128|x86_fp80|ppc_fp128)\b", ir)
    if wide_type !== nothing
        diagnostics && println(stderr, name, ": device LLVM IR contains ", wide_type.match)
        return "does not compile"
    end
    if occursin(r"\bdouble\b", ir)
        diagnostics && println(stderr, name, ": device LLVM IR contains Float64")
        return "uses Float64"
    end
    return "native"
end

function survey_config()
    :NVPTX in LLVM.backends() || error("The CUDA survey needs LLVM's NVPTX backend")
    cap, ptx = v"7.5", v"7.0"
    target = GPUCompiler.PTXCompilerTarget(; cap, ptx)
    params = if isdefined(CUDA, :CUDACore)
        CUDA.CUDACore.CUDACompilerParams(; sm = CUDA.CUDACore.SMVersion(cap), ptx)
    else
        CUDA.CUDACompilerParams(; cap, ptx)
    end
    return GPUCompiler.CompilerConfig(target, params; kernel = true, validate = true)
end

function survey(cases = survey_cases(); diagnostics = false)
    config = survey_config()
    return [name => device_status(f, types, config; diagnostics, name) for (name, f, types) in cases]
end

function carrier_survey_cases()
    T = GPUDouble32
    cases = filter(row -> occursin("GPUDouble32", first(row)), survey_cases())
    unary = (-, abs, abs2, inv, sqrt, square, cube, cbrt, floor, ceil, trunc,
        round, frexp, Int32, Float32, exp, exp2, exp10, expm1, log, log2, log10, log1p)
    binary = (+, -, *, /, hypot, ==, <, <=, isequal, isless, div, rem, mod, divrem, fldmod, copysign)
    for (f, types) in Iterators.flatten((
        ((f, Tuple{T}) for f in unary),
        ((f, Tuple{T,T}) for f in binary),
        ((fma, Tuple{T,T,T}), (muladd, Tuple{T,T,T}), (^, Tuple{T,Int32}), (ldexp, Tuple{T,Int32}),
            (T, Tuple{Int32}), (T, Tuple{Float32,Float32}), (T, Tuple{typeof(pi)})),
    ))
        push!(cases, ("$f/$types", f, types))
    end
    return cases
end

function check_carrier_survey()
    @testset "P-F32 GPUDouble32 compiled signatures" begin
        for (name, status) in survey(carrier_survey_cases(); diagnostics = true)
            @testset "$name" begin
                @test status == "native"
            end
        end
    end
end

function check_cuda_overrides()
    @testset "Double32 CUDA overrides" begin
        @test Base.get_extension(DoubleFloats, :DoubleFloatsCUDAExt) !== nothing
        cases = [
            ("acosh", acosh, Tuple{Double32}),
            ("asech", asech, Tuple{Double32}),
            ("complex atan", atan, Tuple{Complex{Double32}}),
        ]
        for (name, status) in survey(cases; diagnostics = true)
            @testset "$name" begin
                @test status == "native"
            end
        end
        @test_throws DomainError acosh(Double32(0))
        @test_throws DomainError asech(Double32(-1))
    end
end

function check_survey(; write_status = false)
    path = joinpath(@__DIR__, "status.txt")
    results = survey()
    if write_status
        open(path, "w") do io
            for (name, status) in results
                println(io, name, '\t', status)
            end
        end
        return
    end
    prior = Dict(Tuple(split(line, '\t'; limit = 2)) for line in eachline(path))
    rank = Dict("does not compile" => 1, "uses Float64" => 2, "native" => 3)
    @testset "CUDA compilation survey" begin
        @test Set(keys(prior)) == Set(first.(results))
        for (name, actual) in results
            @testset "$name" begin
                @test rank[actual] >= rank[prior[name]]
            end
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    if "--carrier" in ARGS
        check_carrier_survey()
        check_cuda_overrides()
    elseif "--overrides" in ARGS
        check_cuda_overrides()
    else
        check_survey(; write_status = "--write" in ARGS)
    end
end
