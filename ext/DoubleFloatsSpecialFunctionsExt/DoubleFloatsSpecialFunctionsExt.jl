module DoubleFloatsSpecialFunctionsExt

using Base: IEEEFloat
using DoubleFloats: DoubleFloat, Double64, Double32, Double16, Double64Float128,
    Double32Float128, Double16Float128, agm1
using Quadmath: Float128
using SpecialFunctions: SpecialFunctions, erf, erfc, gamma, logabsgamma, besselj0,
    besselj1, besselj, bessely0, bessely1, bessely

include("bessel.jl")
include("elliptic.jl")
include("gamma_erf.jl")

end
