"""
    DoubleFloats

A package for extended precision floating point math.

exported types: `Double64`, `Double32`, `Double16`
                `ComplexDF64`, `ComplexDF32`, `ComplexDF16`
"""
module DoubleFloats


export DoubleFloat,
    GPUDouble32,
    Double64,
    Double32,
    Double16,
    ComplexDF64,
    ComplexDF32,
    ComplexDF16,
    @df64_str,
    @df32_str,
    @df16_str,
    @gpu32_str,
    @via_df64,
    @via_df32,
    MultipartFloat,
    HI,
    LO,
    HILO,
    stringtyped,
    showtyped,
    showall,
    ispositive,
    isnegative,
    isposinf,
    isneginf,
    nan,
    inf,
    posinf,
    neginf,
    ulp,
    intpart,
    fracpart,
    square,
    cube,
    add2,
    sub2,
    mul2,
    div2,
    randpm,
    agm,
    agm1

# Build the declaration as an expression so Julia 1.10 can parse this file.
@static if VERSION >= v"1.11.0-DEV.0"
    @eval $(Expr(
        :public,
        :devicecheck,
        :floatmin_full,
        :guarantee,
        :isnormalized,
        :route,
        :simdmap,
        :simdmap!,
        :⊕,
        :⊖,
        :⊗,
        :⊘,
    ))
end

"""
    devicecheck(backend)

Probe the Float32 arithmetic of a KernelAbstractions backend. Load
KernelAbstractions to use this method. The report contains Boolean checks
for rounding, FMA, error-free transformations, square root, division,
bit transport, 64-bit integer arithmetic, and constant table access.
`contraction` is true when a separate product and sum stay separate.
`underflow` reports `:gradual`, `:flush`, or `:unknown` separately for
subnormal operands and results.

```jldoctest
julia> applicable(DoubleFloats.devicecheck, nothing)
false
```
"""
function devicecheck end

# Methods for functions of other modules are written `Base.name(...)` where
# they are defined. Only names that are used, not extended, are brought in.
using Base: IEEEFloat

using LinearAlgebra:
    LinearAlgebra,
    Diagonal,
    I,
    LowerTriangular,
    SingularException,
    UpperTriangular,
    diag,
    ishermitian,
    istril,
    istriu,
    lmul!,
    opnorm,
    qr,
    rmul!
using Printf: Printf
import Quadmath
using Quadmath: Float128
using Random: Random, AbstractRNG

# `ispositive` and `isnegative` are Base functions from Julia 1.13; before
# that they are this package's own.
@static if isdefined(Base, :ispositive)
    import Base: ispositive
end

@static if isdefined(Base, :isnegative)
    import Base: isnegative
end

# Layers, in dependency order. A file may use only what is loaded above it.
# test/layering.jl checks the functions; Julia checks the rest.

# 1. Error-free transformations on machine floats
include("eft/errorfree.jl")
include("eft/quotients.jl")

# 2. The value
include("core/type.jl")
include("core/constructors.jl")
include("core/predicates.jl")
include("core/specialvalues.jl")
include("core/reflection.jl")
include("core/gpudouble32.jl")

# 3. Routes: the records that describe a kernel
include("routes/types.jl")
include("routes/evaluate.jl")
include("routes/guarantee.jl")

# 4. Arithmetic
include("arith/nonfinite.jl")
include("arith/kernels.jl")
include("arith/batchops.jl")
include("arith/totals.jl")
include("arith/operators.jl")
include("arith/mixed.jl")
include("arith/fma.jl")
include("arith/rounding.jl")
include("arith/divrem_words.jl")
include("arith/hypot.jl")
include("arith/gpudouble32.jl")
include("arith/routes.jl")

# 5. The Base contract
include("contract/promote.jl")
include("contract/convert.jl")
include("contract/compare.jl")
include("contract/decompose.jl")
include("contract/divrem.jl")
include("contract/hash.jl")
include("contract/clamp.jl")
include("contract/ranges.jl")
include("contract/quadmath.jl")

# 6. Constants and coefficient tables
include("constants/double.jl")
include("constants/triple.jl")
include("constants/triple_consts.jl")
include("constants/triple_pi.jl")
include("constants/tables.jl")
include("constants/generated32.jl")

# 7. Elementary functions
const _ELEMENTARY_FORWARD_LIMIT = 2.225

include("elementary/reduce.jl")
include("elementary/explog.jl")
include("elementary/gpu32_explog.jl")
include("elementary/trig.jl")
include("elementary/agm.jl")
include("elementary/trigpi.jl")
include("elementary/gpu32_trig.jl")
include("elementary/arctrig.jl")
include("elementary/gpu32_arctrig.jl")
include("elementary/local_hyperbolic.jl")
include("elementary/hyperbolic.jl")
include("elementary/archyperbolic.jl")
include("elementary/gpu32_hyperbolic.jl")
include("elementary/gpu32_power.jl")
include("elementary/widened.jl")
include("elementary/double32.jl")
include("elementary/complexpow.jl")
include("elementary/complex.jl")

# 8. Batch evaluation
include("batch/blocks.jl")
include("batch/simdmap.jl")
include("batch/double32.jl")
include("batch/records.jl")

# 9. Text
include("io/ryu.jl")
include("io/digits.jl")
include("io/string.jl")
include("io/show.jl")
include("io/parse.jl")
include("io/printf.jl")

# 10. Random numbers
include("random/rand.jl")

# 11. Matrices
include("linalg/support.jl")
include("linalg/matmul.jl")
include("linalg/matfun.jl")
include("linalg/lq.jl")
include("linalg/matrixfunction.jl")

include("precompile.jl")

function __init__()
    Base.Experimental.register_error_hint(MethodError) do io, exc, argtypes, _
        if Base.get_extension(DoubleFloats, :DoubleFloatsGenericLinearAlgebraExt) === nothing &&
           (exc.f === _matsqrt_schur || exc.f === _matlog_schur || exc.f === _sylvester_schur || exc.f === matrixfunction ||
            nameof(typeof(exc.f)) in _OPTIONAL_FACTORIZATIONS) &&
           any(_is_double_matrix, argtypes)
            print(io, "\nLoad GenericLinearAlgebra and GenericSchur for this operation on DoubleFloat matrices.")
        end
    end
end

include("deprecated.jl")

end # module DoubleFloats
