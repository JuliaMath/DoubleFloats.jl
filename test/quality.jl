# Checks on how the package is written, as opposed to what it computes.

using Aqua, ExplicitImports, JET

# Non-public dependencies and the behavior that exercises them:
# - decompose, BitInteger, BitInteger64: conformance construction, comparison, and conversion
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
# - promote_op: infer the allocating batch result without evaluating a lane
# - Cartesian: unroll the fixed-width trigonometric limb arithmetic
# - Experimental, register_error_hint: optional linear algebra dependency hints
# - tofloat: Printf tests for all three widths
# - Broadcasted, DefaultArrayStyle: dense CPU broadcast dispatch and fallback
const NONPUBLIC_QUALIFIED_NAMES = (
    :AdjointQ,
    :Algorithm,
    :BitInteger,
    :BitInteger64,
    :Broadcasted,
    :Cartesian,
    :CloseOpen01,
    :DefaultArrayStyle,
    :Experimental,
    :Intrinsics,
    :LQPackedQ,
    :MPFR,
    :MPFRRoundDown,
    :MPFRRoundNearest,
    :MPFRRoundUp,
    :MPFRRoundingMode,
    :Math,
    :QRIteration,
    :QRPackedQ,
    :RealHermSymComplexHerm,
    :_cpow,
    :_precision,
    :_precision_with_base_2,
    :decompose,
    :eigsortby,
    :exponent_bias,
    :exponent_mask,
    :floatmin2,
    :inferencebarrier,
    :lerpi,
    :libmpfr,
    :mightalias,
    :setindex,
    :promote_op,
    :register_error_hint,
    :significand_bits,
    :throw_complex_domainerror,
    :tofloat,
)
# Julia 1.10 has no public declarations for qualified API names.
# Base.Order provides the forward sorting comparator for Double32 and Double64.
const LEGACY_QUALIFIED_NAMES = (
    Symbol("@preserve"),
    Symbol("@propagate_inbounds"),
    :Order,
    :SamplerTrivial,
    :checksquare,
    :default_rng,
    :depwarn,
    :elsize,
    :geigen!,
    :geigvals!,
    :get_extension,
    :TTY,
    :tail,
)
# The extensions share the core matrix and Float128 conversion kernels.
const NONPUBLIC_IMPORTS = (
    :IEEEFloat, :Double16Float128, :Double32Float128, :Double64Float128,
    :_DFRC, :_DFmat, :_herm_eigen, :_log_uppertri, :_mat_packable,
    :_matlog_schur, :_matsqrt_schur, :_sqrt_uppertri, :_strip_imag_dust, :_sylvester_schur, :_sylvester_uppertri!,
    :issquare, :matrixfunction,
)

@testset "Retired legacy exports" begin
    private = (:isnonzero, :issquare, :matrixfunction)
    removed = (:fmod, :sld, :tld, :signs, :spread, :isnonpositive, :isnonnegative, :isfractional, :isnormal)
    @static if isdefined(Base, :ispublic)
        @test all(n -> !Base.ispublic(DoubleFloats, n), (private..., removed...))
    else
        @test all(n -> !Base.isexported(DoubleFloats, n), (private..., removed...))
    end
    @test all(n -> isdefined(DoubleFloats, n), private)
    @test all(n -> !isdefined(DoubleFloats, n), removed)
end

@testset "method ambiguities" begin
    @test isempty(Test.detect_ambiguities(DoubleFloats))
end

@testset "range interpolation uses both words" begin
    @test range(Double64(0), Double64(1); length = 11)[4] === Double64(3 // 10)
end

@static if VERSION < v"1.12"
    Aqua.test_all(DoubleFloats; persistent_tasks = false)
    @testset "Persistent tasks" begin
        # Older Julia can still be precompiling extensions after Aqua's
        # subprocess has finished loading the package.
        Aqua.test_persistent_tasks(DoubleFloats; tmax = 120)
    end
else
    Aqua.test_all(DoubleFloats)
end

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
    qualified =
        VERSION < v"1.11" ? (NONPUBLIC_QUALIFIED_NAMES..., LEGACY_QUALIFIED_NAMES...) : NONPUBLIC_QUALIFIED_NAMES
    @test check_all_qualified_accesses_are_public(DoubleFloats; ignore = qualified) === nothing
    @test check_all_explicit_imports_are_public(DoubleFloats; ignore = NONPUBLIC_IMPORTS) === nothing
end

@testset "CITATION.cff names the released version" begin
    root = pkgdir(DoubleFloats)
    project = match(r"(?m)^version\s*=\s*\"([^\"]+)\"", read(joinpath(root, "Project.toml"), String)).captures[1]
    citation = match(r"(?m)^version:\s*(\S+)", read(joinpath(root, "CITATION.cff"), String)).captures[1]
    @test citation == project
end
