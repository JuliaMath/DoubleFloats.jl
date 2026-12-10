"""
    DoubleFloats.simdmap!(f, dest, x[, y]; threaded=false)

Apply a scalar operation elementwise into `dest` and return it. All vector
operands must have the same axes as `dest`. For power, `y` may also be a
scalar exponent. Tuple results occupy one destination element.
Dense vectors may use specialized kernels with their own rounding.

Overlapping inputs are read from snapshots of their values at entry. By default,
a scalar error leaves the preceding writes in index order. With
`threaded=true`, supported operations on disjoint dense vectors run in
parallel when the vectors are long enough and Julia has more than one
thread; a failing task may leave writes in other chunks. A call that can
never run in parallel throws an `ArgumentError` when `threaded=true`: an
operation or element type without a threaded kernel, storage other than
`Vector`, or an input that overlaps the destination.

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
arguments, kernel selection, and rounding. Tuple results occupy one
destination element.

```jldoctest
julia> DoubleFloats.simdmap(abs, [-2, 0, 3])
3-element Vector{Int64}:
 2
 0
 3
```
"""
simdmap(f, x::AbstractVector; threaded::Bool = false) = _simdmap(f, (x,), threaded)
simdmap(f, x::AbstractVector, y::AbstractVector; threaded::Bool = false) = _simdmap(f, (x, y), threaded)
simdmap(f::typeof(^), x::AbstractVector, y::Number; threaded::Bool = false) = _simdmap(f, (x, y), threaded)

function _simdmap(f, args, threaded)
    result = Base.promote_op(f, map(_batch_argtype, args)...)
    return _simdmap!(f, similar(first(args), result), args, threaded)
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
    if threaded
        threshold = _batch_thread_min(f, types...)
        (threshold < typemax(Int) && _batch_thread_output(eltype(dest), first(types))) ||
            _not_threaded("there is no threaded kernel for this operation and these element types")
        workers > 1 && n >= threshold && return _batch_threaded!(kernel, f, dest, args, n, workers)
    end
    return _batch_blocks!(kernel, f, dest, args, 1:n)
end

@noinline _not_threaded(reason) = throw(ArgumentError(string("threaded = true cannot be honoured: ", reason)))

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
    threaded && _not_threaded("the destination and inputs must be disjoint Vectors of an isbits element type")
    sources = map(x -> _batch_source(dest, x), args)
    return _batch_scalar!(f, dest, sources, axis)
end

# Plain dense broadcasts use the same kernels as simdmap!. Restrict the
# dispatch to unexpanded, unfused operands with safe storage.
const _PlainPairStyle = Base.Broadcast.DefaultArrayStyle{1}
const _BroadcastPair = Union{Double32,Double64}

@inline _dense_broadcast_source(dest, x) =
    axes(x) == axes(dest) && (x === dest || !_batch_overlaps(dest, x))

@inline _default_broadcast!(dest, bc) =
    invoke(copyto!, Tuple{AbstractArray,Base.Broadcast.Broadcasted}, dest, bc)

@inline _ordinary_batch_pair(x) = 0.0625 <= abs(HI(x)) <= 32
@inline _ordinary_batch_pairs(x, y) = _ordinary_batch_pair(x) & _ordinary_batch_pair(y)
@inline _floor_batch_range(x) = abs(HI(x)) < 128
@inline function _floor_batch(x::DoubleFloat{F}) where {F}
    h, l = HILO(x)
    nearest = floor(h)
    bits = reinterpret(_uinttype(F), l)
    sign = one(bits) << (8 * sizeof(F) - 1)
    step = (h == nearest) & (bits > sign)
    return unsafe_double(F, ifelse(step, nearest - one(F), nearest), zero(F))
end
@inline _division_batch(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F} =
    unsafe_double(F, div_pair_core(HILO(x), HILO(y))...)
@inline _ordered_product_batch(x::Double64, y::Double64) =
    unsafe_double(Float64, _panel_product(HILO(x)..., HILO(y)...)...)
@inline _half_root_batch(x::Double16) = _half_root_split(Float32(HI(x)) + Float32(LO(x)))

@inline _broadcast_kernel(f, T) = nothing
@inline _broadcast_kernel(::typeof(floor), ::Type{<:_BroadcastPair}) =
    _BatchKernel(_floor_batch_range, _floor_batch)
@inline _broadcast_kernel(::typeof(inv), ::Type{Double64}) = _BatchKernel(_ordinary_batch_pair, _batch_inv)
@inline _broadcast_kernel(::typeof(inv), ::Type{Double32}) =
    _BatchKernel(x -> _inv_float64(x) !== nothing, _single_inv_batch)
@inline function _single_inv_batch(x::Double32)
    result = inv(Float64(HI(x)) + Float64(LO(x)))
    h = Float32(result)
    l = Float32(result - Float64(h))
    # Admission keeps the reciprocal finite and normal, so Fast2Sum
    # normalizes even a residual rounded to the high-word midpoint.
    s, e = two_hilo_sum_(h, l)
    return unsafe_double(Float32, s, ifelse(iszero(l), 0f0, e))
end
@inline _broadcast_kernel(::typeof(sqrt), ::Type{Double32}) =
    routes(sqrt, Double32, _BatchCall(Double32))
@inline _broadcast_kernel(::typeof(sqrt), ::Type{Double16}) =
    _BatchKernel(x -> _half_root_argument(x) !== nothing, _half_root_batch)
@inline _broadcast_kernel(::typeof(/), ::Type{<:_BroadcastPair}) =
    _BatchKernel(_ordinary_batch_pairs, _division_batch)
@inline _broadcast_kernel(::typeof(*), ::Type{Double64}) =
    _BatchKernel(_ordinary_batch_pairs, _ordered_product_batch)

@inline function _plain_pair_broadcast!(kernel, f, dest, args)
    # Unlike a simdmap! route with multiple choices, every operation here
    # has just one predicate. Test the lanes with a SIMD reduction.
    for start in 1:256:length(dest)
        block = start:min(start + 255, length(dest))
        good = true
        @inbounds @simd for i in block
            good &= _batch_eligible(kernel, args, i)
        end
        _batch_apply!(good ? kernel : nothing, f, dest, args, block)
    end
    return dest
end

const _PlainPairUnary = Union{typeof(floor),typeof(inv),typeof(sqrt)}
const _PlainPairBinary = Union{typeof(/),typeof(*)}
function Base.copyto!(
    dest::Vector{T}, bc::Base.Broadcast.Broadcasted{_PlainPairStyle,A,F,Tuple{Vector{T}}},
) where {T<:DoubleFloat,A,F<:_PlainPairUnary}
    x = only(bc.args)
    kernel = _broadcast_kernel(bc.f, T)
    if kernel !== nothing && length(dest) >= 64 && axes(bc) == axes(dest) &&
       _dense_broadcast_source(dest, x) && !Base.get_zero_subnormals()
        return _plain_pair_broadcast!(kernel, bc.f, dest, bc.args)
    end
    return _default_broadcast!(dest, bc)
end

function Base.copyto!(
    dest::Vector{T}, bc::Base.Broadcast.Broadcasted{_PlainPairStyle,A,F,Tuple{Vector{T},Vector{T}}},
) where {T<:DoubleFloat,A,F<:_PlainPairBinary}
    x, y = bc.args
    kernel = _broadcast_kernel(bc.f, T)
    if kernel !== nothing && length(dest) >= 64 && axes(bc) == axes(dest) &&
       _dense_broadcast_source(dest, x) && _dense_broadcast_source(dest, y) && !Base.get_zero_subnormals()
        return _plain_pair_broadcast!(kernel, bc.f, dest, bc.args)
    end
    return _default_broadcast!(dest, bc)
end

function Base.copyto!(
    dest::Vector{Float64}, bc::Base.Broadcast.Broadcasted{_PlainPairStyle,A,Type{Float64},Tuple{Vector{T}}},
) where {T<:Union{Double16,Double32},A}
    x = only(bc.args)
    if axes(bc) != axes(dest) || !_dense_broadcast_source(dest, x) || Base.get_zero_subnormals()
        return _default_broadcast!(dest, bc)
    end
    if T === Double16
        ordinary = true
        @inbounds @simd for i in eachindex(x)
            hi = Float32(HI(x[i]))
            ordinary &= (0f0 < abs(hi)) & (abs(hi) < Inf32)
        end
        if ordinary
            @inbounds @simd for i in eachindex(dest, x)
                dest[i] = Float64(HI(x[i])) + Float64(LO(x[i]))
            end
            return dest
        end
    end
    @inbounds @simd for i in eachindex(dest, x)
        hi, lo = Float64(HI(x[i])), Float64(LO(x[i]))
        dest[i] = ifelse(iszero(lo), hi, hi + lo)
    end
    return dest
end
