"""
    matrixfunction(f, A)

Evaluate a scalar function on the eigenvalues of a diagonalizable matrix and reconstruct the matrix function.

```jldoctest
julia> DoubleFloats.matrixfunction(square, Double64[2;;]) == Double64[4;;]
true
```
"""
function matrixfunction end

# sincos is implemented in matfun.jl (one matrix exponential for both)

# An exponent that is an integer as a pair, small enough for repeated
# squaring, the rule the scalar power uses.
@inline _integer_exponent(p::DoubleFloat) = isinteger(p) && abs(Float64(HI(p))) <= 0x1p20
@inline _integer_exponent(p) = false

function _matrix_power(m::Matrix, pw)
    _integer_exponent(pw) && return m^Int(pw)
    return exp(pw * log(m))
end

function Base.:(^)(m::Matrix{DoubleFloat{T}}, p::Union{IEEEFloat,DoubleFloat{T}}) where {T<:IEEEFloat}
    pw = DoubleFloat{T}(p)
    if T === Float64 &&
       HI(pw) == 0.5 &&
       iszero(LO(pw)) &&
       issquare(m) &&
       !isempty(m) &&
       all(_mat_ordinary, m) &&
       _mat_triangle(m) !== :general &&
       opnorm(m - I, 1) <= 0.625 &&
       all(i -> m[i, i] >= 0.375, axes(m, 1))
        return sqrt(m)
    end
    result = _matrix_power(m, pw)
    return result isa Matrix{Complex{DoubleFloat{T}}} ? _strip_imag_dust(result) : result
end
Base.:(^)(m::Matrix{Complex{DoubleFloat{T}}}, p::Union{IEEEFloat,DoubleFloat{T}}) where {T<:IEEEFloat} =
    _matrix_power(m, DoubleFloat{T}(p))
Base.:(^)(m::Matrix{DoubleFloat{T}}, p::Union{Complex{T},Complex{DoubleFloat{T}}}) where {T<:IEEEFloat} =
    _matrix_power(m, Complex{DoubleFloat{T}}(p))
Base.:(^)(m::Matrix{Complex{DoubleFloat{T}}}, p::Union{Complex{T},Complex{DoubleFloat{T}}}) where {T<:IEEEFloat} =
    _matrix_power(m, Complex{DoubleFloat{T}}(p))

# LinearAlgebra's b^A calls exp!, which exists only for BLAS element types.
Base.:(^)(b::Real, A::Matrix{<:_DFRC{T}}) where {T<:IEEEFloat} = exp(log(DoubleFloat{T}(b)) * A)
Base.:(^)(b::Complex, A::Matrix{<:_DFRC{T}}) where {T<:IEEEFloat} = exp(log(Complex{DoubleFloat{T}}(b)) * A)
Base.:(^)(::Irrational{:ℯ}, A::Matrix{<:_DFRC{T}}) where {T<:IEEEFloat} = exp(A)

const _OPTIONAL_FACTORIZATIONS = (Symbol("#eigen"), Symbol("#eigen!"), Symbol("#eigvals"),
    Symbol("#eigvals!"), Symbol("#schur"), Symbol("#schur!"), Symbol("#svd"), Symbol("#svd!"),
    Symbol("#svdvals"), Symbol("#svdvals!"), Symbol("#sylvester"), Symbol("#lyap"))

_is_double_matrix(::Type{<:AbstractMatrix{<:Union{DoubleFloat,Complex{<:DoubleFloat}}}}) = true
_is_double_matrix(::Type) = false

function _sylvester_schur end

LinearAlgebra.sylvester(A::_DFmat{T}, B::_DFmat{T}, C::_DFmat{T}) where {T<:IEEEFloat} =
    _sylvester_schur(A, B, C)

LinearAlgebra.lyap(A::_DFmat{T}, C::_DFmat{T}) where {T<:IEEEFloat} =
    _sylvester_schur(A, Matrix(A'), C)
