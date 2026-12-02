# Checks on how the package is written, as opposed to what it computes.

using Aqua, ExplicitImports, JET

# Non-public dependencies and the behavior that exercises them:
# - decompose, BitInteger64: conformance construction, comparison, and conversion
# - lerpi: exact range interpolation below
# - _precision_with_base_2, IEEEFloat: conformance and word suites at all widths
# - _cpow: complex powers in the golden corpus
# - mightalias: simdmap! tests with overlapping arrays
# - MPFR, libmpfr, MPFRRoundingMode and its three rounding values,
#   exponent_bias, exponent_mask, significand_bits, inferencebarrier:
#   exponential boundary and normal reconstruction tests
# - Math and throw_complex_domainerror: sqrt domain tests
# - setindex: cancellation cases in the fma suite
# - Intrinsics: bitwise scalar and batch agreement
# - CloseOpen01: random grid and complex random tests
# - Algorithm, QRIteration, RealHermSymComplexHerm, eigsortby: eigen tests
# - AdjointQ, LQPackedQ, QRPackedQ: matrix function and Sylvester tests
# - floatmin2: Givens rotations in the eigensolver tests
# - fix_dec, ini_dec: show and string tests
const NONPUBLIC_QUALIFIED_NAMES = (
    :AdjointQ, :Algorithm, :BitInteger64, :CloseOpen01, :Intrinsics, :LQPackedQ,
    :MPFR, :MPFRRoundDown, :MPFRRoundNearest, :MPFRRoundUp, :MPFRRoundingMode,
    :Math, :QRIteration, :QRPackedQ, :RealHermSymComplexHerm, :_cpow,
    :_precision_with_base_2, :decompose, :eigsortby, :exponent_bias, :exponent_mask,
    :floatmin2, :inferencebarrier, :lerpi, :libmpfr, :mightalias, :setindex,
    :significand_bits, :throw_complex_domainerror,
)
const NONPUBLIC_IMPORTS = (:IEEEFloat, :fix_dec, :ini_dec)

@testset "method ambiguities" begin
    @test isempty(Test.detect_ambiguities(DoubleFloats))
end

@testset "range interpolation uses both words" begin
    @test range(Double64(0), Double64(1); length = 11)[4] === Double64(3 // 10)
end

Aqua.test_all(DoubleFloats)

@testset "JET entry points for $T" for T in (Double16, Double32, Double64)
    # Concrete signatures preserve the common word type through inference.
    for op in resolve.(UNARY)
        JET.test_call(op, Tuple{T}; target_modules = (DoubleFloats,))
    end
    for op in resolve.(BINARY)
        JET.test_call(op, Tuple{T,T}; target_modules = (DoubleFloats,))
    end
    for op in resolve.(COMPLEX_UNARY)
        JET.test_call(op, Tuple{Complex{T}}; target_modules = (DoubleFloats,))
    end
    JET.test_call(ulp, Tuple{Type{T}}; target_modules = (DoubleFloats,))
    JET.test_call(T, Tuple{Rational{Int}}; target_modules = (DoubleFloats,))
    JET.test_call(parse, Tuple{Type{T},String}; target_modules = (DoubleFloats,))
end

@testset "imports" begin
    # Every name used from another module is named in a `using` statement,
    # none is named without being used, and qualified names go through the
    # module that owns them.
    @test check_no_implicit_imports(DoubleFloats) === nothing
    @test check_no_stale_explicit_imports(DoubleFloats) === nothing
    @test check_all_qualified_accesses_via_owners(DoubleFloats) === nothing
    @test check_no_self_qualified_accesses(DoubleFloats) === nothing
    @test check_all_qualified_accesses_are_public(DoubleFloats; ignore = NONPUBLIC_QUALIFIED_NAMES) === nothing
    @test check_all_explicit_imports_are_public(DoubleFloats; ignore = NONPUBLIC_IMPORTS) === nothing
end
