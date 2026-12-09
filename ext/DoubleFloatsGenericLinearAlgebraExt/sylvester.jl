# sylvester and lyap for DoubleFloat matrices
# ------------------------------------------------
# LinearAlgebra's implementations of these are LAPACK-only. The methods below use the standard algorithm:
#   * sylvester / lyap: complex Schur factorizations of both operands,
#     back-substitution on the triangular equation, transform back.
#     Cost O(m^3 + n^3 + mn(m+n)); real inputs return real solutions.
_up64mat(M) = eltype(M) <: Real ? Matrix{Double64}(M) : Matrix{Complex{Double64}}(M)

function _sylvester_schur(A::_DFmat{T}, B::_DFmat{T}, C::_DFmat{T}) where {T<:IEEEFloat}
    if T === Float16
        # Schur at Double16 precision is unreliable; solve in Double64
        X = sylvester(_up64mat(A), _up64mat(B), _up64mat(C))
        return eltype(X) <: Real ? Double16.(X) : Complex{Double16}.(X)
    end
    m = LinearAlgebra.checksquare(A)
    n = LinearAlgebra.checksquare(B)
    size(C) == (m, n) || throw(DimensionMismatch("C has size $(size(C)), expected ($m, $n)"))
    CT = Complex{DoubleFloat{T}}
    SA = schur(Matrix{CT}(A))
    SB = schur(Matrix{CT}(B))
    F = -(SA.Z' * Matrix{CT}(C) * SB.Z)
    _sylvester_uppertri!(SA.T, SB.T, F)
    X = SA.Z * F * SB.Z'
    allreal = eltype(A) <: Real && eltype(B) <: Real && eltype(C) <: Real
    return allreal ? real.(X) : X            # real data has a real solution
end
