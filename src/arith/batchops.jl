# Arithmetic and admission tests used inside batch kernels.

# A normalized input in the bounded interval. Check the low limb against
# half a binade ulp without exponent extraction that assumes normal inputs.
# The callers choose normal head bounds and leave slack at branch boundaries.
@inline function _batch_bounded(x::Double64, lower, upper)
    h, l = HILO(x)
    binade = reinterpret(Float64, reinterpret(UInt64, h) & 0x7ff0000000000000)
    return (lower <= h <= upper) & (abs(l) <= 0x1p-53 * binade)
end

@inline _batch_abs_bounded(x::Double64, lower, upper) =
    _batch_bounded(unsafe_double(Float64, abs(HI(x)), LO(x)), lower, upper)

# These compositions use the same transforms as the scalar arithmetic
# wrappers. Their callers bound all operands and keep divisors away from zero.
@inline _batch_add(x, y) = unsafe_double(Float64, add_pair_core(HILO(x), HILO(y))...)
@inline _batch_sub(x, y) = unsafe_double(Float64, sub_pair_core(HILO(x), HILO(y))...)
@inline function _ordered_mul_words(x::Double64, y::Double64)
    # Algorithm 11 rounds one cross product first. Order by magnitude so
    # swapping operands or changing their signs uses the same schedule.
    xh, xl = HILO(x)
    yh, yl = HILO(y)
    ax, ay = abs(xh), abs(yh)
    swap = ay < ax
    if ay == ax
        xlo = ifelse(signbit(xh), -xl, xl)
        ylo = ifelse(signbit(yh), -yl, yl)
        swap = ylo < xlo
    end
    swap &= isfinite(ax)
    return (
        (ifelse(swap, yh, xh), ifelse(swap, yl, xl)),
        (ifelse(swap, xh, yh), ifelse(swap, xl, yl)),
    )
end

@inline _batch_mul(x, y) = unsafe_double(Float64, mul_pair_core(_ordered_mul_words(x, y)...)...)
@inline _batch_div(x, y) = unsafe_double(Float64, div_pair_core(HILO(x), HILO(y))...)
@inline _batch_inv(x) = unsafe_double(Float64, unsafe_inv_core(HILO(x)...)...)
@inline _batch_square(x) = unsafe_double(Float64, square_core(HILO(x))...)
@inline _batch_sqrt(x) = unsafe_double(Float64, _sqrt_normalized(HILO(x), Core.Intrinsics.sqrt_llvm)...)
@inline _batch_neg(x) = unsafe_double(Float64, -HI(x), ifelse(iszero(LO(x)), LO(x), -LO(x)))
@inline _batch_abs(x) = ifelse(signbit(x), _batch_neg(x), x)
# For finite nonnegative heads, numeric equality also agrees with the
# bitwise head equality used by DoubleFloat's scalar ordering.
@inline function _batch_positive_less(x, y)
    return (HI(x) < HI(y)) | ((HI(x) == HI(y)) & (LO(x) < LO(y)))
end
@inline _batch_add(x::Float64, y::Double64) = unsafe_double(Float64, two_sum3_(x, HI(y), LO(y))...)
@inline _batch_sub(x::Double64, y::Float64) = unsafe_double(Float64, two_sum3_(HI(x), LO(x), -y)...)

@inline function _batch_sub(x::Float64, y::Double64)
    s, t = two_diff_(-HI(y), LO(y))
    h, l = two_sum_(x, s)
    return unsafe_double(Float64, two_sum_(h, l + t)...)
end

# Called only for admitted operands. Keep the canonical order of Double64
# multiplication when the magnitudes tie.
@inline function _panel_product(ah::Float64, al::Float64, bh::Float64, bl::Float64)
    ax, bx = abs(ah), abs(bh)
    alo = ifelse(signbit(ah), -al, al)
    blo = ifelse(signbit(bh), -bl, bl)
    swap = (bx < ax) | ((bx == ax) & (blo < alo))
    a = (ifelse(swap, bh, ah), ifelse(swap, bl, al))
    b = (ifelse(swap, ah, bh), ifelse(swap, al, bl))
    return mul_pair_core(a, b)
end

@inline _panel_product(ah::Float32, al::Float32, bh::Float32, bl::Float32) =
    mul_pair_core((ah, al), (bh, bl))
