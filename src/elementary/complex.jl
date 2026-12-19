@inline function csgn(r, i)
    HI(r) > 0 && return 1
    HI(r) < 0 && return -1
    return HI(i) > 0 ? 1 : -1
end

function square(x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    a, b = reim(x)
    return Complex(square(a) - square(b), 2 * a * b)
end
Base.abs2(x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat} = square(real(x)) + square(imag(x))

_complex_kernel(::typeof(sqrt), x::ComplexDF64) = ComplexDF64ComplexF128(sqrt, x)

# development from functions.wolfram.com

function _complex_kernel(::typeof(exp), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    erea = exp(rea)
    s, c = sincos(ima)
    realpart = erea * c
    imagpart = erea * s
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

# The squares of the parts neither overflow nor lose bits to underflow
# when the larger part has a magnitude in this band.
@inline function _log_modulus_safe(m::T) where {T<:IEEEFloat}
    q = exponent(floatmax(T)) ÷ 3
    return (ldexp(one(T), -q) <= m) & (m <= ldexp(one(T), q))
end

# log(abs(z)) after scaling both parts by a power of two.
@noinline function _log_modulus_scaled(rea::DoubleFloat{T}, ima::DoubleFloat{T}, m::T) where {T<:IEEEFloat}
    e = exponent(m)
    half = log(square(ldexp(rea, -e)) + square(ldexp(ima, -e))) * T(0.5)
    return half + e * log(DoubleFloat{T}(2))
end

function _complex_kernel(::typeof(log), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    m = max(abs(HI(rea)), abs(HI(ima)))
    if _log_modulus_safe(m) | iszero(m)
        realpart = log(square(rea) + square(ima)) * T(0.5)
    else
        realpart = _log_modulus_scaled(rea, ima, m)
    end
    imagpart = atan(ima, rea)
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

function _complex_kernel(::typeof(sin), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    s, c = sincos(real(x))
    sh, ch = _sinhcosh(imag(x))
    rea, ima = s * ch, c * sh
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(cos), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    s, c = sincos(real(x))
    sh, ch = _sinhcosh(imag(x))
    rea, ima = c * ch, -s * sh
    return Complex{DoubleFloat{T}}(rea, ima)
end

# The sum of squares keeps the denominator accurate near a real pole.
function _tangent_near_pole(x::ComplexDF64)
    s, c = sincos(real(x))
    sh, ch = _sinhcosh(imag(x))
    denominator = square(c) + square(sh)
    return ComplexDF64((s * c) / denominator, (sh * ch) / denominator)
end

function _complex_kernel(::typeof(tan), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    s, c = sincos(2*real(x))
    sh, ch = _sinhcosh(2*imag(x))
    den = c + ch
    if T === Float32 && abs(HI(den)) < 0.125f0
        return ComplexDF32(_tangent_near_pole(ComplexDF64(x)))
    end
    rea = s / den
    ima = sh / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(csc), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    den = cos(2*rea) - cosh(2*ima)
    s, c = sincos(rea)
    sh, ch = _sinhcosh(ima)
    rea, ima = 2*(s*ch), 2*(c*sh)
    rea = -rea / den
    ima = ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(sec), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    den = cos(2*rea) + cosh(2*ima)
    s, c = sincos(rea)
    sh, ch = _sinhcosh(ima)
    rea, ima = 2*(c*ch), 2*(s*sh)
    rea = rea / den
    ima = ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(cot), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    s, c = sincos(2*real(x))
    sh, ch = _sinhcosh(2*imag(x))
    den = c - ch
    rea = -s / den
    ima = sh / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(sinh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    sh, ch = _sinhcosh(real(x))
    s, c = sincos(imag(x))
    rea, ima = sh * c, ch * s
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(cosh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    sh, ch = _sinhcosh(real(x))
    s, c = sincos(imag(x))
    rea, ima = ch * c, sh * s
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(tanh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    sh, ch = _sinhcosh(2*real(x))
    s, c = sincos(2*imag(x))
    den = ch + c
    if T === Float32 && abs(HI(den)) < 0.125f0
        wide = _tangent_near_pole(ComplexDF64(-imag(x), real(x)))
        return ComplexDF32(imag(wide), -real(wide))
    end
    rea = sh / den
    ima = s / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(csch), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    den = cos(2*ima) - cosh(2*rea)
    sh, ch = _sinhcosh(rea)
    s, c = sincos(ima)
    rea, ima = 2*(sh*c), 2*(ch*s)
    rea = -rea / den
    ima = ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(sech), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    den = cos(2*ima) + cosh(2*rea)
    sh, ch = _sinhcosh(rea)
    s, c = sincos(ima)
    rea, ima = 2*(c*ch), 2*(s*sh)
    rea = rea / den
    ima = -ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

function _complex_kernel(::typeof(coth), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    sh, ch = _sinhcosh(2*real(x))
    s, c = sincos(2*imag(x))
    den = c - ch
    rea = -sh / den
    ima = s / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

# The wide route takes every finite, nonzero argument of these six, so
# this kernel sees only zeros, whose results are zeros, infinities, NaN,
# or multiples of pi/4.
for f in (:asin, :acsc, :asec, :asinh, :atanh, :acsch)
    @eval _complex_kernel(::typeof($f), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat} = _complex_special($f, x)
end

function _complex_kernel(::typeof(acos), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    xp1sq = square(rea + 1)
    xm1sq = square(rea - 1)
    ysq = square(ima)
    xp1py = sqrt(xp1sq + ysq)
    xm1py = sqrt(xm1sq + ysq)
    rea = acos((xp1py - xm1py) * T(0.5))
    x = (xm1py + xp1py) * T(0.5)
    ima = -sign(ima) * log(x + sqrt(square(x) - 1))
    return Complex{DoubleFloat{T}}(rea, ima)
end

# log(((a + 1)^2 + t2) / ((a - 1)^2 + t2)) / 4 for a >= 0. The ratio is
# 1 + 4a / ((a - 1)^2 + t2), so one log1p replaces a difference of two
# logarithms that cancels for small a.
@inline _quarter_log_ratio(a::DoubleFloat{T}, t2::DoubleFloat{T}) where {T<:IEEEFloat} =
    log1p(4 * a / (square(a - 1) + t2)) * T(0.25)

function _complex_kernel(::typeof(atan), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    ima2 = square(ima)
    rea2 = square(rea)
    den = 1 - rea2 - ima2
    if iszero(den)
        # On the unit circle the quotient below is 0/0 or infinite.
        realpart = iszero(rea) ? rea : copysign(pi1o4(DoubleFloat{T}), rea)
    else
        realpart = T(0.5)*(atan(2*rea/den) + (pi1o2(DoubleFloat{T})*(sign(rea2+ima2-1)+1)) * sign(rea))
    end
    imagpart = copysign(_quarter_log_ratio(abs(ima), rea2), ima)
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

function _complex_kernel(::typeof(acot), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    iszero(x) && return _complex_special(acot, x)     # Base's value at zero
    rea, ima = reim(x)
    ima2 = square(ima)
    rea2 = square(rea)
    den = rea2 + ima2
    realpart = (atanxy((1 + (ima/den)), (rea/den)) - atanxy((1 - (ima/den)), -(rea/den))) * T(0.5)
    imagpart = -copysign(_quarter_log_ratio(abs(ima), rea2), ima)   # acot(z) is atan(1/z)
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

function _complex_kernel(::typeof(acosh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    t2 = (rea - 1) ^ 2
    t3 = ima ^ 2
    t5 = sqrt(t2 + t3)
    t8 = (rea + 1) ^ 2
    t10 = sqrt(t8 + t3)
    t15 = sqrt((t5 + t10) ^ 2 / 4 - 1)
    t17 = log(t5 / 2 + t10 / 2 + t15)
    t19 = acos(-t10 / 2 + t5 / 2)
    t19 = copysign(pi1o1(DoubleFloat{T}) - t19, ima)
    return Complex{DoubleFloat{T}}(t17, t19)
end

function _complex_kernel(::typeof(asech), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    return log((sqrt(1-square(x))+1)/x)
end

function _complex_kernel(::typeof(acoth), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    iszero(x) && return _complex_special(acoth, x)     # Base's value at zero
    rea, ima = reim(x)
    rea2 = square(rea)
    ima2 = square(ima)
    den = rea2 + ima2
    realpart = copysign(_quarter_log_ratio(abs(rea), ima2), rea)
    num1 = rea / den
    num2 = ima / den
    imagpart = (atanxy(num1 + 1, -num2) - atanxy(1 - num1, num2)) * T(0.5)
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

# The result for an argument with an infinite or NaN part. Its parts are
# infinities, NaNs, zeros, small integers, or multiples of pi/4, so the
# machine-precision function on the high words gives the class and sign
# of each part, and the multiples of pi/4 are replaced by their pair
# constants.
@noinline function _complex_special(f::F, z::Complex{DoubleFloat{T}}) where {F,T<:IEEEFloat}
    w = f(Complex{T}(HI(real(z)), HI(imag(z))))
    return Complex{DoubleFloat{T}}(_special_part(DoubleFloat{T}, real(w)), _special_part(DoubleFloat{T}, imag(w)))
end

@inline function _special_part(::Type{DoubleFloat{T}}, w::T) where {T<:IEEEFloat}
    (!isfinite(w) || isinteger(w)) && return DoubleFloat{T}(w)
    k = round(w / T(0.7853981633974483))
    quarter = pi1o4(DoubleFloat{T})
    abs(k) == 3 && return copysign(pi1o1(DoubleFloat{T}) - quarter, w)
    return k * quarter
end

struct _ComplexScalar{F}
    operation::F
end

@inline (k::_ComplexScalar)(x) = _complex_kernel(k.operation, x)

struct _ComplexWide{F}
    operation::F
end

@inline function _complex_word128(x)
    h, l = HILO(x)
    high, low = Float128(h), Float128(l)
    combined = iszero(l) ? high : high + low
    return combined, combined - high == low
end

@static if VERSION < v"1.12"
    const _COMPLEX_BIG_PRECISION_LOCK = ReentrantLock()

    # Base's complex MPFR operations allocate at the current precision.
    # Protect these package fallbacks from one another on older Julia,
    # where that setting is process-wide.
    function _with_complex_big_precision(f, p)
        return lock(_COMPLEX_BIG_PRECISION_LOCK) do
            setprecision(f, BigFloat, p)
        end
    end
else
    _with_complex_big_precision(f, p) = setprecision(f, BigFloat, p)
end

@noinline function _complex_big(f, x::Complex{T}) where {T<:DoubleFloat}
    a, b = reim(x)
    p = max(256, _exact_precision(a) + 64, _exact_precision(b) + 64)
    return _with_complex_big_precision(p) do
        result = f(complex(_exactbig(a, p), _exactbig(b, p)))
        complex(T(real(result)), T(imag(result)))
    end
end

@inline function (k::_ComplexWide)(x::Complex{T}) where {T<:DoubleFloat}
    a, exact_a = _complex_word128(real(x))
    b, exact_b = _complex_word128(imag(x))
    exact_a && exact_b || return _complex_big(k.operation, x)
    result = k.operation(complex(a, b))
    return complex(_normalized_from_quad(T, real(result)), _normalized_from_quad(T, imag(result)))
end

# The complex Float128 inverse circular functions can produce different low
# words across platforms. Use the high-precision kernel for these wide routes.
@inline (k::_ComplexWide{F})(x::ComplexDF64) where {F<:Union{typeof(asin),typeof(acos)}} =
    _complex_big(k.operation, x)

const _COMPLEX_WIDE = (
    csc, cot, csch, coth, asin, acos, acsc, asec, asinh, acosh, atanh, acsch,
)
const _COMPLEX_WIDE_HALF = (log, sin, tan, tanh)

@inline _complex_scalar_window(f, x) = false
@inline _complex_scalar_window(::Union{typeof(csc),typeof(cot)}, x::ComplexDF64) =
    _batch_complex_circular_double_range(x)
@inline _complex_scalar_window(::Union{typeof(csch),typeof(coth)}, x::ComplexDF64) =
    _batch_complex_hyp_double_range(x)
@inline _complex_scalar_window(::Union{typeof(acos),typeof(acosh)}, x::ComplexDF64) =
    abs(HI(real(x))) <= 0.75 && 0.25 <= abs(HI(imag(x))) <= 0.75

@inline _complex_wide_admits(f, x) = isfinite(x) && !iszero(x) && !_complex_scalar_window(f, x)

@inline function _complex_routes(f, ::Type{T}) where {T<:DoubleFloat}
    band = (-0.75, 0.75)
    scalar_band = (f === csch || f === coth) && T === Double64 ? (-5.0, 5.0) : band
    scalar = _host_elementary_route("scalar complex kernel", Returns(true), _ComplexScalar(f), (-Inf, Inf), scalar_band)
    if any(g -> f === g, _COMPLEX_WIDE) ||
       (T !== Double64 && f === atan) ||
       (T === Double16 && any(g -> f === g, _COMPLEX_WIDE_HALF))
        wide = _host_elementary_route(
            "wide principal complex kernel",
            x -> _complex_wide_admits(f, x),
            _ComplexWide(f),
            (-Inf, Inf),
            band,
        )
        return wide, scalar
    end
    return (scalar,)
end

for f in (
    :exp, :log, :sin, :cos, :tan, :csc, :sec, :cot, :sinh, :cosh, :tanh, :csch, :sech, :coth, :asin,
    :acos, :atan, :acsc, :asec, :acot, :asinh, :acosh, :atanh, :acsch, :asech, :acoth,
)
    @eval begin
        @inline routes(::typeof($f), ::Type{Complex{T}}) where {T<:DoubleFloat} = _complex_routes($f, T)
        @inline function Base.$f(x::Complex{T}) where {T<:DoubleFloat}
            isfinite(HI(real(x))) & isfinite(HI(imag(x))) || return _complex_special($f, x)
            return evaluate(routes($f, Complex{T}), x)
        end
    end
end

@inline routes(::typeof(sqrt), ::Type{ComplexDF64}) = (
    _host_elementary_route("ComplexF128 square root", Returns(true), _ComplexScalar(sqrt),
        (-Inf, Inf), (-0.75, 0.75); precondition = "Each component representable in Float128"),
)
Base.sqrt(x::ComplexDF64) = evaluate(routes(sqrt, ComplexDF64), x)

# The measured rectangles stay in the positive real kernels, including
# after doubling. In the double-angle quotients cosh(2h) >= cosh(2.2) > 4,
# so either sign of the circular term leaves the denominator away from zero.
@inline _batch_complex_range(z) = _batch_hyp_range(real(z)) & _batch_trig_range(imag(z))
@inline _batch_complex_circular_range(z) = _batch_trig_range(real(z)) & _batch_hyp_range(imag(z))
@inline _batch_complex_circular_double_range(z) = _batch_bounded(real(z), 0.005, 0.045) & _batch_hyp_range(imag(z))
@inline _batch_complex_hyp_double_range(z) = _batch_hyp_range(real(z)) & _batch_bounded(imag(z), 0.005, 0.045)

# Scaling by 2 is exact in these ranges. The finite DD product with a
# zero low limb also canonicalizes the low limb's zero sign.
@inline _batch_twice(x) = _batch_mul(Double64(2.0), x)

@inline function _batch_complex_square(z)
    a, b = reim(z)
    return ComplexDF64(_batch_sub(_batch_square(a), _batch_square(b)), _batch_mul(_batch_twice(a), b))
end
@inline _batch_complex_abs2(z) = _batch_add(_batch_square(real(z)), _batch_square(imag(z)))

@inline function _batch_complex_exp(z)
    w = _batch_exp(real(z))
    s, c = _batch_sincos(imag(z))
    return ComplexDF64(_batch_mul(w, c), _batch_mul(w, s))
end

@inline function _batch_complex_sin(z)
    s, c = _batch_sincos(real(z))
    sh, ch = _batch_sinhcosh(imag(z))
    return ComplexDF64(_batch_mul(s, ch), _batch_mul(c, sh))
end
@inline function _batch_complex_cos(z)
    s, c = _batch_sincos(real(z))
    sh, ch = _batch_sinhcosh(imag(z))
    return ComplexDF64(_batch_mul(c, ch), _batch_mul(-s, sh))
end
@inline function _batch_complex_sinh(z)
    sh, ch = _batch_sinhcosh(real(z))
    s, c = _batch_sincos(imag(z))
    return ComplexDF64(_batch_mul(sh, c), _batch_mul(ch, s))
end
@inline function _batch_complex_cosh(z)
    sh, ch = _batch_sinhcosh(real(z))
    s, c = _batch_sincos(imag(z))
    return ComplexDF64(_batch_mul(ch, c), _batch_mul(sh, s))
end

@inline function _batch_complex_tan(z)
    s, c = _batch_sincos(_batch_twice(real(z)))
    sh, ch = _batch_sinhcosh(_batch_twice(imag(z)))
    den = _batch_add(c, ch)
    return ComplexDF64(_batch_div(s, den), _batch_div(sh, den))
end
@inline function _batch_complex_cot(z)
    s, c = _batch_sincos(_batch_twice(real(z)))
    sh, ch = _batch_sinhcosh(_batch_twice(imag(z)))
    den = _batch_sub(c, ch)
    return ComplexDF64(_batch_div(-s, den), _batch_div(sh, den))
end
@inline function _batch_complex_csc(z)
    a, b = reim(z)
    s, c = _batch_sincos(a)
    sh, ch = _batch_sinhcosh(b)
    den = _batch_sub(_batch_cos(_batch_twice(a)), _batch_cosh(_batch_twice(b)))
    return ComplexDF64(
        _batch_div(-_batch_twice(_batch_mul(s, ch)), den),
        _batch_div(_batch_twice(_batch_mul(c, sh)), den),
    )
end
@inline function _batch_complex_sec(z)
    a, b = reim(z)
    s, c = _batch_sincos(a)
    sh, ch = _batch_sinhcosh(b)
    den = _batch_add(_batch_cos(_batch_twice(a)), _batch_cosh(_batch_twice(b)))
    return ComplexDF64(
        _batch_div(_batch_twice(_batch_mul(c, ch)), den),
        _batch_div(_batch_twice(_batch_mul(s, sh)), den),
    )
end
@inline function _batch_complex_tanh(z)
    sh, ch = _batch_sinhcosh(_batch_twice(real(z)))
    s, c = _batch_sincos(_batch_twice(imag(z)))
    den = _batch_add(ch, c)
    return ComplexDF64(_batch_div(sh, den), _batch_div(s, den))
end
@inline function _batch_complex_coth(z)
    sh, ch = _batch_sinhcosh(_batch_twice(real(z)))
    s, c = _batch_sincos(_batch_twice(imag(z)))
    den = _batch_sub(c, ch)
    return ComplexDF64(_batch_div(-sh, den), _batch_div(s, den))
end
@inline function _batch_complex_csch(z)
    a, b = reim(z)
    sh, ch = _batch_sinhcosh(a)
    s, c = _batch_sincos(b)
    den = _batch_sub(_batch_cos(_batch_twice(b)), _batch_cosh(_batch_twice(a)))
    return ComplexDF64(
        _batch_div(-_batch_twice(_batch_mul(sh, c)), den),
        _batch_div(_batch_twice(_batch_mul(ch, s)), den),
    )
end
@inline function _batch_complex_sech(z)
    a, b = reim(z)
    sh, ch = _batch_sinhcosh(a)
    s, c = _batch_sincos(b)
    den = _batch_add(_batch_cos(_batch_twice(b)), _batch_cosh(_batch_twice(a)))
    return ComplexDF64(
        _batch_div(_batch_twice(_batch_mul(c, ch)), den),
        -_batch_div(_batch_twice(_batch_mul(s, sh)), den),
    )
end

for (scalar, kernel, eligible, result) in (
    (square, _batch_complex_square, _batch_complex_range, ComplexDF64),
    (abs2, _batch_complex_abs2, _batch_complex_range, Double64),
    (exp, _batch_complex_exp, _batch_complex_range, ComplexDF64),
    (sin, _batch_complex_sin, _batch_complex_circular_range, ComplexDF64),
    (cos, _batch_complex_cos, _batch_complex_circular_range, ComplexDF64),
    (sinh, _batch_complex_sinh, _batch_complex_range, ComplexDF64),
    (cosh, _batch_complex_cosh, _batch_complex_range, ComplexDF64),
    (tan, _batch_complex_tan, _batch_complex_circular_double_range, ComplexDF64),
    (cot, _batch_complex_cot, _batch_complex_circular_double_range, ComplexDF64),
    (csc, _batch_complex_csc, _batch_complex_circular_double_range, ComplexDF64),
    (sec, _batch_complex_sec, _batch_complex_circular_double_range, ComplexDF64),
    (tanh, _batch_complex_tanh, _batch_complex_hyp_double_range, ComplexDF64),
    (coth, _batch_complex_coth, _batch_complex_hyp_double_range, ComplexDF64),
    (csch, _batch_complex_csch, _batch_complex_hyp_double_range, ComplexDF64),
    (sech, _batch_complex_sech, _batch_complex_hyp_double_range, ComplexDF64),
)
    @eval routes(::typeof($scalar), ::Type{ComplexDF64}, ::_BatchCall{$result,Nothing}) = _BatchKernel($eligible, $kernel)
end
