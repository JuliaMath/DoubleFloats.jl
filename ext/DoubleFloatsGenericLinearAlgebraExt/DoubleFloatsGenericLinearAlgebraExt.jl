module DoubleFloatsGenericLinearAlgebraExt

using Base: IEEEFloat
using DoubleFloats: DoubleFloat, Double64, Double16, ComplexDF64, _DFRC, _DFmat, issquare,
    _strip_imag_dust, _sqrt_uppertri, _log_uppertri, _mat_packable, _sylvester_uppertri!
import DoubleFloats: matrixfunction, _herm_eigen, _matsqrt_schur, _matlog_schur, _sylvester_schur
using LinearAlgebra: LinearAlgebra, Diagonal, Hermitian, SingularException, eigen, eigvals,
    ishermitian, rank, schur, sylvester
import GenericLinearAlgebra, GenericSchur

include("eigen.jl")
include("schur.jl")
include("matrixfunction.jl")
include("sylvester.jl")
precompile(eigen, (Matrix{Double64},))
precompile(exp, (Matrix{Double64},))

end
