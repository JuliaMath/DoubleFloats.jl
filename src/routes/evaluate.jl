# The fallback's predicate is Returns(true). Skipping it also keeps a
# one-route chain as cheap as a direct call to the kernel.
@inline evaluate(rs::Tuple{Route}, args...) = first(rs).kernel(args...)

@inline function evaluate(rs::Tuple{Route,Vararg{Route}}, args...)
    r = first(rs)
    return r.admits(args...) ? r.kernel(args...) : evaluate(Base.tail(rs), args...)
end

_selected_route(::Tuple{}, args...) = nothing
_selected_route(rs::Tuple{Route}, args...) =
    applicable(first(rs).kernel, args...) ? first(rs) : nothing

function _selected_route(rs::Tuple{Route,Vararg{Route}}, args...)
    r = first(rs)
    return applicable(r.admits, args...) && r.admits(args...) ? r : _selected_route(Base.tail(rs), args...)
end

"""
    route(f, x)
    route(f, x, y, ...)
    route(f, values::AbstractVector)

Return the declared scalar route that evaluates `f` on the arguments, or
`nothing` when there is no declaration for their type. Several scalar
arguments have one type; the declaration for that number of arguments is
used when there is one. For a vector, return
the name and admitted fraction for each unary batch route. Each fraction measures
that route's predicate independently and is zero for an empty vector.

```jldoctest
julia> last(only(DoubleFloats.route(acoth, Double64[1, 50])))
0.5
```
"""
route(f, x::T) where {T} = _selected_route(routes(f, T), x)
function route(f, x::T, y::T, rest::T...) where {T}
    args = (x, y, rest...)
    byarity = routes(f, map(typeof, args)...)
    return _selected_route(isempty(byarity) ? routes(f, T) : byarity, args...)
end

function route(f, values::AbstractVector{T}) where {T}
    rs = filter(r -> hasmethod(r.admits, Tuple{T}), routes(f, T, Batch()))
    return map(rs) do r
        r.name => (isempty(values) ? 0.0 : count(r.admits, values) / length(values))
    end
end
