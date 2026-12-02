_herm_eigen(m::Matrix{<:_DFRC{T}}) where {T<:IEEEFloat} = eigen(Hermitian(m))

function _mat_schur_restore(Z, U)
    if Z isa Matrix{ComplexDF64} && size(Z, 1) >= 16 && all(_mat_packable, Z) && all(_mat_packable, U)
        return (Z * U) * Matrix(adjoint(Z))
    end
    return Z * U * Z'
end

function _matsqrt_schur(m::Matrix{E}) where {E<:Number}
    CT = complex(real(E))
    S = schur(Matrix{CT}(m))
    U = _sqrt_uppertri(S.T)
    return _mat_schur_restore(S.Z, U)
end

function _matlog_schur(m::Matrix{E}) where {E<:Number}
    CT = complex(real(E))
    S = schur(Matrix{CT}(m))
    for i in 1:size(m, 1)
        iszero(S.T[i, i]) && throw(SingularException(i))
    end
    return _mat_schur_restore(S.Z, _log_uppertri(S.T))
end
