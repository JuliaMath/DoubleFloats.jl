# The query lists the lane kernels in the same order as block selection.
# Placeholders and repair limits remain properties of the block plan.
_batch_kernels(k::_BatchKernel) = (k,)
_batch_kernels(k::_BatchRepair) = _batch_kernels(k.kernel)
_batch_kernels(k::_BatchAlternatives) = (_batch_kernels(k.preferred)..., _batch_kernels(k.secondary)...)
_batch_kernels(k::Tuple) = k

function _describe_batch(plan, names, valid, measured)
    return map(names, _batch_kernels(plan)) do name, kernel
        Route(name, kernel, valid, measured, sampled, forward, _ELEMENTARY_FORWARD_LIMIT,
            false, "Normalized finite operands in the admitted band", "planning/checkpoint.md")
    end
end

for (f, result, names, valid) in (
    (inv, Double64, ("reciprocal",), (-0x1p256, 0x1p256)),
    (exp, Double64, ("exponential",), (-670.0, _EXP_FINE_MAX)),
    (exp2, Double64, ("binary exponential with lane repair",), (-966.0, 1023.0)),
    (exp10, Double64, ("decimal exponential",), (-300.0, 300.0)),
    (expm1, Double64, ("offset series", "central polynomial", "exponential and subtract with lane repair"), (-670.0, 670.0)),
    (log, Double64, ("near-one logarithm", "table logarithm"), (0.0, 0x1p500)),
    (log2, Double64, ("near-one binary logarithm", "table binary logarithm"), (0.0, 0x1p500)),
    (log10, Double64, ("near-one decimal logarithm", "table decimal logarithm"), (0.0, floatmax(Float64))),
    (log1p, Double64, ("logarithm of one plus a small offset",), (0.005, 0.05)),
    (sin, Double64, ("Taylor sine", "circular sine"), (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    (cos, Double64, ("Taylor cosine", "circular cosine"), (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    (sincos, Tuple{Double64,Double64}, ("Taylor sine and cosine", "circular sine and cosine"),
        (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    (cis, ComplexDF64, ("Taylor complex exponential", "circular complex exponential"),
        (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    (tan, Double64, ("central tangent", "circular ratio"), (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    (cot, Double64, ("reciprocal of central tangent",), (0.005, 0.09)),
    (atan, Double64, ("dyadic arctangent",), (0.005, 1.0)),
    (sinh, Double64, ("central hyperbolic sine", "exponential and reciprocal"), (-5.0, 5.0)),
    (cosh, Double64, ("central hyperbolic cosine", "exponential and reciprocal"), (-5.0, 5.0)),
    (tanh, Double64, ("central hyperbolic tangent", "decaying exponential"), (-5.0, 5.0)),
    (csch, Double64, ("reciprocal of hyperbolic sine",), (1.1, 5.0)),
    (sech, Double64, ("reciprocal of hyperbolic cosine",), (1.1, 5.0)),
    (coth, Double64, ("ratio of hyperbolic cosine to sine",), (1.1, 5.0)),
)
    measured = (max(valid[1], -8.0), min(valid[2], 8.0))
    @eval routes(::typeof($f), ::Type{Double64}, ::Batch) =
        _describe_batch(routes($f, Double64, _BatchCall($result)), $names, $valid, $measured)
end

for f in (hypot, _unit_pair)
    result = f === hypot ? Double64 : Tuple{Double64,Double64}
    names = f === hypot ? ("positive hypotenuse", "signed hypotenuse") :
            ("normalize positive pair", "normalize signed pair")
    @eval routes(::typeof($f), ::Type{Double64}, ::Batch) =
        _describe_batch(routes($f, Double64, _BatchCall($result, Double64)), $names, (-8.0, 8.0), (-8.0, 8.0))
end

function routes(::typeof(^), ::Type{Double64}, ::Batch)
    pair = routes(^, Double64, _BatchCall(Double64, Double64))
    fifth = routes(^, Double64, _BatchCall(Double64, 5))
    fifth_kernel = _BatchKernel((x, y) -> y isa Int && y == 5 && fifth.eligible(x, y), fifth.evaluate)
    if pair === nothing
        return _describe_batch(fifth_kernel, ("fifth power",), (0.5, 1.5), (0.5, 1.5))
    end
    pair_kernel = _BatchKernel((x, y) -> y isa Double64 && pair.eligible(x, y), pair.evaluate)
    return _describe_batch((pair_kernel, fifth_kernel), ("positive real power", "fifth power"), (0.5, 1.5), (0.5, 1.5))
end

for f in (square, abs2, exp, sin, cos, sinh, cosh, tan, cot, csc, sec, tanh, coth, csch, sech)
    result = f === abs2 ? Double64 : ComplexDF64
    name = "bounded complex $f"
    @eval routes(::typeof($f), ::Type{ComplexDF64}, ::Batch) =
        _describe_batch(routes($f, ComplexDF64, _BatchCall($result)), ($name,), (0.005, 5.0), (0.005, 5.0))
end
