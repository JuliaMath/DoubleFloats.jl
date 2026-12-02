"""
    issquare(A)

Test whether the matrix has equal numbers of rows and columns.

```jldoctest
julia> DoubleFloats.issquare([1 2; 3 4])
true
```
"""
@inline function issquare(m::AbstractArray{T,2}) where {T<:Number}
    r, c = size(m)
    return r === c
end

# Precomputed thresholds for LinearAlgebra's Givens rotations.
LinearAlgebra.floatmin2(::Type{Double64}) = unsafe_double(Float64, reinterpret(Float64, 0x2340000000000000), 0.0)   # 2^-459
LinearAlgebra.floatmin2(::Type{Double32}) = unsafe_double(Float32, reinterpret(Float32, 0x2b800000), 0.0f0)   # 2^-40
LinearAlgebra.floatmin2(::Type{Double16}) = unsafe_double(Float16, Float16(8.0), Float16(0.0))

const _DFmat{T} = StridedMatrix{<:Union{DoubleFloat{T},Complex{DoubleFloat{T}}}}

# solve TA*Y + Y*TB = F in place of F, with TA (m x m) and TB (n x n)
# upper triangular; column-by-column back-substitution
function _sylvester_uppertri!(TA::Matrix{E}, TB::Matrix{E}, F::Matrix{E}) where {E<:Number}
    m, n = size(F)
    @inbounds for j in 1:n
        for i in 1:(j - 1)                       # couple in already-solved columns
            c = TB[i, j]
            if !iszero(c)
                for r in 1:m
                    F[r, j] -= F[r, i] * c
                end
            end
        end
        lam = TB[j, j]                        # (TA + lam*I) y = F[:,j]
        for i in m:-1:1
            s = F[i, j]
            for k in (i + 1):m
                s -= TA[i, k] * F[k, j]
            end
            den = TA[i, i] + lam
            iszero(den) && throw(SingularException(i))
            F[i, j] = s / den
        end
    end
    return F
end
