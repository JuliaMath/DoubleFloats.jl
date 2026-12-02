# julia --project=ENV test/gate_candidates.jl [samples per input class] [flush]
include("gate.jl")
using .ReplacementGate, DoubleFloats, Quadmath

const G = ReplacementGate
const DF = DoubleFloats

function shoulder(x)
    w = exp(DF.mul_by_half(abs(x)))
    return w * DF.mul_by_half(w)
end
sinh_shoulder(x) = copysign(shoulder(x), x)

function arc_candidate(f, x)
    isnan(x) && return x
    f === acot && return atan(inv(x))
    a = abs(x)
    reciprocal = f === acsc || f === asec
    valid = reciprocal ? a >= 1 : a <= 1
    valid || throw(DomainError(x))
    root = if reciprocal
        a > 0x1p54 ? a : sqrt((a - 1.0) * (a + 1.0))
    else
        sqrt((1.0 - a) * (1.0 + a))
    end
    if reciprocal
        return f === acsc ? copysign(atan(inv(root)), x) :
               signbit(x) ? DF.onepi - atan(root) : atan(root)
    end
    if f === asin
        return copysign(atan(a / root), x)
    end
    angle = atan(root / a)
    return signbit(x) ? DF.onepi - angle : angle
end

function atan2_candidate(y, x)
    (isnan(x) || isnan(y)) && return Double64(NaN)
    if iszero(y)
        return signbit(x) ? copysign(DF.onepi, y) : y
    end
    if iszero(x) || (isinf(y) && isfinite(x))
        return copysign(DF.halfpi, y)
    end
    a, b = abs(y), abs(x)
    theta = if isinf(a) && isinf(b)
        DF.qrtrpi
    elseif a > b
        DF.halfpi - atan(b / a)
    else
        atan(a / b)
    end
    return copysign(signbit(x) ? DF.onepi - theta : theta, y)
end

function big_reduced_pair(x)
    h = HI(x)
    p = max(384, exponent(h) + 192, DF._exact_precision(x) + 64)
    q, r = setprecision(BigFloat, p) do
        a = G.exact_input(x)
        halfpi = BigFloat(pi) / 2
        k = round(BigInt, a / halfpi)
        return Int(mod(k, 4)), Double64(a - k * halfpi)
    end
    s, c = DF.sincos_quadrant(r)
    q == 0 && return s, c
    q == 1 && return c, -s
    q == 2 && return -s, -c
    return -c, s
end

function evaluate_candidates(samples)
    quad(f) = x -> Double64(f(Float128(x)))
    interval(a, b, anchors) = (rng, wide) -> (G.biased_operand(rng, wide, a, b, anchors),)
    function run(name, candidate, baseline, oracle, sample; kwargs...)
        G.print_row(name, G.qualify(candidate, baseline, oracle, sample; samples, kwargs...))
        flush(stdout)
    end

    println("Route             error≤113 error>113   cand ns   base ns  missed conditions")
    a, b = 709.0, DF.maxhyp_fp64max
    for (f, candidate, baseline, adjacent) in (
        (sinh, sinh_shoulder, DF._sinh_quad, DF._sinh_asymptotic),
        (cosh, shoulder, DF._cosh_quad, DF._cosh_asymptotic),
    )
        run("$f, shoulder", candidate, baseline, f, interval(a, b, (a, b));
            probes = ("below overflow" => (Double64(prevfloat(b)),),),
            seams = (((Double64(a),), adjacent, 2 * G.WIDE_LIMIT),))
    end
    for f in (asin, acos, acsc, asec, acot)
        outside = f === acsc || f === asec
        a, b = outside ? (1.0, 12.0) : f === acot ? (0.01, 12.0) : (0.01, 1.0)
        draw = interval(a, b, (1.0,))
        sample(rng, wide) = isodd(G.next!(rng)) ? draw(rng, wide) : (-only(draw(rng, wide)),)
        edge = Double64(1, outside ? 0x1p-120 : -0x1p-120)
        probes = ("wide positive endpoint" => (edge,), "wide negative endpoint" => (-edge,))
        run(string(f), x -> arc_candidate(f, x), quad(f), f, sample; probes)
    end
    function binary(rng, wide)
        operand() = G.operand(rng, wide, 0.001, 8.0) * (isodd(G.next!(rng)) ? 1 : -1)
        return operand(), operand()
    end
    specials = Tuple("special quadrants $y, $x" => (Double64(y), Double64(x))
        for y in (0.0, -0.0, Inf, -Inf) for x in (0.0, -0.0, Inf, -Inf))
    run("atan, binary", atan2_candidate, atan, atan, binary; probes = specials)
    for (f, candidate) in ((sin, x -> first(big_reduced_pair(x))),
                           (cos, x -> last(big_reduced_pair(x))),
                           (tan, x -> (p = big_reduced_pair(x); p[1] / p[2])))
        probes = ("wide multiple of pi" => (Double64(Float64(3pi), 0x1p-120),),)
        run("$f, wide", candidate, quad(f), f, interval(6.28125, 100.0, (Float64(3pi), Float64(7pi / 2)));
            probes)
    end
    complex_sample(rng, wide) = (complex(G.operand(rng, wide, -5.0, -0.1), G.operand(rng, wide, 0.01, 4.0)),)
    run("complex sqrt", z -> invoke(sqrt, Tuple{Complex}, z), sqrt, sqrt, complex_sample)
end

flush_mode = "flush" in ARGS
@assert Base.set_zero_subnormals(flush_mode)
evaluate_candidates(parse(Int, first(ARGS)))
