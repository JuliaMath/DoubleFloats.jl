function matrixfunction(fn::Function, m::Matrix{DoubleFloat{T}}) where {T<:IEEEFloat}
    issquare(m) || throw(ErrorException("matrix must be square"))
    F = eigen(m)
    evecs = F.vectors
    rank(evecs) == size(m)[1] || throw(ErrorException("matrix is not diagonalizable"))
    # a real spectrum may still need the complex plane (e.g. log of a
    # negative eigenvalue); retry there rather than escaping a DomainError
    fnevals = try
        fn.(F.values)
    catch e
        e isa DomainError || rethrow()
        fn.(Complex{DoubleFloat{T}}.(F.values))
    end
    result = (evecs * Diagonal(fnevals)) / evecs
    return result isa Matrix{Complex{DoubleFloat{T}}} ? _strip_imag_dust(result) : result
end

function matrixfunction(fn::Function, m::Matrix{Complex{DoubleFloat{T}}}) where {T<:IEEEFloat}
    issquare(m) || throw(ErrorException("matrix must be square"))
    F = eigen(m)
    evecs = F.vectors
    rank(evecs) == size(m)[1] || throw(ErrorException("matrix is not diagonalizable"))
    fnevals = fn.(F.values)
    return (evecs * Diagonal(fnevals)) / evecs
end

# exp, log, sqrt, and the trig/hyperbolic families have dedicated
# defective-safe implementations in matfun.jl; the functions below still
# use eigen-diagonalization and require a diagonalizable argument
for F in
    (:cbrt, :sinpi, :cospi, :asin, :acos, :atan, :acsc, :asec, :acot, :asinh, :acosh, :atanh, :acsch, :asech, :acoth)
    @eval begin
        function Base.$F(m::Matrix{DoubleFloat{T}}) where {T<:IEEEFloat}
            return matrixfunction($F, m)
        end
        function Base.$F(m::Matrix{Complex{DoubleFloat{T}}}) where {T<:IEEEFloat}
            return matrixfunction($F, m)
        end
    end
end
