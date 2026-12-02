@inline _small_integer_exponent(x, n) = isinteger(n) && abs(HI(n)) <= 0x1p20
@inline _pow_integer(x, n) = x ^ unsafe_trunc(Int, HI(n))
@inline _pow_explog(x, n) = exp(n * log(x))

@inline function routes(::typeof(^), ::Type{T}) where {T<:DoubleFloat}
    return (
        Route("integer power", _small_integer_exponent, _pow_integer, (-Inf, Inf), (1.1, 1.5),
            sampled, forward, 2.2, false, "Exact integer exponent of magnitude at most 2^20",
            "docs/reports/host-power.md"; samples = 10_000),
        Route("exponential of scaled logarithm", Returns(true), _pow_explog, (-Inf, Inf), (1.1, 1.5),
            sampled, forward, 2.2, false, "Normalized positive base for a noninteger exponent",
            "docs/reports/host-power.md"; samples = 10_000),
    )
end

@inline Base.:(^)(x::T, n::T) where {T<:DoubleFloat} = evaluate(routes(^, T), x, n)

@inline _batch_pow5_range(x, n) = _batch_bounded(x, 0.5, 1.5)
@inline function _batch_pow5(x, n)
    result = mul_pair_core((1.0, 0.0), HILO(x))
    x4 = square_core(square_core(HILO(x)))
    return unsafe_double(Float64, mul_pair_core(result, x4)...)
end

# Test the scalar exponent once. Varying integer exponents use scalar power.
@inline _batch_kernel(::typeof(^), ::Type{Double64}, ::Type{Double64}, n::Int) =
    n == 5 ? _BatchKernel(_batch_pow5_range, _batch_pow5) : nothing

# 0.2*log(1.1) < y*log(x) < 0.9*log(1.5), with ample room for
# two-limb corrections. The exponent cannot take the integer branch.
@inline _batch_pow_range(x, y) = _batch_bounded(x, 1.1, 1.5) & _batch_bounded(y, 0.2, 0.9)
@inline _batch_pow(x, y) = _batch_exp(unsafe_double(Float64, mul_pair_core(HILO(y), HILO(_batch_log_table(x)))...))
_batch_kernel(::typeof(^), ::Type{Double64}, ::Type{Double64}, ::Type{Double64}) =
    _BatchKernel(_batch_pow_range, _batch_pow)
