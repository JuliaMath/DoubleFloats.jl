# --- lq -------------------------------------------------------------------

# the LQ of A and the QR of A' are two views of one factorization:
#   A' = Q_qr * R   ==>   A = R' * Q_qr' = L * Q_lq
# lq() stores factors = (qr(A').factors)' and tau = conj(qr(A').tau), so
# this helper reconstructs the underlying QRPackedQ exactly
_lq_qrQ(factors::AbstractMatrix, tau::AbstractVector) = LinearAlgebra.QRPackedQ(Matrix(adjoint(factors)), conj.(tau))
_lq_qrQ(Q::LinearAlgebra.LQPackedQ) = _lq_qrQ(Q.factors, Q.τ)

function LinearAlgebra.lq(A::_DFmat{T}) where {T<:IEEEFloat}
    F = qr(Matrix(adjoint(A)))               # generic pure-Julia Householder QR
    return LinearAlgebra.LQ(Matrix(adjoint(F.factors)), conj.(F.τ))
end

# materialization (the BlasFloat path uses LAPACK.orglq!): the thin
# min(m,n) x n row-block of Q, matching the LAPACK-backed convention
function Base.Matrix{MT}(
    Q::LinearAlgebra.LQPackedQ{E},
) where {MT,E<:Union{DoubleFloat{<:IEEEFloat},Complex{<:DoubleFloat{<:IEEEFloat}}}}
    m, n = size(Q.factors)
    Qfull = lmul!(_lq_qrQ(Q), Matrix{E}(I, n, n))
    return convert(Matrix{MT}, Matrix(adjoint(view(Qfull, :, 1:min(m, n)))))
end

# multiplication kernels (Q_lq == Q_qr'), delegated to the generic
# QRPackedQ machinery
function LinearAlgebra.lmul!(
    Q::LinearAlgebra.LQPackedQ{E},
    B::AbstractVecOrMat,
) where {E<:Union{DoubleFloat{<:IEEEFloat},Complex{<:DoubleFloat{<:IEEEFloat}}}}
    return lmul!(adjoint(_lq_qrQ(Q)), B)
end

function LinearAlgebra.lmul!(
    aQ::LinearAlgebra.AdjointQ{<:Any,<:LinearAlgebra.LQPackedQ{E}},
    B::AbstractVecOrMat,
) where {E<:Union{DoubleFloat{<:IEEEFloat},Complex{<:DoubleFloat{<:IEEEFloat}}}}
    return lmul!(_lq_qrQ(parent(aQ)), B)
end

function LinearAlgebra.rmul!(
    A::AbstractMatrix,
    Q::LinearAlgebra.LQPackedQ{E},
) where {E<:Union{DoubleFloat{<:IEEEFloat},Complex{<:DoubleFloat{<:IEEEFloat}}}}
    return rmul!(A, adjoint(_lq_qrQ(Q)))
end

function LinearAlgebra.rmul!(
    A::AbstractMatrix,
    aQ::LinearAlgebra.AdjointQ{<:Any,<:LinearAlgebra.LQPackedQ{E}},
) where {E<:Union{DoubleFloat{<:IEEEFloat},Complex{<:DoubleFloat{<:IEEEFloat}}}}
    return rmul!(A, _lq_qrQ(parent(aQ)))
end
