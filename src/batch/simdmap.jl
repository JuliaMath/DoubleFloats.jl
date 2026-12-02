"""
    DoubleFloats.simdmap!(f, dest, x[, y]; threaded=false)

Apply a scalar operation elementwise into `dest` and return it. All vector
operands must have the same axes as `dest`. For power, `y` may also be a
scalar exponent. Tuple results occupy one destination element.
Dense vectors may use specialized kernels with their own rounding.

Overlapping inputs are read from snapshots of their values at entry. By default,
a scalar error leaves the preceding writes in index order. With
`threaded=true`, supported operations on sufficiently large, disjoint dense
vectors can run in parallel. A failing task may leave writes in other chunks.

```jldoctest
julia> destination = zeros(Int, 3);

julia> DoubleFloats.simdmap!(abs, destination, [-2, 0, 3]) === destination
true
```
"""
@inline simdmap!(f::F, dest::AbstractVector, x::AbstractVector; threaded::Bool = false) where {F} =
    _simdmap!(f, dest, (x,), threaded)
@inline simdmap!(f::F, dest::AbstractVector, x::AbstractVector, y::AbstractVector; threaded::Bool = false) where {F} =
    _simdmap!(f, dest, (x, y), threaded)
@inline simdmap!(f::typeof(^), dest::AbstractVector, x::AbstractVector, y::Number; threaded::Bool = false) =
    _simdmap!(f, dest, (x, y), threaded)

"""
    DoubleFloats.simdmap(f, x[, y]; threaded=false)

Allocate the destination and apply [`simdmap!`](@ref) with the same
kernel selection and rounding. Tuple results occupy one destination
element.

```jldoctest
julia> DoubleFloats.simdmap(abs, [-2, 0, 3])
3-element Vector{Int64}:
 2
 0
 3
```
"""
function simdmap(f, x::AbstractVector, rest::Vararg{Union{AbstractVector,Number}}; threaded::Bool = false)
    args = (x, rest...)
    result = Base.promote_op(f, map(_batch_argtype, args)...)
    return simdmap!(f, similar(x, result), args...; threaded)
end

const _BatchReal = Union{Double64,Double32,Double16}
const _BatchComplex = Union{ComplexDF64,ComplexDF32,ComplexDF16}
const _BatchUnary = Union{
    typeof.((
        exp2,
        exp,
        exp10,
        expm1,
        log2,
        log,
        log10,
        log1p,
        sin,
        cos,
        tan,
        cot,
        sincos,
        cis,
        sinpi,
        cospi,
        tanpi,
        sincospi,
        cispi,
        atan,
        asin,
        acos,
        acsc,
        asec,
        acot,
        sinh,
        cosh,
        tanh,
        csch,
        sech,
        coth,
        asinh,
        acosh,
        atanh,
        acsch,
        asech,
        acoth,
        sqrt,
        square,
        abs2,
        csc,
        sec,
    ))...,
}

_batch_thread_min(f, types...) = typemax(Int)
_batch_thread_min(::_BatchUnary, ::Type{<:Union{_BatchReal,_BatchComplex}}) = 4096
_batch_thread_min(::Union{typeof(atan),typeof(atanxy)}, ::Type{T}, ::Type{T}) where {T<:_BatchReal} = 4096
_batch_thread_min(::typeof(^), ::Type{T}, ::Type{T}) where {T<:_BatchReal} = 4096
_batch_thread_min(::typeof(^), ::Type{<:_BatchReal}, ::Type{Int}) = 65536
_batch_thread_min(::typeof(inv), ::Type{Double64}) = 65536
_batch_thread_min(::Union{typeof(hypot),typeof(_unit_pair)}, ::Type{Double64}, ::Type{Double64}) = 16384

@inline function _batch_dense!(f::F, dest, args, threaded) where {F}
    types = map(_batch_argtype, args)
    call = _BatchCall(eltype(dest), map(x -> x isa Number ? x : eltype(x), Base.tail(args))...)
    kernel = routes(f, first(types), call)
    n = length(dest)
    workers = Threads.nthreads()
    if threaded &&
       workers > 1 &&
       _batch_thread_output(eltype(dest), first(types)) &&
       n >= _batch_thread_min(f, types...)
        return _batch_threaded!(kernel, f, dest, args, n, workers)
    end
    return _batch_blocks!(kernel, f, dest, args, 1:n)
end

_batch_thread_output(R, X) = false
_batch_thread_output(R, ::Type{T}) where {T<:_BatchReal} = R === T || R === Complex{T} || R === Tuple{T,T}
_batch_thread_output(R, ::Type{Complex{T}}) where {T<:_BatchReal} = R === T || R === Complex{T}

@noinline function _batch_threaded!(kernel, f::F, dest, args, n, workers) where {F}
    chunks = min(workers, cld(n, _BATCH_BLOCK))
    width, extra = divrem(n, chunks)
    # :dynamic admits callers on worker threads. The chunk boundaries
    # are independent of which Julia task executes the chunk.
    Threads.@threads :dynamic for chunk in 1:chunks
        lo = (chunk - 1) * width + min(chunk - 1, extra) + 1
        hi = chunk * width + min(chunk, extra)
        _batch_blocks!(kernel, f, dest, args, lo:hi)
    end
    return dest
end

_batch_same_axis(axis, x::Number) = true
_batch_same_axis(axis, x::AbstractVector) = axes(x, 1) == axis

@inline function _simdmap!(f::F, dest, args, threaded) where {F}
    axis = axes(dest, 1)
    all(x -> _batch_same_axis(axis, x), args) || throw(DimensionMismatch("all vector axes must match the destination"))
    isempty(dest) && return dest
    if dest isa Vector &&
       isbitstype(eltype(dest)) &&
       all(x -> x isa Union{Vector,Number}, args) &&
       all(x -> !_batch_overlaps(dest, x), args)
        return _batch_dense!(f, dest, args, threaded)
    end
    sources = map(x -> _batch_source(dest, x), args)
    return _batch_scalar!(f, dest, sources, axis)
end
