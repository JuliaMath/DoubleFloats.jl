@inline function Base.hypot(x::DoubleFloat{F}, y::DoubleFloat{F}) where {F<:IEEEFloat}
    return unsafe_double(F, hypot_g(HILO(x)..., HILO(y)...)...)
end

# Julia 1.10 and 1.11 can lower the half-word path to contract-marked
# Float32 products. Float64 holds both input sums exactly.
@static if VERSION < v"1.12"
    @inline Base.hypot(x::Double16, y::Double16) = Double16(hypot(Float64(x), Float64(y)))
end

# `x` and `y` divided by their hypotenuse, so that the squares of the two
# results sum to one.
function _unit_pair(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
    hypotenuse = hypot(x, y)
    if !iszero(hypotenuse) && isfinite(hypotenuse)
        xnorm = x / hypotenuse
        ynorm = y / hypotenuse
    else
        # try for xnorm, ynorm such that xnorm + ynorm == 1
        xnorm = x/(x+y)
        ynorm = y/(x+y)
    end
    return xnorm, ynorm
end

@inline _batch_hypot_range(x, y) = _batch_abs_bounded(x, 0.25, 8.0) & _batch_abs_bounded(y, 0.25, 8.0)

@inline _batch_positive_hypot_range(x, y) = _batch_bounded(x, 0.25, 8.0) & _batch_bounded(y, 0.25, 8.0)

@inline function _batch_positive_hypot(ax, ay)
    # Within this finite nonzero window both absolute heads are positive.
    # Base's min and max both select the second operand on a tie.
    small = ifelse(_batch_positive_less(ax, ay), ax, ay)
    large = ifelse(_batch_positive_less(ay, ax), ax, ay)
    r = _batch_div(small, large)
    r = _batch_mul(r, r)
    root = _batch_sqrt(_batch_add(one(Double64), r))
    # Match the fixed product order in the scalar word kernel.
    return unsafe_double(Float64, mul_pair_core(HILO(large), HILO(root))...)
end

@inline _batch_hypot(x, y) = _batch_positive_hypot(_batch_abs(x), _batch_abs(y))

@inline function _batch_normalize(x, y, magnitude::F) where {F}
    h = magnitude(x, y)
    return _batch_div(x, h), _batch_div(y, h)
end

routes(::typeof(hypot), ::Type{Double64}, ::_BatchCall{Double64,Double64}) = _BatchAlternatives(
    _BatchKernel(_batch_positive_hypot_range, _batch_positive_hypot),
    _BatchKernel(_batch_hypot_range, _batch_hypot),
)

routes(::typeof(_unit_pair), ::Type{Double64}, ::_BatchCall{Tuple{Double64,Double64},Double64}) =
    _BatchAlternatives(
        _BatchKernel(_batch_positive_hypot_range, (x, y) -> _batch_normalize(x, y, _batch_positive_hypot)),
        _BatchKernel(_batch_hypot_range, (x, y) -> _batch_normalize(x, y, _batch_hypot)),
    )
