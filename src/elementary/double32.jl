# --- Double32 through Float64 --------------------------------------------------
#
# A Double32 whose words add exactly in a Float64 is evaluated by the
# Float64 function and the result split into two words. The argument is
# exact, so the conditioning of the function does not matter; the result
# carries the Float64 rounding, 1/128 of a unit of the pair.
#
# One row per range of the high word: (low, high, either sign). A range
# leaves out every argument whose result can be a negative zero, infinite,
# NaN, or beyond floatmax(Float32); the exponential bounds keep the result
# inside the Float32 limits. Each row is qualified by
# test/tools/qualify32.jl, which reads this table, and the evidence is
# docs/reports/double32-float64.md.
const _DOUBLE32_TINY = Float32(0x1p-40)
const _DOUBLE32_FLOAT64_RANGES = (
    (:exp, ((-64.0f0, 80.0f0, false),)),
    (:exp2, ((-96.0f0, 112.0f0, false),)),
    (:exp10, ((-5.0f0, 5.0f0, false),)),
    (:expm1, ((_DOUBLE32_TINY, 20.0f0, true),)),
    (:log, ((0.125f0, 0.875f0, false), (1.125f0, 1.0f6, false))),
    (:log2, ((0.125f0, 0.875f0, false), (1.125f0, 1.0f6, false))),
    (:log10, ((0.0625f0, 1.0f6, false),)),
    (:log1p, ((_DOUBLE32_TINY, 0.0625f0, true), (0.0625f0, 50.0f0, false), (-0.5f0, -0.0625f0, false))),
    (:sin, ((Float32(0x1p-10), 4.0f0, true),)),
    (:cos, ((Float32(0x1p-10), 4.0f0, true),)),
    (:tan, ((_DOUBLE32_TINY, 4.0f0, true),)),
    (:cot, ((Float32(0x1p-10), 4.0f0, true),)),
    (:csc, ((Float32(0x1p-10), 4.0f0, true),)),
    (:sec, ((-4.0f0, 4.0f0, false),)),
    # sinpi is zero at an integer, and negative zero at a negative one.
    (:sinpi, ((_DOUBLE32_TINY, 0.999f0, true), (1.001f0, 1.999f0, true), (2.001f0, 2.999f0, true))),
    (:cospi, ((-3.0f0, 3.0f0, false),)),
    (:atan, ((_DOUBLE32_TINY, 1000.0f0, true),)),
    (:asin, ((_DOUBLE32_TINY, 0.999f0, true),)),
    (:acos, ((-0.999f0, 0.999f0, false),)),
    (:acot, ((_DOUBLE32_TINY, 20.0f0, true),)),
    (:acsc, ((1.01f0, 20.0f0, true),)),
    (:sinh, ((_DOUBLE32_TINY, 20.0f0, true),)),
    (:cosh, ((_DOUBLE32_TINY, 20.0f0, true),)),
    (:tanh, ((_DOUBLE32_TINY, 12.0f0, true),)),
    (:coth, ((Float32(0x1p-10), 12.0f0, true),)),
    (:csch, ((Float32(0x1p-10), 20.0f0, true),)),
    (:sech, ((-20.0f0, 20.0f0, false),)),
    (:asinh, ((_DOUBLE32_TINY, 1000.0f0, true),)),
    (:acosh, ((1.01f0, 1000.0f0, false),)),
    (:atanh, ((_DOUBLE32_TINY, 0.999f0, true),)),
)
const _DOUBLE32_QUALIFIED = 200_000    # arguments measured for each range

for (name, bands) in _DOUBLE32_FLOAT64_RANGES
    inside = map(((a, b, both),) -> both ? :(($a <= abs(h)) & (abs(h) <= $b)) : :(($a <= h) & (h <= $b)), bands)
    low, high = minimum(first, bands), maximum(t -> t[2], bands)
    any(last, bands) && (low = -high)
    @eval begin
        @inline _double32_range(::typeof($name), h) = $(reduce((p, q) -> :($p | $q), inside))
        _double32_measured(::typeof($name)) = ($(Float64(low)), $(Float64(high)))
        _double32_samples(::typeof($name)) = $(length(bands) * _DOUBLE32_QUALIFIED)
    end
end

# The low word of a normalized pair: at most half a unit of the high word.
@inline function _double32_low_bounded(h, l)
    binade = reinterpret(Float32, reinterpret(UInt32, h) & 0x7f800000)
    return abs(l) <= Float32(0x1p-24) * binade
end

@inline _double32_bounded(f, h, l) = _double32_range(f, h) && _double32_low_bounded(h, l)

@inline function _double32_exact(f, h, l)
    _double32_bounded(f, h, l) || return nothing
    a, b = Float64(h), Float64(l)
    x = a + b
    # With close heads, x - a is exact. A small low word can still
    # be lost even though Float64 has more significant bits.
    return x - a == b ? x : nothing
end

@inline function _double32_split(x::Float64)
    h = Float32(x)
    return unsafe_double(Float32, h, Float32(x - Float64(h)))
end

# --- between a Double32 and Float64 words ------------------------------------
#
# Three conversions, each for one situation. They are not interchangeable.

# `_pair32` (arith/operators.jl): an exactly known Float64 value to its
# nearest Double32 pair, both words rounded exactly. For a value that is the
# mathematical result. It is defined there because `inv` is called while
# the package loads.

# A Double32 with a finite nonzero head to the Double64 of the same value:
# the words `Double64(x)` returns, without its selects for zero and
# non-finite words. Wrong for a negative zero, where the two-sum gives +0.0.
@inline _double32_widen(x::Double32) =
    unsafe_double(Float64, two_hilo_sum_(Float64(HI(x)), Float64(LO(x)))...)

# A Double64 function result to a Double32, by two conversions and no test.
# Valid for a finite result within the Float32 range that is not a negative
# zero; subnormal words are fine. It differs from `Double32(::Double64)`
# only when the remainder after the high word rounds, in Float64, exactly
# onto a Float32 midpoint: then the last bit of the low word can go to the
# other neighbour. A result with a full-length low word does that about
# once in 2^29 calls. The final `+ 0.0f0` turns a `-0.0f0` low word into the
# `+0.0f0` the exact narrowing stores.
@inline function _double32_narrow_plain(y::Double64)
    h, l = HILO(y)
    r = Float32(h)
    a = (h - Float64(r)) + l
    lo = Float32(a)
    s = r + lo
    return unsafe_double(Float32, s, (lo - (s - r)) + 0.0f0)
end

# The arguments, by high word, whose result may take the plain narrowing. A
# range must leave out every argument whose result can be a negative zero,
# infinite, NaN, or beyond `floatmax(Float32)`. Each range here was measured
# against the exact narrowing (docs/newfixes.md, entries 23 to 33). A
# function without a method keeps the exact narrowing.
@inline _double32_plain_range(f, h) = false
@inline _double32_plain_range(::Union{typeof(log10),typeof(log),typeof(log2)}, h) =
    (zero(h) < h) & (h < Inf32)
@inline _double32_plain_range(::typeof(exp), h) = (-150.0f0 <= h) & (h <= 88.5f0)
@inline _double32_plain_range(::typeof(cos), h) = abs(h) <= 4.0f0
@inline _double32_plain_range(::Union{typeof(sin),typeof(tan)}, h) =
    (zero(h) < abs(h)) & (abs(h) <= 4.0f0)
@inline _double32_plain_range(::typeof(asinh), h) = (zero(h) < abs(h)) & (abs(h) < Inf32)

# `f` evaluated in Double64 for a Double32 argument. The admission to the
# plain narrowing is on the argument: every form that tested the result,
# after the kernel, lost the gain.
@inline function _double32_widened(f::F, x::Double32) where {F}
    h = HI(x)
    _ordinary_bits(h) || return Double32(f(Double64(x)))      # zero, infinity, NaN
    y = f(_double32_widen(x))
    return _double32_plain_range(f, h) ? _double32_narrow_plain(y) : Double32(y)
end

struct _Double32Scalar{F}
    operation::F
end

@inline function (k::_Double32Scalar)(x::Double32)
    y = _double32_exact(k.operation, HILO(x)...)::Float64
    return _double32_split(k.operation(y))
end

@inline function _double32_fallback(f, x)
    h, l = HILO(x)
    # Narrowing through Double64 can lose the sign of an exact zero.
    if any(g -> f === g, (expm1, log1p, atan, tan, sinh, tanh)) && (iszero(h) & iszero(l))
        return x
    end
    return _double32_widened(f, x)
end

# The route outside the Float64 range, as `Base.$name` reaches it. For `log`
# and `log2` it is out of line: inlined, it moved the code of the route
# inside the range, and `log2` on 1.125 to 8 took 6.60 ns in place of 6.43.
# For the other functions the inlined form is the faster one outside the
# range (`log1p` 35.7 ns against 39.1) and no slower inside it.
@inline _double32_fallback_cold(f::F, x) where {F} = _double32_fallback(f, x)
@noinline _double32_fallback_cold(f::Union{typeof(log),typeof(log2)}, x) = _double32_fallback(f, x)

# The record of the Float64 route: its range, and the qualification of it.
@inline _double32_float64_route(f) =
    Route("exact input in Float64", x -> _double32_exact(f, HILO(x)...) !== nothing, _Double32Scalar(f),
        _double32_measured(f), _double32_measured(f), sampled, forward, _ELEMENTARY_FORWARD_LIMIT, false,
        "Normalized finite argument", "docs/reports/double32-float64.md"; samples = _double32_samples(f))

@inline function _double32_scalar_routes(f, fallback, fallback_name = "Double64 evaluation and narrowing")
    return (
        _double32_float64_route(f),
        _host_elementary_route(fallback_name, Returns(true), fallback,
            (-Inf, Inf), (-64.0, 64.0)),
    )
end

for name in _DOUBLE32_WIDENED
    @eval begin
        @inline routes(::typeof($name), ::Type{Double32}) =
            _double32_scalar_routes($name, x -> _double32_fallback($name, x))

        # Reuse the combined Float64 argument when the first route admits it.
        @inline function Base.$name(x::Double32)
            y = _double32_exact($name, HILO(x)...)
            return y === nothing ? _double32_fallback_cold($name, x) : _double32_split($name(y))
        end
    end
end

function _double32_exp_fallback(x::Double32)
    h, l = HILO(x)
    # Above -87 the result is normal in Float32. Preserve the promoted
    # method except in the low band, where rounding must target Float32.
    if h <= -87.0f0
        input = (h, l)
        y1, y2, y3 = _mf_mul3(input, _log2_e3(Float32))
        if y1 <= _exp2_min(Float32)
            p = _exp2_clamped((y1, y2), y3, exp, input)
            return unsafe_double(Float32, p[1], p[2])
        end
    end
    return _double32_widened(exp, x)
end

@inline routes(::typeof(exp), ::Type{Double32}) =
    _double32_scalar_routes(exp, _double32_exp_fallback, "Float32 range limit or Double64 widening")
@inline routes(::typeof(exp2), ::Type{Double32}) =
    _double32_scalar_routes(exp2, _exp2_host, "Float32 exponential kernel")

@inline function Base.exp(x::Double32)
    y = _double32_exact(exp, HILO(x)...)
    return y === nothing ? _double32_exp_fallback(x) : _double32_split(exp(y))
end

@inline function Base.exp2(x::Double32)
    y = _double32_exact(exp2, HILO(x)...)
    return y === nothing ? _exp2_host(x) : _double32_split(exp2(y))
end

# The Float64 route ahead of a chain that another file declares for every
# DoubleFloat: the function, and the rest of its chain for Double32.
const _DOUBLE32_AHEAD = (
    (:asin, :(_arc_routes(asin, Double32))),
    (:acos, :(_arc_routes(acos, Double32))),
    (:acsc, :(_arc_routes(acsc, Double32))),
    (:acot, :(_arc_routes(acot, Double32))),
    (:atanh, :(_atanh32_routes())),
    (:sinpi, :(_trigpi_routes(_sinpi_reduced))),
    (:cospi, :(_trigpi_routes(_cospi_reduced))),
    (:exp10, :(_exp10_32_routes())),
)

@inline _exp10_32_routes() = (
    _host_elementary_route("Float32 exponential kernel", Returns(true), _exp10_host, (-Inf, Inf), (-64.0, 64.0)),
)

for (name, rest) in _DOUBLE32_AHEAD
    @eval begin
        @inline routes(::typeof($name), ::Type{Double32}) = (_double32_float64_route($name), $rest...)

        @inline function Base.$name(x::Double32)
            y = _double32_exact($name, HILO(x)...)
            return y === nothing ? evaluate($rest, x) : _double32_split($name(y))
        end
    end
end
