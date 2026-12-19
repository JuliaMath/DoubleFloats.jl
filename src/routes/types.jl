@enum Tier exact bounded sampled
@enum Metric forward lattice residual

struct Batch end

"""
    DoubleFloats.Route

One way of evaluating a function on a type, with the evidence for it.
[`DoubleFloats.route`](@ref) returns the record selected for an argument.

| Field | Meaning |
|:--|:--|
| `name` | Short description of the method |
| `admits` | Predicate on the arguments; the route is used where it holds |
| `kernel` | The function that computes the result |
| `valid` | Interval of the first argument on which the route is correct |
| `measured` | Interval on which the bound was measured |
| `tier` | `exact`, `bounded` (derived), or `sampled` (measured) |
| `metric` | `forward`, `lattice`, or `residual` |
| `bound` | Largest error in units of the metric |
| `identical` | Whether results equal those of the scalar reference bit for bit |
| `precondition` | What the caller must ensure |
| `source` | Document under `docs/` that holds the derivation or measurement |
| `samples` | Number of arguments measured, or `nothing` |

Records are values to read. Constructing one does not register a route.
"""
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
# A function with a route for one argument and another for two declares
# the second by both argument types, as `atan` does for `GPUDouble32`.
routes(f, ::Type, ::Type, ::Type...) = ()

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
