## Edited by Michael Kline, MIT License
## This work was supported in part by the U.S. Department of Energy, Office of Science, Office of Workforce Development for Teachers and Scientists (WDTS) under the Science Undergraduate Laboratory Internships Program (SULI) program at Oak Ridge National Laboratory, administered by the Oak Ridge Institute for Science and Education.

# Reduction by a multiple of pi.
#
# The fraction of |x|/period is formed with a three-word reciprocal, the
# integer part is discarded, and the fraction is scaled by a three-word
# period. For a negative argument the fraction is complemented (1 - f)
# before scaling. Subtracting the scaled value from the period afterwards
# rounds the period first and loses the digits that a small result needs.

# Three words of 1/period carry about 159 bits, and each bit of the
# argument above the unit place spends one. Beyond this bound the reduction
# is done in BigFloat (measured 2026-12-09: under one unit below it).
const _REDUCE_LIMIT = 0x1p40

# The fraction of y/period in [0, 1), for 0 <= y below the limit.
@inline function _period_fraction(y::Tuple, inv_period)
    hi, md, lo = three_sum(map(w -> modf(w)[1], mul323(inv_period, y))...)
    if hi >= 1.0
        hi, md, lo = three_sum(hi - 1.0, md, lo)
    end
    return hi, md, lo
end

# 1 - f for a fraction f in (0, 1), exactly to three words.
@inline function _fraction_complement((hi, md, lo))
    a, b = two_diff(1.0, hi)
    c, d = two_diff(b, md)
    return three_sum(a, c, d - lo)
end

@inline _fraction_iszero((hi, md, lo)) = iszero(hi) & iszero(md) & iszero(lo)

@noinline function _mod_period_big(x::DoubleFloat{T}, period::Irrational, scale::Int, mode::RoundingMode) where {T}
    bits = max(256, exponent(HI(x)) + 320)
    return setprecision(BigFloat, bits) do
        DoubleFloat{T}(rem(BigFloat(x), scale * BigFloat(period) / 4, mode))
    end
end

# x mod period, in [0, period). `quarters` is the period in units of pi/4.
# The period is the real number, not the pair nearest it, as in Base.
@inline function _mod_period(x::DoubleFloat{T}, period, quarters::Int, inv_period, period3) where {T<:Float64}
    isfinite(HI(x)) || return DoubleFloat{T}(T(NaN))
    negative = x < 0
    y = abs(x)
    (!negative & (y < period)) && return x
    abs(HI(x)) >= _REDUCE_LIMIT && return _mod_period_big(x, pi, quarters, RoundDown)
    f = _period_fraction(HILO(y), inv_period)
    if negative
        _fraction_iszero(f) && return zero(DoubleFloat{T})
        f = _fraction_complement(f)
    end
    r = mul333(period3, f)
    if signbit(r[1])
        r = add333(period3, r)
    end
    z = unsafe_double(T, r[1], r[2])
    # A tiny negative argument rounds onto the pair nearest the period.
    return z < period ? z : prevfloat(period)
end

# Narrower pairs reduce in Double64. The rounded result can land on the
# narrower pair nearest the period, which is then stepped below it.
@inline function _mod_period_narrow(f::F, x::DoubleFloat{T}, period) where {F,T<:IEEEFloat}
    z = DoubleFloat{T}(f(Double64(x)))
    return z < period ? z : prevfloat(period)
end

for (name, period, quarters, inv3, period3) in (
    (:(Base.mod2pi), :pi2o1, 8, :inv_pi_2o1_t64, :pi_2o1_t64),
    (:mod1pi, :pi1o1, 4, :inv_pi_1o1_t64, :pi_1o1_t64),
    (:modhalfpi, :pi1o2, 2, :inv_pi_1o2_t64, :pi_1o2_t64),
    (:modqrtrpi, :pi1o4, 1, :inv_pi_1o4_t64, :pi_1o4_t64),
)
    @eval begin
        $name(x::Double64) = _mod_period(x, $period(Double64), $quarters, $inv3, $period3)
        $name(x::DoubleFloat{T}) where {T<:Union{Float32,Float16}} =
            _mod_period_narrow($name, x, $period(DoubleFloat{T}))
    end
end

function Base.rem2pi(x::DoubleFloat{T}) where {T<:IEEEFloat}
    m = mod2pi(x)
    return HI(x) < 0 ? -m : m
end

#=
    rem2pi(x, r) = x - 2π*round(x/(2π), r)
    •    RoundNearest: the result is in [-π, π].
    •    RoundToZero: in [0, 2π] for a positive x, [-2π, 0] otherwise.
    •    RoundDown: in [0, 2π]; the same as mod2pi(x).
    •    RoundUp: in [-2π, 0].
=#

function Base.rem2pi(x::DoubleFloat{Float64}, rounding::RoundingMode{:Nearest})
    abs(x) < onepi && return x
    isfinite(HI(x)) || return Double64(NaN)
    abs(HI(x)) >= _REDUCE_LIMIT && return _mod_period_big(x, pi, 8, RoundNearest)
    f = _period_fraction(HILO(abs(x)), inv_pi_2o1_t64)
    # Past the half period the nearest multiple is the next one: f - 1.
    past = f[1] > 0.5
    if past
        f = _fraction_complement(f)
    end
    r = mul333(pi_2o1_t64, f)
    z = unsafe_double(Float64, two_hilo_sum(r[1], r[2])...)
    return (x < 0) != past ? -z : z
end

Base.rem2pi(x::DoubleFloat{Float64}, rounding::RoundingMode{:Down}) = mod2pi(x)
Base.rem2pi(x::DoubleFloat{Float64}, rounding::RoundingMode{:Up}) = -rem2pi(-x, RoundDown)
Base.rem2pi(x::DoubleFloat{Float64}, rounding::RoundingMode{:ToZero}) =
    signbit(x) ? rem2pi(x, RoundUp) : rem2pi(x, RoundDown)

Base.rem2pi(x::DoubleFloat{Float32}, rounding::RoundingMode) =
    DoubleFloat{Float32}(rem2pi(DoubleFloat{Float64}(x), rounding))
Base.rem2pi(x::DoubleFloat{Float16}, rounding::RoundingMode) =
    DoubleFloat{Float16}(rem2pi(DoubleFloat{Float64}(x), rounding))

@inline _mod_two_word(x::Float64) = abs(x) < 2.0 ? x : rem(x, 2.0)

# x = k/2 + r (mod 2), with |r| <= 1/4. Reducing each word first
# retains a low word even when the high word is a large even integer.
@inline function _reduce_half(x::DoubleFloat)
    h = _mod_two_word(Float64(HI(x)))
    l = _mod_two_word(Float64(LO(x)))
    kh = round(Int, 2h)
    kl = round(Int, 2l)
    # Both subtractions are exact. For nonzero k the operands differ
    # by at most 1/4 and lie within a factor of two.
    rh, rl = two_sum(h - 0.5kh, l - 0.5kl)
    r = unsafe_double(Float64, rh, rl)
    k = kh + kl
    if r > 0.25
        return Double64(rh - 0.5, rl), (k + 1) & 3
    elseif r < -0.25
        return Double64(rh + 0.5, rl), (k - 1) & 3
    end
    return r, k & 3
end
