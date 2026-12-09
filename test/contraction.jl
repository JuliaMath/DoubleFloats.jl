module ContractionTests

using DoubleFloats, InteractiveUtils, Test

# LLVM local values may have numeric names or quoted names such as a
# Julia argument's type annotation. Record operands separately from results.
const LLVM_VALUE = r"%(?:\"[^\"]*\"|[-a-zA-Z$._0-9]+)"
const LLVM_RESULT = r"^\s*(%(?:\"[^\"]*\"|[-a-zA-Z$._0-9]+))\s*=\s*(.*)$"
const LLVM_HALF_EXTENSION = r"^fpext (?:half .+ to float|<\d+ x half> .+ to <\d+ x float>)$"
const LLVM_FLOAT_PRODUCT = r"^fmul contract (?:float|<\d+ x float>) %"

const LLVM_FLOAT_INSERT = r"^insertelement <(\d+) x float> (.+), float (%(?:\"[^\"]*\"|[-a-zA-Z$._0-9]+)), i\d+ (\d+)$"

function contractible_products(ir)
    products = Pair{String,String}[]
    uses = Dict{String,Vector{String}}()
    half_extensions = Set{String}()
    half_lanes = Dict{String,Set{Int}}()
    for line in eachline(IOBuffer(ir))
        instruction = strip(line)
        (isempty(instruction) || startswith(instruction, ';') || startswith(instruction, "define ")) && continue
        assignment = match(LLVM_RESULT, instruction)
        rhs = isnothing(assignment) ? instruction : assignment.captures[2]
        opcode = first(split(rhs; limit = 2))
        insert = match(LLVM_FLOAT_INSERT, rhs)
        operands = unique(m.match for m in eachmatch(LLVM_VALUE, rhs))
        if occursin(LLVM_HALF_EXTENSION, rhs) && !isnothing(assignment)
            push!(half_extensions, assignment.captures[1])
        elseif occursin(r"^fneg (?:float|<\d+ x float>) %", rhs) &&
               length(operands) == 1 &&
               only(operands) in half_extensions &&
               !isnothing(assignment)
            # Negation preserves exact representability in Float16.
            push!(half_extensions, assignment.captures[1])
        elseif !isnothing(insert) && !isnothing(assignment)
            width, base, word, lane = insert.captures
            count, index = parse(Int, width), parse(Int, lane)
            if word in half_extensions && 0 <= index < count
                lanes = base in half_extensions ? Set(0:(count - 1)) :
                        copy(get(half_lanes, base, Set{Int}()))
                push!(lanes, index)
                half_lanes[assignment.captures[1]] = lanes
                length(lanes) == count && push!(half_extensions, assignment.captures[1])
            end
        elseif occursin(r"^extractelement <\d+ x float> %.+, i\d+ \d+$", rhs) &&
               length(operands) == 1 &&
               only(operands) in half_extensions &&
               !isnothing(assignment)
            push!(half_extensions, assignment.captures[1])
        elseif occursin(
                   r"^shufflevector <\d+ x float> %.+, <\d+ x float> (?:poison|undef), <\d+ x i32> zeroinitializer$",
                   rhs,
               ) &&
               length(operands) == 1 &&
               0 in get(half_lanes, only(operands), Set{Int}()) &&
               !isnothing(assignment)
            push!(half_extensions, assignment.captures[1])
        end
        if opcode == "fmul" && !isnothing(assignment)
            # Julia can lower Float16 fma without native half FMA to
            # contract-marked Float32 arithmetic. A product of two promoted
            # half words is exact in Float32, so fusing it discards no bit.
            exact_half_product =
                occursin(LLVM_FLOAT_PRODUCT, rhs) && occursin(", %", rhs) && all(in(half_extensions), operands)
            exact_half_product || push!(products, assignment.captures[1] => instruction)
        end
        for operand in operands
            push!(get!(() -> String[], uses, operand), opcode)
        end
    end
    return [instruction for (name, instruction) in products if get(uses, name, String[]) in (["fadd"], ["fsub"])]
end

function optimized_ir(f, signature)
    return sprint(io -> code_llvm(io, f, signature; optimize = true, debuginfo = :none))
end

function subjects(::Type{F}) where {F}
    W = NTuple{2,F}
    T = DoubleFloat{F}
    return (
        (DoubleFloats.mul_pair_core, Tuple{W,W}),
        (DoubleFloats.mul_pair_sym_core, Tuple{W,W}),
        (DoubleFloats.div_pair_core, Tuple{W,W}),
        (DoubleFloats.unsafe_inv_core, Tuple{F,F}),
        (cube, Tuple{T}),
        (DoubleFloats._horner_step_dd, Tuple{W,W,W}),
        (DoubleFloats._horner_step_dd, Tuple{W,F,W}),
        (hypot, Tuple{T,T}),
    )
end

@testset "P-CONTRACT" begin
    @testset "LLVM uses" begin
        ir = """
          %1 = fmul float %x, %y
          %2 = fadd float %1, %z
          %10 = fmul float %x, %z
          %11 = fsub float %2, %10
          %12 = fmul float %x, %x
          %13 = fneg float %12
          %14 = call float @llvm.fma.f32(float %x, float %x, float %13)
          %15 = fadd float %12, %14
          ret float %15
        """
        @test contractible_products(ir) == ["%1 = fmul float %x, %y", "%10 = fmul float %x, %z"]
        vector_ir = """
          %a = fpext half %x to float
          %b = fpext <2 x half> %y to <2 x float>
          %c = insertelement <2 x float> poison, float %a, i64 0
          %d = shufflevector <2 x float> %c, <2 x float> poison, <2 x i32> zeroinitializer
          %p = fmul contract <2 x float> %d, %b
          %q = fadd contract <2 x float> %p, %z
          %r = fmul contract <2 x float> %d, %z
          %s = fadd contract <2 x float> %r, %b
          %n = fneg <2 x float> %b
          %m = fmul contract <2 x float> %d, %n
          %t = fadd contract <2 x float> %m, %z
        """
        @test contractible_products(vector_ir) == ["%r = fmul contract <2 x float> %d, %z"]
        lane_ir = """
          %a = fpext half %x to float
          %b = fpext <2 x half> %y to <2 x float>
          %c = extractelement <2 x float> %b, i64 1
          %d = insertelement <2 x float> poison, float %a, i64 1
          %e = insertelement <2 x float> %d, float %c, i64 0
          %p = fmul contract float %a, %c
          %q = fadd float %p, %z
          %r = fmul contract <2 x float> %e, %b
          %s = fadd <2 x float> %r, %w
          %t = fmul contract <2 x float> %d, %b
          %u = fadd <2 x float> %t, %w
        """
        @test contractible_products(lane_ir) == ["%t = fmul contract <2 x float> %d, %b"]
        @test !isempty(contractible_products(optimized_ir((x, y, z) -> x * y + z, Tuple{Float32,Float32,Float32})))
        @test isempty(contractible_products(optimized_ir(fma, Tuple{Float32,Float32,Float32})))
        @test isempty(contractible_products(optimized_ir(fma, Tuple{Float16,Float16,Float16})))
    end
    scalar = (subject for F in (Float16, Float32, Float64) for subject in subjects(F))
    batch = ((DoubleFloats._batch_hypot, Tuple{Double64,Double64}),)
    for (f, signature) in Iterators.flatten((scalar, batch))
        @testset "$f $signature" begin
            offenders = contractible_products(optimized_ir(f, signature))
            isempty(offenders) || println("Contractible products: ", join(offenders, ", "))
            @test isempty(offenders)
        end
    end
end

end # module
