# Bound the head and its correction before narrowing the result. The
# exponential bounds also keep the result away from the Float32 limits.
@inline _double32_range(::typeof(exp), h) = -64.0f0 <= h <= 80.0f0
@inline _double32_range(::typeof(exp2), h) = -96.0f0 <= h <= 112.0f0
@inline _double32_range(::Union{typeof(log),typeof(log2)}, h) = (0.125f0 <= h <= 0.875f0) | (1.125f0 <= h <= 8.0f0)
@inline _double32_range(::Union{typeof(tan),typeof(expm1)}, h) = Float32(0x1p-40) <= abs(h) <= 0.5f0
@inline _double32_range(::typeof(log1p), h) = Float32(0x1p-40) <= abs(h) <= 0.0625f0
@inline _double32_range(::Union{typeof(atan),typeof(sinh),typeof(cosh),typeof(tanh)}, h) =
    Float32(0x1p-40) <= abs(h) <= 1.0f0
@inline _double32_range(::Union{typeof(sin),typeof(cos)}, h) = Float32(0x1p-10) <= abs(h) <= 4.0f0
@inline _double32_range(::typeof(log10), h) = 0.0625f0 <= h <= 32.0f0

@inline function _double32_bounded(f, h, l)
    binade = reinterpret(Float32, reinterpret(UInt32, h) & 0x7f800000)
    return _double32_range(f, h) && abs(l) <= Float32(0x1p-24) * binade
end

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

@inline function _double32_scalar_routes(f, fallback, fallback_name = "Double64 evaluation and narrowing")
    return (
        _host_elementary_route("exact input in Float64", x -> _double32_exact(f, HILO(x)...) !== nothing,
            _Double32Scalar(f), (-Inf, Inf), (-64.0, 64.0)),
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
