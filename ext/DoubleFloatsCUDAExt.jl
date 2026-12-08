module DoubleFloatsCUDAExt

using Base.Experimental: @overlay
import CUDA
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

end # module
