module DoubleFloatsCUDAExt

using Base.Experimental: @overlay
import CUDA
import DoubleFloats
using DoubleFloats: Double32, GPUDouble32

# CUDA 6 moved the compiler's device method table to CUDACore.
const CUDA_METHOD_TABLE = @static if isdefined(CUDA, :CUDACore)
    CUDA.CUDACore.method_table
else
    CUDA.method_table
end

# CUDA's @device_override can mark its definitions consistent with host
# calls. These results can differ, including NaN in place of DomainError.
@overlay CUDA_METHOD_TABLE Base.acosh(x::Double32) = Double32(acosh(GPUDouble32(x)))
@overlay CUDA_METHOD_TABLE Base.asech(x::Double32) = Double32(asech(GPUDouble32(x)))

@overlay CUDA_METHOD_TABLE function Base.atan(z::Complex{Double32})
    w = atan(complex(GPUDouble32(real(z)), GPUDouble32(imag(z))))
    return complex(Double32(real(w)), Double32(imag(w)))
end

# The exact quotient and remainder of Double32 take a Float64 tier on the
# host. On the device they run the carrier's kernel, which uses Float32
# words and fixed-width integers only. Both are exact, so the words are the
# host's. `div`, `fld`, `cld`, `rem`, `mod`, `divrem` and `fldmod` all pass
# through these two functions.
@overlay CUDA_METHOD_TABLE function DoubleFloats._quotrem_fast(x::Double32, y::Double32, mode, wantq::Bool)
    q, r = DoubleFloats._quotrem_fast(GPUDouble32(x), GPUDouble32(y), mode, wantq)
    return Double32(q), Double32(r)
end

@overlay CUDA_METHOD_TABLE DoubleFloats._div_exact(x::Double32, y::Double32, mode) =
    Double32(DoubleFloats._div_exact(GPUDouble32(x), GPUDouble32(y), mode))

# The device has no host subnormal-mode register. Use the conservative
# fallbacks where the guarded word kernels depend on the mode.
@overlay CUDA_METHOD_TABLE DoubleFloats._use_subnormal_fallback() = true
# The host methods can widen to Float64. These use the carrier's Float32 kernels.
@overlay CUDA_METHOD_TABLE Base.inv(x::Double32) = Double32(inv(GPUDouble32(x)))
@overlay CUDA_METHOD_TABLE Base.hypot(x::Double32, y::Double32) =
    Double32(hypot(GPUDouble32(x), GPUDouble32(y)))

end # module
