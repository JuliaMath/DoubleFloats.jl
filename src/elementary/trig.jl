const twopi = unsafe_double(Float64, 6.283185307179586, 2.4492935982947064e-16)
const onepi = unsafe_double(Float64, 3.141592653589793, 1.2246467991473532e-16)
const halfpi = unsafe_double(Float64, 1.5707963267948966, 6.123233995736766e-17)
const qrtrpi = unsafe_double(Float64, 0.7853981633974483, 3.061616997868383e-17)
const sixteenthpi = unsafe_double(Float64, 0.19634954084936207, 7.654042494670958e-18)
const _trig_taylor_cutoff = 0.09817477042468103
const thirtysecondpi = unsafe_double(Float64, _trig_taylor_cutoff, 3.827021247335479e-18)
const threesixteenthpi = unsafe_double(Float64, 0.5890486225480862, 2.296212748401287e-17)

atanxy(x::T, y::T) where {T<:Real} = atan(y, x)

#=
     sin(a) from the Taylor series.
     Assumes |a| <= pi/32.
=#
# sin(a) = a*S(a^2), S(y) = 1 - y/3! + y^2/5! - ...
# cos(a) = C(a^2),   C(y) = 1 - y/2! + y^2/4! - ...
const sinS = (unsafe_double(Float64, 1.0, 0.0), ntuple(k -> (iseven(k) ? inv_fact[2k + 1] : -inv_fact[2k + 1]), 8)...)
const cosC = (unsafe_double(Float64, 1.0, 0.0), ntuple(k -> (iseven(k) ? inv_fact[2k] : -inv_fact[2k]), 9)...)
const sinS_h = map(x -> HI(x), sinS);
const sinS_l = map(x -> LO(x), sinS)
const cosC_h = map(x -> HI(x), cosC);
const cosC_l = map(x -> LO(x), cosC)

# The Horner recurrences multiply by the *Float64* hi word of y = a^2 only;
# the lo words enter once each, to first order:
#   y's lo through the derivatives S'(yh), C'(yh) (Float64 accuracy suffices)
#   a's lo through sin(ah + al) = sin(ah) + cos(ah)*al + O(al^2), etc.
@inline _sincos_taylor_core(ah::Float64, al::Float64) = _sincos_taylor_core(ah, al, two_hilo_sum, two_prod)

@inline function _sincos_taylor_core(ah::Float64, al::Float64, sum::S, prod::P) where {S,P}
    yh = ah * ah
    yl = fma(ah, ah, -yh)
    Sh = sinS_h[9]
    Sl = sinS_l[9]
    for k in 8:-1:1
        Sh, Sl = _horner_step(sinS_h[k], sinS_l[k], yh, Sh, Sl)
    end
    Ch = cosC_h[10]
    Cl = cosC_l[10]
    for k in 9:-1:1
        Ch, Cl = _horner_step(cosC_h[k], cosC_l[k], yh, Ch, Cl)
    end
    Sp = -0.16666666666666666 + yh*(0.016666666666666666 + yh*(-0.0005952380952380953 + yh*1.1022927689594356e-5))
    Cp = -0.5 + yh*(0.08333333333333333 + yh*(-0.004166666666666667 + yh*9.920634920634921e-5))
    Sh, Sl = sum(Sh, Sp * yl + Sl)
    Ch, Cl = sum(Ch, Cp * yl + Cl)
    sh, sl = prod(Sh, ah)                        # sin(ah) = ah*S
    sl = fma(Sl, ah, sl)
    sh, sl = sum(sh, sl)
    # cross corrections for a's lo word use the already-computed hi words,
    # which carry cos(ah) and sin(ah) to well past Float64 accuracy
    s1, e1 = sum(sh, Ch * al)
    c1, e2 = sum(Ch, -sh * al)
    return unsafe_double(Float64, sum(s1, sl + e1)...), unsafe_double(Float64, sum(c1, Cl + e2)...)
end

function sin_taylor(a::Double64)
    iszero(a) && return a
    return _sincos_taylor_core(HI(a), LO(a))[1]
end

function cos_taylor(a::Double64)
    iszero(a) && return one(Double64)
    return _sincos_taylor_core(HI(a), LO(a))[2]
end

function sincos_taylor(a::Double64)
    iszero(a) && return a, one(Double64)
    return _sincos_taylor_core(HI(a), LO(a))
end

function index_npio32(x::DoubleFloat{T}) where {T<:IEEEFloat}
    x < npio32[1] && return 1
    x >= npio32[end] && return length(npio32)
    result = 1
    while x >= npio32[result]
        result += 1
    end
    return max(1, result-1)
end

#=
   sin(a+b) = sin(a)*cos(b) + cos(a)*sin(b)
   cos(a+b) = cos(a)*cos(b) - sin(a)*sin(b)
=#

@inline function sin_circle(x::DoubleFloat{T}) where {T<:IEEEFloat}
    idx = index_npio32(x)
    pipart = npio32[idx]
    rest = x - pipart
    sin_part = sin_npio32[idx]
    cos_part = cos_npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    result1 = sin_part * cos_rest
    result2 = cos_part * sin_rest
    result = result1 + result2
    return result
end

@inline function cos_circle(x::DoubleFloat{T}) where {T<:IEEEFloat}
    idx = index_npio32(x)
    pipart = npio32[idx]
    rest = x - pipart
    sin_part = sin_npio32[idx]
    cos_part = cos_npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    result1 = cos_part * cos_rest
    result2 = sin_part * sin_rest
    result = result1 - result2
    return result
end

@inline function sincos_circle(x::DoubleFloat{T}) where {T<:IEEEFloat}
    idx = index_npio32(x)
    pipart = npio32[idx]
    rest = x - pipart
    sin_part = sin_npio32[idx]
    cos_part = cos_npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    s = sin_part * cos_rest + cos_part * sin_rest
    c = cos_part * cos_rest - sin_part * sin_rest
    return s, c
end

# The table entries and the Taylor values are finite and at most one in
# magnitude, so the guards of the scalar operators cannot fail here, and the
# bare kernels of arith/batchops.jl return the same words.
@inline function sincos_circle(x::Double64)
    idx = index_npio32(x)
    rest = x - npio32[idx]
    sin_part = sin_npio32[idx]
    cos_part = cos_npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    s = _batch_add(_batch_mul(sin_part, cos_rest), _batch_mul(cos_part, sin_rest))
    c = _batch_sub(_batch_mul(cos_part, cos_rest), _batch_mul(sin_part, sin_rest))
    return s, c
end

@inline function tan_circle(x::DoubleFloat{T}) where {T<:IEEEFloat}
    idx = index_npio32(x)
    pipart = npio32[idx]
    rest = x - pipart
    sin_part = sin_npio32[idx]
    cos_part = cos_npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    sin_result1 = sin_part * cos_rest
    sin_result2 = cos_part * sin_rest
    sin_result = sin_result1 + sin_result2
    cos_result1 = cos_part * cos_rest
    cos_result2 = sin_part * sin_rest
    cos_result = cos_result1 - cos_result2
    return sin_result / cos_result
end

@inline function sin_kernel(x::DoubleFloat{T}) where {T<:IEEEFloat}
    signbit(x) && return -sin(abs(x))
    iszero(x) && return zero(typeof(x))
    !isfinite(x) && return _special_value(typeof(x), NaN)
    if x >= twopi
        x = mod2pi(x)
    end
    if x >= onepi
        z = -sin_circle(x_minus_onepi(x))
    elseif T === Float64 && x >= onepi - thirtysecondpi
        # Near π, retain the third component of π during reduction.  The
        # circle reconstruction otherwise subtracts nearly equal terms.
        z = -sin_taylor(x_minus_onepi(x))
    elseif x >= halfpi
        z = cos_circle(x_minus_halfpi(x))
    elseif x <= thirtysecondpi
        z = sin_taylor(x)
    else
        z = sin_circle(x)
    end
    return z
end

@inline function cos_kernel(x::DoubleFloat{T}) where {T<:IEEEFloat}
    signbit(x) && return cos(abs(x))
    iszero(x) && return one(typeof(x))
    !isfinite(x) && return _special_value(typeof(x), NaN)
    if x >= twopi
        x = mod2pi(x)
    end
    if x >= onepi
        z = -cos_circle(x_minus_onepi(x))
    elseif T === Float64 && halfpi - thirtysecondpi <= x <= halfpi + thirtysecondpi
        # cos(π/2 + r) = -sin(r); use the triple-double π/2 reduction on
        # both sides of the root to avoid cancellation in cos_circle.
        # NB: the window must be bounded above; sin_taylor is only accurate
        # for |r| <= π/32, and everything in (π/2 + π/32, π) belongs to the
        # sin_circle branch below
        z = -sin_taylor(x_minus_halfpi(x))
    elseif x >= halfpi
        z = -sin_circle(x_minus_halfpi(x))
    elseif x <= thirtysecondpi
        z = cos_taylor(x)
    else
        z = cos_circle(x)
    end
    return z
end

@inline _trig_quadrant_value(h) = h * 0.6366197723675814 + 0.5

# sin and cos of w for |w| <= π/4 + eps
@inline function sincos_quadrant(w::DoubleFloat{T}) where {T<:IEEEFloat}
    if abs(HI(w)) <= _trig_taylor_cutoff         # π/32: direct Taylor pair
        return sincos_taylor(w)
    elseif signbit(HI(w))
        s, c = sincos_circle(-w)
        return -s, c
    end
    return sincos_circle(w)
end

# sin and cos together; assumes 0 <= x < 6.28125.
# One reduction by the *nearest* multiple of π/2, carried as a
# triple-double, keeps full relative accuracy near every root of sin and
# cos.  (Folding twice -- x-π then -π/2 -- would round the intermediate
# to two words and destroy the small remainder.)
@inline function sincos_kernel(x::DoubleFloat{T}) where {T<:IEEEFloat}
    !isfinite(x) && return _special_value(typeof(x), NaN), _special_value(typeof(x), NaN)
    q = unsafe_trunc(Int, _trig_quadrant_value(HI(x)))   # round(x/(π/2))
    if q == 0
        return sincos_quadrant(x)
    elseif q == 1
        s, c = sincos_quadrant(x_minus_halfpi(x))
        return c, -s
    elseif q == 2
        s, c = sincos_quadrant(x_minus_onepi(x))
        return -s, -c
    elseif q == 3
        s, c = sincos_quadrant(x_minus_threehalfpi(x))
        return -c, s
    end
    s, c = sincos_quadrant(x_minus_twopi(x))
    return s, c
end

# One of sin or cos of w for |w| <= π/4 + eps. The Taylor pair is the
# same; the circle reconstruction forms only the requested combination, with
# the same operations as `sincos_circle`, so the value is bit-identical to
# the corresponding element of `sincos_quadrant`.
@inline function _circle_part(w::DoubleFloat{T}, ::Val{wantsine}) where {T<:IEEEFloat,wantsine}
    idx = index_npio32(w)
    rest = w - npio32[idx]
    sin_rest, cos_rest = sincos_taylor(rest)
    return wantsine ? sin_npio32[idx] * cos_rest + cos_npio32[idx] * sin_rest :
                      cos_npio32[idx] * cos_rest - sin_npio32[idx] * sin_rest
end

@inline function _quadrant_part(w::DoubleFloat{T}, v::Val{wantsine}) where {T<:IEEEFloat,wantsine}
    if abs(HI(w)) <= _trig_taylor_cutoff
        return sincos_taylor(w)[wantsine ? 1 : 2]
    elseif signbit(HI(w))
        z = _circle_part(-w, v)
        return wantsine ? -z : z
    end
    return _circle_part(w, v)
end

# sin (wantsine) or cos of x for 0 <= x < 6.28125, as `sincos_kernel`
# computes it but without the other function's circle reconstruction.
@inline function _sincos_part(x::DoubleFloat{T}, v::Val{wantsine}) where {T<:IEEEFloat,wantsine}
    !isfinite(x) && return _special_value(typeof(x), NaN)
    q = unsafe_trunc(Int, _trig_quadrant_value(HI(x)))
    if q == 0
        return _quadrant_part(x, v)
    elseif q == 1
        return wantsine ? _quadrant_part(x_minus_halfpi(x), Val(false)) : -_quadrant_part(x_minus_halfpi(x), Val(true))
    elseif q == 2
        return -_quadrant_part(x_minus_onepi(x), v)
    elseif q == 3
        return wantsine ? -_quadrant_part(x_minus_threehalfpi(x), Val(false)) : _quadrant_part(x_minus_threehalfpi(x), Val(true))
    end
    return _quadrant_part(x_minus_twopi(x), v)
end

function Base.cos(x::DoubleFloat{T}) where {T<:IEEEFloat}
    isnan(x) && return x
    _trig_domain(x, "cos(x) is defined only for finite x")
    return _inside_circle(x) ? cos_kernel(x) : DoubleFloat{T}(cos(Float128(x)))
end

function Base.sin(x::DoubleFloat{T}) where {T<:IEEEFloat}
    isnan(x) && return x
    _trig_domain(x, "sin(x) is defined only for finite x")
    return _inside_circle(x) ? sin_kernel(x) : DoubleFloat{T}(sin(Float128(x)))
end

for (op, symbol) in ((sin, :mpfr_sin), (cos, :mpfr_cos), (tan, :mpfr_tan))
    @eval @noinline function _trig_mpfr(::typeof($op), x::Double64)
        h, l = HILO(x)
        # Include every bit of a widely separated input pair.
        p = iszero(l) ? 256 : max(256, exponent(abs(h)) - exponent(abs(l)) + 64)
        a = BigFloat(h, RoundNearest; precision = p)
        b = BigFloat(l, RoundNearest; precision = p)
        value = BigFloat(; precision = p)
        rnd = Base.MPFR.MPFRRoundNearest
        _exp_mpfr_add!(value, a, b, rnd)
        ccall(
            ($(QuoteNode(symbol)), Base.MPFR.libmpfr),
            Cint,
            (Ref{BigFloat}, Ref{BigFloat}, Base.MPFR.MPFRRoundingMode),
            value,
            value,
            rnd,
        )
        hi = Float64(value)
        isfinite(hi) || return Double64(hi)
        _exp_mpfr_add!(value, value, BigFloat(-hi, RoundNearest; precision = p), rnd)
        return unsafe_double(Float64, hi, Float64(value))
    end
end

@inline function _trig_wide(op, x::Double64)
    h, l = HILO(x)
    hi = Float128(h)
    lo = Float128(l)
    q = hi + lo
    # For a normalized input the subtraction is exact by Sterbenz.
    return q - hi == lo ? Double64(op(q)) : _trig_mpfr(op, x)
end

const _TRIG_CIRCULAR_LIMIT = 6.28125
const _TRIG_ROOT_LIMIT = 0x1p-45
@inline _inside_circle(x) = abs(HI(x)) < _TRIG_CIRCULAR_LIMIT
@inline _trig_taylor_admits(x) = abs(HI(x)) <= _trig_taylor_cutoff
@inline _tan_local_admits(x) = abs(HI(x)) <= 0.5
@inline _tan_circular_admits(s, c) = abs(HI(c)) >= 0.1 && abs(HI(s)) >= _TRIG_ROOT_LIMIT

@inline _cos_taylor_positive(x) = cos_taylor(abs(x))
# The error in the stored multiple of π/2 becomes significant relative
# to a tiny remainder. Reevaluate that component from the original pair.
@inline _trig_root(op, y, x) = abs(HI(y)) < _TRIG_ROOT_LIMIT ? _trig_wide(op, x) : y

@inline function _cos_circular(x)
    ax = abs(x)
    return _trig_root(cos, _sincos_part(ax, Val(false)), ax)
end

@inline function _sin_circular(x)
    ax = abs(x)
    s = _trig_root(sin, _sincos_part(ax, Val(true)), ax)
    return signbit(x) ? -s : s
end

@inline function _sincos_circular(x)
    ax = abs(x)
    s, c = sincos_kernel(ax)
    abs(HI(x)) > _trig_taylor_cutoff && (s = _trig_root(sin, s, ax))
    c = _trig_root(cos, c, ax)
    return (signbit(x) ? -s : s), c
end

@inline function _trig_domain(x, message)
    isinf(x) && throw(DomainError(x, message))
    return nothing
end

struct _TrigWide{F}
    operation::F
end

@inline function (k::_TrigWide)(x::Double64)
    isnan(x) && return x
    _trig_domain(x, k.operation === sin ? "sin(x) is defined only for finite x" : "cos(x) is defined only for finite x")
    return _trig_wide(k.operation, x)
end

@inline function _sincos_wide(x)
    isnan(x) && return x, x
    _trig_domain(x, "sincos(x) is defined only for finite x")
    return sin(x), cos(x)
end

@inline function _tan_wide_checked(x)
    isnan(x) && return x
    _trig_domain(x, "tan(x) is defined only for finite x")
    return _trig_wide(tan, x)
end

@inline function _tan_circle_admits(x)
    _inside_circle(x) || return false
    return _tan_circular_admits(sincos_kernel(abs(x))...)
end

@inline function _tan_circular_ratio(x, s, c)
    t = s / c
    return signbit(x) ? -t : t
end

# The route admits the quotient only for |c| >= 0.1 and |s| above the root
# limit, so it is an ordinary number and needs no guard.
@inline _tan_circular_ratio(x::Double64, s, c) =
    (t = _batch_div(s, c); signbit(x) ? -t : t)

@inline _tan_circular(x) = _tan_circular_ratio(x, sincos_kernel(abs(x))...)
@inline _cot_pole_admits(x) = isfinite(x) && _cot_pole_admits(x, tan(x))

@inline function _cot_pole_admits(x, t)
    cutoff = eps(one(x))
    # The coarse modulus alone can report a pole for a large argument.
    return abs(t) <= cutoff && abs(mod1pi(x)) <= cutoff
end
@inline _cot_pole(x::T) where {T} = T(Inf)
@inline function _cot_reciprocal(x)
    isnan(x) && return x
    _trig_domain(x, "cot(x) is defined only for finite x")
    return inv(tan(x))
end

@inline function _host_elementary_route(name, admits, kernel, valid, measured;
        precondition = "Normalized finite argument")
    return Route(name, admits, kernel, valid, measured, sampled, forward, _ELEMENTARY_FORWARD_LIMIT, false,
        precondition, "planning/checkpoint.md")
end

@inline function _sincos_routes(taylor, circular, wide)
    return (
        _host_elementary_route("Taylor kernel", _trig_taylor_admits, taylor,
            (-_trig_taylor_cutoff, _trig_taylor_cutoff), (-_trig_taylor_cutoff, _trig_taylor_cutoff)),
        _host_elementary_route("circle reduction", _inside_circle, circular,
            (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT), (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
        _host_elementary_route("Float128 or MPFR argument reduction", Returns(true), wide, (-Inf, Inf), (-64.0, 64.0)),
    )
end

@inline routes(::typeof(sin), ::Type{Double64}) = _sincos_routes(sin_taylor, _sin_circular, _TrigWide(sin))
@inline routes(::typeof(cos), ::Type{Double64}) = _sincos_routes(_cos_taylor_positive, _cos_circular, _TrigWide(cos))
@inline routes(::typeof(sincos), ::Type{Double64}) = (
    _host_elementary_route("circle reduction", _inside_circle, _sincos_circular,
        (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT), (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    _host_elementary_route("separate sine and cosine", Returns(true), _sincos_wide, (-Inf, Inf), (-64.0, 64.0)),
)
@inline routes(::typeof(tan), ::Type{Double64}) = (
    _host_elementary_route("local tangent kernel", _tan_local_admits, _tan_local, (-0.5, 0.5), (-0.5, 0.5)),
    _host_elementary_route("sine over cosine", _tan_circle_admits, _tan_circular,
        (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT), (-_TRIG_CIRCULAR_LIMIT, _TRIG_CIRCULAR_LIMIT)),
    _host_elementary_route("Float128 or MPFR tangent", Returns(true), _tan_wide_checked, (-Inf, Inf), (-64.0, 64.0)),
)
@inline routes(::typeof(cot), ::Type{Double64}) = (
    Route("pole convention", _cot_pole_admits, _cot_pole, (-Inf, Inf), (0.0, 0.0),
        exact, forward, 0.0, false, "Existing cotangent pole convention", "planning/checkpoint.md"),
    _host_elementary_route("reciprocal of tangent", Returns(true), _cot_reciprocal, (-Inf, Inf), (-64.0, 64.0)),
)

Base.sin(x::Double64) = evaluate(routes(sin, Double64), x)
Base.cos(x::Double64) = evaluate(routes(cos, Double64), x)
Base.sincos(x::Double64) = evaluate(routes(sincos, Double64), x)
Base.sincos(x::DoubleFloat) = _sincos_wide(x)

# Reuse the circular pair produced during admission.
function Base.tan(x::Double64)
    _tan_local_admits(x) && return _tan_local(x)
    if _inside_circle(x)
        s, c = sincos_kernel(abs(x))
        _tan_circular_admits(s, c) && return _tan_circular_ratio(x, s, c)
    end
    return _tan_wide_checked(x)
end

# Reuse the tangent when the pole test needs it.
function Base.cot(x::Double64)
    isnan(x) && return x
    _trig_domain(x, "cot(x) is defined only for finite x")
    t = tan(x)
    return _cot_pole_admits(x, t) ? _cot_pole(x) : inv(t)
end

function Base.cot(x::DoubleFloat{T}) where {T<:IEEEFloat}
    isnan(x) && return x
    isinf(x) && throw(DomainError(x, "cot(x) is defined only for finite x"))
    abs(mod1pi(x)) <= eps(one(DoubleFloat{T})) && return DoubleFloat{T}(Inf)
    return inv(tan(x))
end

function Base.cis(x::DoubleFloat{T}) where {T<:IEEEFloat}
    isnan(x) && return x
    isinf(x) && throw(DomainError(x, "cis(x) is defined only for finite x"))
    return cos(x) + im*sin(x)
end

# The small-angle bands reach the Taylor pair directly. Cosine stays
# above 0.99. The positive cotangent band is far from the mod1pi cutoff.
@inline _batch_trig_range(x) = _batch_bounded(x, 0.005, 0.09)
@inline _batch_signed_trig_range(x) = _batch_trig_range(x) | _batch_bounded(x, -0.09, -0.005)
@inline _batch_sincos(x) = _sincos_taylor_core(HILO(x)..., two_hilo_sum_, two_prod_)
@inline _batch_sin(x) = first(_batch_sincos(x))
@inline _batch_cos(x) = last(_batch_sincos(x))
@inline _batch_cos_signed(x) = _batch_cos(_batch_abs(x))

@inline function _batch_sincos_signed(x)
    s, c = _batch_sincos(_batch_abs(x))
    return ifelse(signbit(x), _batch_neg(s), s), c
end

@inline function _batch_cis(x)
    s = _batch_sin(x)
    c = _batch_cos_signed(x)
    return ComplexDF64(_batch_add(c, zero(Double64)), s)
end

@inline _batch_tan(x) = _tan_local(x)

@inline _batch_cot(x) = _batch_inv(_batch_tan(x))

for (scalar, kernel, result) in (
    (sin, _batch_sin, Double64),
    (cos, _batch_cos_signed, Double64),
    (tan, _batch_tan, Double64),
    (cot, _batch_cot, Double64),
    (sincos, _batch_sincos_signed, Tuple{Double64,Double64}),
    (cis, _batch_cis, ComplexDF64),
)
    @eval routes(::typeof($scalar), ::Type{Double64}, ::_BatchCall{$result,Nothing}) = _batch_trig_kernel($scalar, $kernel)
end

_batch_trig_kernel(f, kernel) = _BatchKernel(_batch_signed_trig_range, kernel)
_batch_trig_kernel(::typeof(cot), kernel) = _BatchKernel(_batch_trig_range, kernel)

@inline function _batch_circle_range(x)
    h = abs(HI(x))
    guard = 2 * _TRIG_ROOT_LIMIT
    return _batch_abs_bounded(x, 0.005, prevfloat(_TRIG_CIRCULAR_LIMIT)) &
           (abs(h - _trig_halfpi[1]) > guard) & (abs(h - _trig_pi[1]) > guard) &
           (abs(h - _trig_threehalfpi[1]) > guard)
end

@inline function _batch_circle_tan_range(x)
    h = abs(HI(x))
    # A distance of 0.11 from either pole leaves ample margin over the
    # scalar cosine-head cutoff, including the low limb and rounding.
    return _batch_circle_range(x) & (h > 0.5) & (abs(h - _trig_halfpi[1]) > 0.11) &
           (abs(h - _trig_threehalfpi[1]) > 0.11) & (abs(h - _trig_pi[1]) > 0x1p-44)
end

@inline function _batch_trig_quadrant(a)
    q = unsafe_trunc(Int32, _trig_quadrant_value(HI(a)))
    c = ifelse(q == 1, _trig_halfpi, ifelse(q == 2, _trig_pi, ifelse(q == 3, _trig_threehalfpi, _trig_twopi)))
    w = _trig_subtract(HI(a), LO(a), c, two_diff_, two_sum_)
    return q, ifelse(q == 0, a, w)
end

@inline function _batch_trig_sector(a)
    # The reduced angle lies in [0, π/4] up to rounding of the quadrant
    # selector. The head estimate can differ from the scalar table search
    # by one at an anchor. Resolve that ambiguity with both limbs.
    i = clamp(unsafe_trunc(Int32, HI(a) * 10.185916357881302), Int32(0), Int32(8)) + Int32(1)
    @inbounds return ifelse(
        _batch_positive_less(a, npio32[i]),
        max(Int32(1), i - Int32(1)),
        ifelse(_batch_positive_less(a, npio32[i + Int32(1)]), i, i + Int32(1)),
    )
end

@inline function _batch_circle_pair(x, signed_direct::Bool)
    ax = _batch_abs(x)
    q, w = _batch_trig_quadrant(ax)
    # The unpaired scalar sin uses the original signed input only for
    # the direct Taylor route at the origin.
    signed = signed_direct & (HI(ax) <= _trig_taylor_cutoff) & signbit(x)
    w = ifelse(signed, x, w)
    direct = abs(HI(w)) <= _trig_taylor_cutoff
    a = _batch_abs(w)
    i = _batch_trig_sector(a)
    @inbounds r = ifelse(direct, w, _batch_sub(a, npio32[i]))
    s, c = _batch_sincos(r)
    z = iszero(HI(r))
    s = ifelse(z, r, s)
    c = ifelse(z, one(Double64), c)
    @inbounds u, v = sin_npio32[i], cos_npio32[i]
    ts = _batch_add(_batch_mul(u, c), _batch_mul(v, s))
    tc = _batch_sub(_batch_mul(v, c), _batch_mul(u, s))
    s = ifelse(direct, s, ifelse(signbit(w), _batch_neg(ts), ts))
    c = ifelse(direct, c, tc)

    sine, cosine = ifelse(isodd(q), c, s), ifelse(isodd(q), s, c)
    flip_sine = ((q == 2) | (q == 3)) ⊻ (signbit(x) & !signed)
    flip_cosine = (q == 1) | (q == 2)
    return ifelse(flip_sine, _batch_neg(sine), sine), ifelse(flip_cosine, _batch_neg(cosine), cosine)
end

@inline _batch_circle_sincos(x) = _batch_circle_pair(x, false)
@inline _batch_circle_sin(x) = first(_batch_circle_pair(x, true))
@inline _batch_circle_cos(x) = last(_batch_circle_pair(_batch_abs(x), false))
@inline function _batch_circle_tan(x)
    s, c = _batch_circle_pair(_batch_abs(x), false)
    t = _batch_div(s, c)
    return ifelse(signbit(x), _batch_neg(t), t)
end

_batch_trig_kernel(::typeof(sincos), kernel) = _BatchAlternatives(
    _BatchKernel(_batch_signed_trig_range, kernel),
    _BatchKernel(_batch_circle_range, _batch_circle_sincos),
)

for (f, p, k) in ((sin, _batch_circle_range, _batch_circle_sin), (cos, _batch_circle_range, _batch_circle_cos))
    @eval _batch_trig_kernel(::typeof($f), narrow) = _BatchAlternatives(
        _BatchRepair(_BatchKernel(_batch_signed_trig_range, narrow), Double64(0.03125)),
        _BatchRepair(_BatchKernel($p, $k), Double64(0.5)),
    )
end

@inline _batch_local_tan_range(x) = _batch_abs_bounded(x, 0.005, 0.5)
_batch_trig_kernel(::typeof(tan), kernel) = _BatchAlternatives(
    _BatchRepair(_BatchKernel(_batch_local_tan_range, kernel), Double64(0.25)),
    _BatchRepair(_BatchKernel(_batch_circle_tan_range, _batch_circle_tan), Double64(1.0)),
)

# Outside the direct Taylor branch the scalar sine and cosine share the
# same circular reduction, including reflection of negative angles.
@inline _batch_circle_cis_range(x) = _batch_circle_range(x) & (abs(HI(x)) > _trig_taylor_cutoff)

@inline function _batch_circle_cis(x)
    s, c = _batch_circle_pair(x, false)
    return ComplexDF64(_batch_add(c, zero(Double64)), s)
end

_batch_trig_kernel(::typeof(cis), kernel) = _BatchAlternatives(
    _BatchKernel(_batch_signed_trig_range, kernel),
    _BatchRepair(_BatchKernel(_batch_circle_cis_range, _batch_circle_cis), Double64(0.5)),
)

# `csc` and `sec` are Base's functions. Until 2.0 the package had functions
# of its own with these names, which a caller's `csc(x)` did not reach.
Base.csc(x::DoubleFloat{T}) where {T<:IEEEFloat} = inv(sin(x))
Base.sec(x::DoubleFloat{T}) where {T<:IEEEFloat} = inv(cos(x))
