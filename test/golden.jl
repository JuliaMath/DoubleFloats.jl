# Results must have the bits recorded in golden/corpus.toml.
#
# A change that only moves or renames code must leave this suite passing with
# the corpus untouched. A change that alters a result regenerates the entries
# it means to alter, in the same commit. See golden/diff.jl to list the inputs
# behind a failing block.

using TOML

include("golden/subjects.jl")

# These four cases use LinearAlgebra's generic matrix kernels. Their low
# words vary on Julia 1.10, so check their accuracy against BigFloat there.
const MATRIX_ACCURACY_KEYS = ("matmul5/Double32", "matmul8/Double32", "matexp5/Double32", "matexp8/Double32")

# Older Julia versions narrow a Float64 hypot result. Check the two
# Double16 cases against BigFloat where this can change the low word.
const HYPOT_ACCURACY_KEYS = VERSION < v"1.12" ? ("hypot2/Double16", "hypot2r/Double16") : ()

function hypot_matches_reference(output, args)
    reference = hypot(BigFloat.(args)...)
    if !isfinite(reference) || iszero(reference) || isinf(Float16(reference))
        return isequal(output, Double16(reference))
    end
    tolerance = max(abs(reference) * big"0x1p-20", big"0x1p-25")
    return abs(BigFloat(output) - reference) <= tolerance
end

function matrix_reference(args)
    A = BigFloat.(first(args))
    length(args) == 2 && return A * BigFloat.(last(args))
    term = Matrix{BigFloat}(I, size(A))
    result = copy(term)
    # The golden inputs are small enough for this direct Taylor series.
    for k in 1:100
        term = (term * A) ./ k
        result += term
    end
    return result
end

@testset "golden corpus" begin
    expected = TOML.parsefile(joinpath(@__DIR__, "golden", "corpus.toml"))
    actual = golden()
    @test sort!(collect(keys(actual))) == sort!(collect(keys(expected)))
    different = String[]
    for key in sort!(collect(keys(expected)))
        haskey(actual, key) || continue
        VERSION < v"1.11" && key in MATRIX_ACCURACY_KEYS && continue
        key in HYPOT_ACCURACY_KEYS && continue
        if actual[key] != expected[key]
            blocks = findall(
                i -> get(actual[key], i, "") != get(expected[key], i, ""),
                1:max(length(actual[key]), length(expected[key])),
            )
            push!(different, string(key, " blocks ", join(blocks, ",")))
        end
    end
    isempty(different) || println("golden corpus differs:\n  ", join(different, "\n  "))
    @test isempty(different)

    if !isempty(HYPOT_ACCURACY_KEYS)
        setprecision(BigFloat, 384) do
            for subject in subjects()
                subject.key in HYPOT_ACCURACY_KEYS || continue
                @testset "$(subject.key) accuracy" begin
                    for (value, args) in zip(subject.results(), subject.arguments)
                        @test hypot_matches_reference(value, args)
                    end
                end
            end
        end
    end

    if VERSION < v"1.11"
        setprecision(BigFloat, 256) do
            for subject in matrixsubjects!(Subject[], Double32, "Double32")
                @testset "$(subject.key) accuracy" begin
                    reference = vec(matrix_reference(only(subject.arguments)))
                    output = BigFloat.(subject.results())
                    @test maximum(abs, output - reference) <= big"0x1p-44" * maximum(abs, reference)
                end
            end
        end
    end
end
