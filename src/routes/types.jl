@enum Tier exact bounded sampled
@enum Metric forward lattice residual

struct Batch end

struct Route{A,K}
    name::String
    admits::A
    kernel::K
    valid::NTuple{2,Float64}
    measured::NTuple{2,Float64}
    tier::Tier
    metric::Metric
    bound::Float64
    identical::Bool
    precondition::String
    source::String
    samples::Union{Int,Nothing}
end

function Route(
    name, admits, kernel, valid, measured, tier, metric, bound, identical, precondition, source;
    samples = nothing,
)
    return Route(name, admits, kernel, valid, measured, tier, metric, bound, identical, precondition, source, samples)
end

routes(f, ::Type) = ()
routes(f, ::Type, ::Batch) = ()

# Family files register the batch kernels that simdmap! executes.

struct _BatchKernel{P,F}
    eligible::P
    evaluate::F
end

_BatchKernel(r::Route) = _BatchKernel(r.admits, r.kernel)

function Route(
    name, batch::_BatchKernel, valid, measured, tier, metric, bound, identical, precondition, source;
    samples = nothing,
)
    return Route(name, batch.eligible, batch.evaluate, valid, measured, tier, metric,
        bound, identical, precondition, source; samples)
end

struct _BatchRepair{K}
    kernel::K
    placeholder::Double64
end

struct _BatchAlternatives{P,S}
    preferred::P
    secondary::S
end

# The execution query carries the destination and the optional right
# argument type. A scalar integer exponent also carries its value.
struct _BatchCall{R,T}
    exponent::Int
end

_BatchCall(::Type{R}) where {R} = _BatchCall{R,Nothing}(0)
_BatchCall(::Type{R}, ::Type{T}) where {R,T} = _BatchCall{R,T}(0)
_BatchCall(::Type{R}, n::Int) where {R} = _BatchCall{R,Int}(n)
_BatchCall(::Type{R}, x::Number) where {R} = _BatchCall{R,typeof(x)}(0)

routes(f, ::Type, ::_BatchCall) = nothing
const _BATCH_BLOCK = 64
# Shorter blocks retain more eligible lanes when a mixed block needs
# scalar evaluation. Repair uses the full width of its UInt64 mask.
_batch_width(k) = 32
_batch_width(k::_BatchRepair) = _BATCH_BLOCK
_batch_width(k::_BatchAlternatives) = _batch_width(k.preferred)
