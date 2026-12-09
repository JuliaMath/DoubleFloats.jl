# Cache common Double64 entry points without loading optional dependencies.
let T = Double64
    precompile(T, (Float64,))
    precompile(T, (Float64, Float64))
    for f in (+, *, /)
        precompile(f, (T, T))
    end
    for f in (sqrt, exp, log, sin, string)
        precompile(f, (T,))
    end
    precompile(show, (IOBuffer, T))
    precompile(parse, (Type{T}, String))
    precompile(*, (Matrix{T}, Matrix{T}))
    precompile(LinearAlgebra.lu, (Matrix{T},))
end
