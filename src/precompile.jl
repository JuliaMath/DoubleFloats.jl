# Cache common entry points without loading optional dependencies. The
# cost is precompilation time and cache size; benchmark/latency.jl reports
# the first-call times these statements buy and checks that each matches
# a method.
let T = Double64
    precompile(T, (Float64,))
    precompile(T, (Float64, Float64))
    for f in (+, *, /, ^, mod, rem)
        precompile(f, (T, T))
    end
    precompile(^, (T, Int))
    for f in (sqrt, exp, log, sin, string)
        precompile(f, (T,))
    end
    precompile(hash, (T, UInt))
    precompile(show, (IOBuffer, T))
    precompile(show, (Base.TTY, T))
    precompile(show, (IOContext{Base.TTY}, MIME"text/plain", T))
    precompile(show, (IOContext{IOBuffer}, MIME"text/plain", T))
    precompile(print, (IOBuffer, T))
    precompile(print, (Base.TTY, T))
    precompile(parse, (Type{T}, String))
    precompile(*, (Matrix{T}, Matrix{T}))
    precompile(*, (Matrix{T}, Vector{T}))
    precompile(LinearAlgebra.lu, (Matrix{T},))
    precompile(inv, (Matrix{T},))
    precompile(\, (Matrix{T}, Vector{T}))
    precompile(\, (Matrix{T}, Matrix{T}))
    precompile(exp, (Matrix{T},))
end

let T = Double32
    precompile(T, (Float32,))
    precompile(T, (Float64,))
    for f in (+, -, *, /)
        precompile(f, (T, T))
    end
    for f in (sqrt, exp, log, sin, string)
        precompile(f, (T,))
    end
    precompile(show, (IOBuffer, T))
    precompile(show, (IOContext{Base.TTY}, MIME"text/plain", T))
end
