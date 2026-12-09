# Batch kernels for Double32.

# These bounded kernels keep both Float32 words throughout the arithmetic.
# Calling through an explicitly inlined evaluator lets LLVM see the
# arithmetic inside the shared vector loop.
struct _Double32Batch{F}
    op::F
end

@inline (k::_Double32Batch)(x) = @inline _double32_batch(k.op, x)

const _Double32BatchOps = Union{typeof(tan),typeof(tanh),typeof(sinh),typeof(atan),typeof(log2),typeof(log1p)}

@inline routes(f::_Double32BatchOps, ::Type{Double32}, ::Batch) = (
    Route("bounded Float32 word kernel", x -> _double32_bounded(f, HILO(x)...), _Double32Batch(f),
        (-8.0, 8.0), (-8.0, 8.0), sampled, forward, _ELEMENTARY_FORWARD_LIMIT, false,
        "Normalized finite argument", "planning/checkpoint.md"),
)

@inline routes(f::_Double32BatchOps, ::Type{Double32}, ::_BatchCall{Double32,Nothing}) =
    _BatchKernel(only(routes(f, Double32, Batch())))

@inline _batch_sqrt32_admits(x) = (_small(Float32) <= HI(x)) & (HI(x) < Inf32)
@inline _batch_sqrt32(x) = unsafe_double(Float32, _sqrt_normalized(HILO(x), Core.Intrinsics.sqrt_llvm)...)

# Use the scalar ordinary-range check once per block so the root loop
# can vectorize. Rejected blocks retain scalar evaluation order.
@inline routes(::typeof(sqrt), ::Type{Double32}, ::_BatchCall{Double32,Nothing}) =
    _BatchKernel(_batch_sqrt32_admits, _batch_sqrt32)

const _SINH32_COEFFS, _LOG1P32_COEFFS, _TAN32_CORRECTION, _TAN32_DENOMINATOR =
    setprecision(BigFloat, 256) do
        pack(v) = HILO(Double32(v))
        sinh_coeffs = ntuple(i -> pack(inv(BigFloat(factorial(big(2i + 1))))), 9)
        log_coeffs = ntuple(i -> pack(BigFloat(2) / (2i - 1)), 5)
        numerator, denominator, scale = _tan_fraction(8)
        tan_coeffs(xs) = Tuple(pack(BigFloat(n) / scale) for n in xs)
        sinh_coeffs, log_coeffs, tan_coeffs(numerator), tan_coeffs(denominator)
    end

@inline function _double32_batch(::typeof(sinh), x)
    p = HILO(x)
    z = square_core(p)
    correction = mul_pair_core(mul_pair_core(p, z), _tapered_poly(z, _SINH32_COEFFS, Val(5)))
    return unsafe_double(Float32, add_pair_core(p, correction)...)
end

@inline function _double32_batch(f::Union{typeof(tan),typeof(tanh)}, x)
    return unsafe_double(Float32, _tan_local_words(HILO(x), Val(f === tan), _TAN32_CORRECTION, _TAN32_DENOMINATOR)...)
end

@inline function _double32_batch(::typeof(atan), x)
    h, l = HILO(x)
    neg = signbit(h)
    a, b = _atan_unit_words(abs(h), ifelse(neg, -l, l), _GPU32_ATAN_TABLE, _ATAN32_COEFFS, Val(3))
    return unsafe_double(Float32, ifelse(neg, -a, a), ifelse(neg, -b, b))
end

@inline function _double32_batch(::typeof(log2), x)
    h, l = HILO(x)
    a, b = _log2_table((h, l), 0)
    # Retain the exact integer at powers of two, even when the table
    # residual rounds differently from its anchor.
    exact = iszero(reinterpret(UInt32, h) & 0x007fffff) & iszero(l)
    return unsafe_double(Float32, ifelse(exact, Float32(_raw_exponent(h)), a), ifelse(exact, 0.0f0, b))
end

@inline function _double32_batch(::typeof(log1p), x)
    h, l = HILO(x)
    dh, dl = two_sum_(h, 2.0f0)
    # |x/(2+x)| < 0.033. Five terms suffice and the last three
    # coefficients have negligible Float32 rounding at that scale.
    return unsafe_double(Float32, _log_near_regular(h, l, dh, dl, l, _LOG1P32_COEFFS, Val(2))...)
end
