struct Guarantee
    tier::Tier
    metric::Union{Metric,Nothing}
    bound::Union{Float64,Nothing}
    measured::Tuple{Vararg{NTuple{2,Float64}}}
    samples::Union{Int,Nothing}
    source::Tuple{Vararg{String}}
    preconditions::Tuple{Vararg{String}}
end

function Base.show(io::IO, g::Guarantee)
    print(io, "Guarantee(tier = ", g.tier, ", metric = ", g.metric, ", bound = ", g.bound,
        ", measured = ", g.measured, ", samples = ", g.samples, ", source = ", repr(g.source),
        ", preconditions = ", repr(g.preconditions), ')')
end

_route_guarantee(::Tuple{}) = nothing

function _route_guarantee(chain::Tuple{Route,Vararg{Route}})
    tier = maximum(r -> r.tier, chain)
    approximate = filter(r -> r.tier !== exact, chain)
    applicable = isempty(approximate) ? chain : approximate
    metric = first(applicable).metric
    common_metric = all(r -> r.metric === metric, approximate)
    bound = common_metric ? maximum(r -> r.bound, applicable) : nothing
    measured = map(r -> r.measured, chain)
    sampled_routes = filter(r -> r.tier === sampled, chain)
    counts = isempty(sampled_routes) ? chain : sampled_routes
    samples = all(r -> r.samples !== nothing, counts) ? sum(r -> r.samples, counts) : nothing
    sources = Tuple(unique(filter(!isempty, map(r -> r.source, chain))))
    preconditions = Tuple(unique(filter(!isempty, map(r -> r.precondition, chain))))
    return Guarantee(tier, common_metric ? metric : nothing, bound, measured, samples, sources, preconditions)
end

"""
    guarantee(f, T)
    guarantee(f, T, r::Route)

Return the guarantee of the scalar chain, or of a declared scalar or batch
route `r`. Return `nothing` when the requested contract is absent.

A chain reports its weakest tier and largest bound in a shared metric.
Exact routes can use any metric. If the approximate routes use different
metrics, the combined metric and bound are `nothing`. Measured intervals
are listed in route order, and every reported precondition applies. The
sample count is available when each sampled route declares a count.

```jldoctest
julia> DoubleFloats.guarantee(acoth, Double64).bound
2.225
```
"""
guarantee(f, T::Type) = _route_guarantee(routes(f, T))

function guarantee(f, T::Type, r::Route)
    same_route(candidate) = candidate === r
    declared = any(same_route, routes(f, T)) || any(same_route, routes(f, T, Batch()))
    return declared ? _route_guarantee((r,)) : nothing
end
