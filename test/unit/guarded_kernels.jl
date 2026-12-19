# The guarded operators, their cold exits, and the floating-point quotient
# and remainder kernel, each compared word for word with the form it must
# agree with: the total word functions, the checked word kernels, the exact
# integer division, and exact rational arithmetic.

module GuardedKernelTests

using DoubleFloats, Test
using DoubleFloats: HI, LO, HILO
const DF = DoubleFloats
using ..ReferenceKernels

const STATE = Ref(UInt64(0x9e3779b97f4a7c15))
rnd() = (STATE[] = STATE[] * 0x5851f42d4c957f2d + 0x14057b7ef767814f; (STATE[] >> 11) * 0x1.0p-53)
sg() = rnd() < 0.5 ? -1.0 : 1.0
word(::Type{DoubleFloat{F}}) where {F} = F

same(a::Tuple, b::Tuple) = (isnan(a[1]) & isnan(b[1])) || (a[1] === b[1] && a[2] === b[2])
same(a::DoubleFloat, b::DoubleFloat) = same(HILO(a), HILO(b))
same(a::DoubleFloat, b::Tuple) = same(HILO(a), b)

function pair(::Type{T}, e) where {T}
    F = word(T); p = precision(F)
    emax = exponent(floatmax(F)); emin = exponent(floatmin(F)) - p + 1
    h = F(sg() * ldexp(1 + rnd(), clamp(e, emin, emax)))
    isfinite(h) || (h = floatmax(F))
    k = rnd()
    l = k < 0.2 ? zero(F) : k < 0.7 ? F((rnd() - 0.5) * eps(h)) :
        k < 0.85 ? F((rnd() - 0.5) * eps(h) * ldexp(1.0, -round(Int, 60rnd()))) :
        F(ldexp(sg(), exponent(h) - p - round(Int, 30rnd())))
    v = T(h) + T(l)
    return isfinite(v) ? v : T(h)
end

specials(::Type{T}) where {T} = (F = word(T); T.(F[0, -0.0, Inf, -Inf, NaN, floatmax(F), -floatmax(F),
    floatmin(F), nextfloat(zero(F)), -nextfloat(zero(F)), 1, -1, 2, 0.5]))

# Operand pairs over the whole exponent range: results at both ends of the
# range, exact and near cancellation, nearby and distant magnitudes, and
# every combination of the special values.
function operands(::Type{T}, n) where {T}
    F = word(T); p = precision(F)
    emax = exponent(floatmax(F)); emin = exponent(floatmin(F)) - p + 1
    xs = T[]; ys = T[]
    for i in 1:n
        k = i % 8
        e1 = k == 7 ? round(Int, 4rnd() - 2) : round(Int, emin + (emax - emin) * rnd())
        x = pair(T, e1)
        y = k == 0 ? pair(T, round(Int, emin + (emax - emin) * rnd())) :
            k == 1 ? pair(T, emax - e1 + round(Int, 4rnd() - 2)) :
            k == 2 ? pair(T, emin - e1 + round(Int, 60rnd() - 30)) :
            k == 3 ? -x : k == 4 ? T(-HI(x), nextfloat(-LO(x))) :
            k == 5 ? pair(T, e1 + round(Int, 6rnd() - 3)) :
            k == 6 ? pair(T, e1 - round(Int, 3p * rnd())) : pair(T, round(Int, 4rnd() - 2))
        isfinite(y) || (y = -x)
        push!(xs, x); push!(ys, y)
    end
    sp = specials(T)
    for u in sp, v in sp
        push!(xs, u); push!(ys, v)
    end
    return xs, ys
end

function words(xs::Vector{T}) where {T}
    F = word(T)
    return F[(k = i % 6; k == 0 ? F(1.5) : k == 1 ? HI(x) : k == 2 ? -HI(x) :
              k == 3 ? F(sg() * ldexp(1 + rnd(), round(Int, 40rnd() - 20))) :
              k == 4 ? HI(pair(T, round(Int, 2 * exponent(floatmax(F)) * (rnd() - 0.5)))) :
              F((0.0, -0.0, Inf, -Inf, NaN, 1.0)[1 + (i ÷ 6) % 6])) for (i, x) in enumerate(xs)]
end

# The pair-with-word operators as they are specified: the checked word
# kernel where its result is an ordinary number, the total form elsewhere.
ordinary(z) = DF._ordinary(z[1])
midrange(h::F) where {F} = (abs(h) >= DF._small(F)) & (abs(h) < DF._big(F))
ref_add(x, w) = (z = ReferenceKernels.add_ddfp_dd(HILO(x), w); ordinary(z) ? z : DF.add_w(HILO(x)..., w, zero(w)))
ref_sub(x, w) = (z = ReferenceKernels.sub_ddfp_dd(HILO(x), w); ordinary(z) ? z : DF.add_w(HILO(x)..., -w, zero(w)))
ref_mul(x, w) = (z = ReferenceKernels.mul_ddfp_dd(HILO(x), w); ordinary(z) ? z : DF.mul_w(HILO(x)..., w, zero(w)))
ref_div(x, w) = (z = ReferenceKernels.dvi_ddfp_dd(HILO(x), w); ordinary(z) & midrange(HI(x)) ? z : DF.div_w(HILO(x)..., w, zero(w)))
ref_add(w::Base.IEEEFloat, x) = (z = ReferenceKernels.add_fpdd_dd(w, HILO(x)); ordinary(z) ? z : DF.add_w(w, zero(w), HILO(x)...))
ref_sub(w::Base.IEEEFloat, x) = (z = ReferenceKernels.sub_fpdd_dd(w, HILO(x)); ordinary(z) ? z : DF.add_w(w, zero(w), -HI(x), -LO(x)))

# The pair kernel of `hypot` without the far-magnitude exit.
function ref_hypot(x::T, y::T) where {T}
    F = word(T)
    xh, xl = HILO(x); yh, yl = HILO(y)
    (isinf(xh) || isinf(yh)) && return F(Inf), zero(F)
    (isnan(xh) || isnan(yh)) && return F(NaN), zero(F)
    signbit(xh) && ((xh, xl) = (-xh, -xl))
    signbit(yh) && ((yh, yl) = (-yh, -yl))
    if DF._less_words(xh, xl, yh, yl)
        xh, xl, yh, yl = yh, yl, xh, xl
    end
    iszero(yh) && return xh, iszero(xl) ? zero(F) : xl
    rh, rl = DF.div_w(yh, yl, xh, xl)
    th, tl = DF.mul_w(rh, rl, rh, rl)
    sh, sl = DF.sqrt_w(DF.add_w(one(F), zero(F), th, tl)...)
    return DF.mul_w(xh, xl, sh, sl)
end

count_bad(f, args...) = count(i -> !f(map(a -> a[i], args)...), eachindex(args[1]))

function arithmetic_agrees(::Type{T}, n) where {T}
    F = word(T)
    xs, ys = operands(T, n)
    ws = words(xs)
    @test count_bad((x, y) -> same(x + y, DF.add_w(HILO(x)..., HILO(y)...)), xs, ys) == 0
    @test count_bad((x, y) -> same(x - y, DF.add_w(HILO(x)..., -HI(y), -LO(y))), xs, ys) == 0
    @test count_bad((x, y) -> same(x * y, DF.mul_w(HILO(x)..., HILO(y)...)), xs, ys) == 0
    @test count_bad((x, y) -> same(x / y, DF.div_w(HILO(x)..., HILO(y)...)), xs, ys) == 0
    @test count_bad((x, y) -> same(x * y, y * x), xs, ys) == 0
    @test count_bad(x -> same(DF.inv_db_db(x), DF.inv_w(HILO(x)...)), xs) == 0
    @test count_bad((x, w) -> same(x + w, ref_add(x, w)), xs, ws) == 0
    @test count_bad((x, w) -> same(x - w, ref_sub(x, w)), xs, ws) == 0
    @test count_bad((x, w) -> same(x * w, ref_mul(x, w)), xs, ws) == 0
    @test count_bad((x, w) -> same(x / w, ref_div(x, w)), xs, ws) == 0
    @test count_bad((x, w) -> same(w + x, ref_add(w, x)), xs, ws) == 0
    @test count_bad((x, w) -> same(w - x, ref_sub(w, x)), xs, ws) == 0
    @test count_bad((x, w) -> same(w * x, DF.mul_w(w, zero(F), HILO(x)...)), xs, ws) == 0
    @test count_bad((x, w) -> same(w / x, DF.div_w(w, zero(F), HILO(x)...)), xs, ws) == 0
    @test count_bad((x, y) -> same(DF.hypot_g(HILO(x)..., HILO(y)...), ref_hypot(x, y)), xs, ys) == 0
    return nothing
end

@testset "guarded operators return the total forms' words: $T" for T in (Double64, Double32)
    arithmetic_agrees(T, 40_000)
end

# The word kernels themselves, for every word type. (The Double16 operators
# take a Float64 route of their own inside a window.)
function kernels_agree(xs::Vector{T}, ys::Vector{T}) where {T}
    bad = count_bad((x, y) -> same(DF.add_g(HILO(x)..., HILO(y)...), DF.add_w(HILO(x)..., HILO(y)...)), xs, ys)
    bad += count_bad((x, y) -> same(DF.mul_g(HILO(x)..., HILO(y)...), DF.mul_w(HILO(x)..., HILO(y)...)), xs, ys)
    bad += count_bad((x, y) -> same(DF.div_g(HILO(x)..., HILO(y)...), DF.div_w(HILO(x)..., HILO(y)...)), xs, ys)
    bad += count_bad(x -> same(DF.inv_g(HILO(x)...), DF.inv_w(HILO(x)...)), xs)
    bad += count_bad((x, y) -> same(DF.dvi_dbfp_db(x, HI(y)), ref_div(x, HI(y))), xs, ys)
    return bad
end

# Numerators near the top of the range against low words near the bottom of
# it, with quotients that leave no residual: where the total form's scaling
# of the operands by 1/4 can round.
function scaled_quotients(::Type{T}, n) where {T}
    F = word(T); p = precision(F)
    least = exponent(floatmin(F)) - p + 1
    xs = T[]; ys = T[]
    for i in 1:n
        k = i % 4
        yh = F(sg() * ldexp(1 + (k < 2 ? rnd() : round(8rnd()) / 8), round(Int, 6rnd() - 3)))
        yl = F(ldexp(round(64rnd() - 32), least + (k % 2 == 0 ? 0 : round(Int, 3p * rnd()))))
        abs(yl) <= eps(yh) / 2 || (yl = zero(F))
        q = F(ldexp(1 + round(16rnd()) / 16, round(Int, 3rnd())))
        xh = F(q * yh * ldexp(one(F), exponent(floatmax(F)) - 4 - round(Int, 2rnd())))
        isfinite(xh) || continue
        xl = k == 3 ? F(ldexp(round(64rnd() - 32), least + round(Int, 2p * rnd()))) : zero(F)
        abs(xl) <= eps(xh) / 2 || (xl = zero(F))
        push!(xs, T(xh, xl)); push!(ys, T(yh, yl))
    end
    return xs, ys
end

@testset "guarded kernels return the total forms' words: $T" for T in (Double64, Double32, Double16)
    @test kernels_agree(operands(T, 40_000)...) == 0
    @test kernels_agree(scaled_quotients(T, 40_000)...) == 0
end

@testset "guarded operators with subnormals flushed: $T" for T in (Double64, Double32)
    xs, ys = operands(T, 20_000)                  # generated before the mode changes
    ws = words(xs)
    F = word(T)
    bad = 0
    set_zero_subnormals(true)
    try
        bad += count_bad((x, y) -> same(x + y, DF.add_w(HILO(x)..., HILO(y)...)), xs, ys)
        bad += count_bad((x, y) -> same(x - y, DF.add_w(HILO(x)..., -HI(y), -LO(y))), xs, ys)
        bad += count_bad((x, y) -> same(x * y, DF.mul_w(HILO(x)..., HILO(y)...)), xs, ys)
        bad += count_bad((x, y) -> same(x / y, DF.div_w(HILO(x)..., HILO(y)...)), xs, ys)
        bad += count_bad(x -> same(DF.inv_db_db(x), DF.inv_w(HILO(x)...)), xs)
        bad += count_bad((x, w) -> same(x * w, ref_mul(x, w)), xs, ws)
        bad += count_bad((x, w) -> same(x / w, ref_div(x, w)), xs, ws)
        bad += count_bad((x, w) -> same(w / x, DF.div_w(w, zero(F), HILO(x)...)), xs, ws)
    finally
        set_zero_subnormals(false)
    end
    @test bad == 0
end

# Operands for the sum where subnormal numbers are flushed: high words within
# 3p binades of the bottom, where the bare core and the total form differ
# without the exit, on both sides of the floor the exit is taken below, with
# near and exact cancellation.
function bottom_operands(::Type{T}, n) where {T}
    F = word(T); p = precision(F); emin = exponent(floatmin(F))
    xs = T[]; ys = T[]
    for i in 1:n
        e = emin + round(Int, (3p + 8) * rnd())
        x = pair(T, e)
        k = i % 5
        y = k == 0 ? pair(T, e + round(Int, 6rnd() - 3)) :
            k == 1 ? pair(T, emin + round(Int, (3p + 8) * rnd())) :
            k == 2 ? T(-HI(x), nextfloat(-LO(x))) :
            k == 3 ? T(-HI(x)) + T(F(ldexp(sg() * (1 + rnd()), e - round(Int, 2p * rnd())))) :
            pair(T, e - round(Int, p * rnd()))
        isfinite(y) || (y = -x)
        push!(xs, x); push!(ys, y)
    end
    return xs, ys
end

@testset "guarded sum near the bottom of the range, flushed or not: $T" for T in (Double64, Double32)
    xs, ys = bottom_operands(T, 200_000)
    add(x, y) = same(DF.add_g(HILO(x)..., HILO(y)...), DF.add_w(HILO(x)..., HILO(y)...))
    sub(x, y) = same(x - y, DF.add_w(HILO(x)..., -HI(y), -LO(y)))
    @test count_bad(add, xs, ys) == 0
    @test count_bad(sub, xs, ys) == 0
    bad = 0
    set_zero_subnormals(true)
    try
        bad += count_bad(add, xs, ys)
        bad += count_bad(add, ys, xs)
        bad += count_bad(sub, xs, ys)
    finally
        set_zero_subnormals(false)
    end
    @test bad == 0
end

@testset "hypot far-magnitude exit" begin
    for T in (Double64, Double32)
        F = word(T); p = precision(F)
        xs = T[]; ys = T[]
        for i in 1:20_000
            x = pair(T, round(Int, 60rnd() - 30))
            # ratios clustered around the threshold of the exit
            y = pair(T, exponent(HI(x)) - cld(3p + 8, 2) - round(Int, 16rnd() - 8))
            push!(xs, x); push!(ys, y)
        end
        @test count_bad((x, y) -> same(DF.hypot_g(HILO(x)..., HILO(y)...), ref_hypot(x, y)), xs, ys) == 0
        @test count_bad((x, y) -> same(DF.hypot_g(HILO(y)..., HILO(x)...), ref_hypot(x, y)), xs, ys) == 0
    end
end

@testset "Double32 through Double64" begin
    exact(f, x) = Double32(f(Double64(x)))
    args = Double32[]
    for i in 1:30_000
        push!(args, pair(Double32, round(Int, (i % 3 == 0 ? 250 : 12) * (rnd() - 0.5))))
    end
    append!(args, specials(Double32))
    for f in (log10, log, log2)
        @test count_bad(x -> same(DF._double32_widened(f, abs(x)), exact(f, abs(x))), args) == 0
    end
    for f in (sin, cos, tan, asinh)
        small = [x for x in args if !(abs(HI(x)) > 64)]
        @test count_bad(x -> same(DF._double32_widened(f, x), exact(f, x)), small) == 0
    end
    ex = [Double32(Float32(-160 + 255rnd())) + Double32(Float32((rnd() - 0.5) * 1e-6)) for _ in 1:20_000]
    append!(ex, specials(Double32))
    @test count_bad(x -> same(DF._double32_widened(exp, x), exact(exp, x)), ex) == 0
    @test count_bad(x -> same(exp(x), exact(exp, x)) || DF._double32_exact(exp, HILO(x)...) !== nothing || HI(x) <= -87, ex) == 0
    # negative zero keeps its sign, and results beyond the Float32 range are as before
    for f in (sin, tan, asinh)
        @test signbit(HI(f(Double32(-0.0f0))))
    end
    @test isinf(exp(Double32(89.0f0)))
    @test same(log(Double32(1.0f0)), (0.0f0, 0.0f0))
    # the widening of a pair with a finite nonzero head
    @test count_bad(x -> !DF._ordinary_bits(HI(x)) || same(DF._double32_widen(x), Double64(x)), args) == 0
    # the nearest pair of a Float64
    vs = [sg() * ldexp(1 + rnd(), round(Int, 100rnd() - 50)) for _ in 1:20_000]
    @test count_bad(v -> same(DF._pair32(v), Double32(v)), vs) == 0
end

@testset "unguarded kernels inside elementary functions" begin
    xs = Double64[]
    for i in 1:20_000
        push!(xs, Double64(0.76rnd() + 0.03) + Double64((rnd() - 0.5) * 1e-17))
    end
    slow(x) = invoke(DF.sincos_circle, Tuple{DoubleFloat{T}} where {T<:Base.IEEEFloat}, x)
    @test count_bad(x -> (a = DF.sincos_circle(x); b = slow(x); same(a[1], b[1]) & same(a[2], b[2])), xs) == 0
    as = Double64[]
    for i in 1:20_000
        push!(as, pair(Double64, round(Int, (i % 2 == 0 ? 2100 : 16) * (rnd() - 0.5))))
    end
    append!(as, specials(Double64))
    append!(as, Double64[0x1p-400, prevfloat(0x1p-400), 0x1p53, prevfloat(0x1p53), -0x1p-400, -0x1p53])
    slow_asinh(x) = invoke(DF._asinh_radical, Tuple{Any}, x)
    @test count_bad(x -> same(DF._asinh_radical(x), slow_asinh(x)), as) == 0
end

# --- quotient and remainder ----------------------------------------------------

function divisions(::Type{T}, n) where {T}
    F = word(T); p = precision(F); E = F === Float64 ? 300 : 30
    xs = T[]; ys = T[]
    int(e) = F(sg() * round(ldexp(1 + rnd(), e)))
    for i in 1:n
        k = i % 10
        y = pair(T, round(Int, (k < 2 ? 2E : 8) * (rnd() - 0.5)))
        x = if k == 0; pair(T, round(Int, 2E * (rnd() - 0.5)))
        elseif k == 1; pair(T, exponent(HI(y)) + round(Int, 4p * rnd() - p ÷ 2))
        elseif k == 2; pair(T, exponent(HI(y)) + round(Int, 20rnd()))
        elseif k == 3; y * T(abs(int(round(Int, (p - 1) * rnd()))))
        elseif k == 4; y * T(abs(int(round(Int, 40rnd())))) + y * T(F(ldexp(sg(), -round(Int, 40rnd()))))
        elseif k == 5; (y = T(int(round(Int, 20rnd()))); T(int(round(Int, (p - 1) * rnd()))) * y)
        elseif k == 6; (y = T(int(round(Int, 12rnd()))); T(int(round(Int, (p - 2) * rnd()))) + T(F(round(ldexp(rnd(), 10)))))
        elseif k == 7; pair(T, exponent(HI(y)) + round(Int, 2p + 12rnd() - 6))
        elseif k == 8; pair(T, exponent(HI(y)) - round(Int, 80rnd()))
        else pair(T, exponent(HI(y)) + round(Int, (F === Float64 ? 200 : 60) * rnd()))
        end
        (isfinite(x) && isfinite(y)) || continue
        push!(xs, x); push!(ys, y)
    end
    sp = T.(F[0, -0.0, Inf, -Inf, NaN, floatmax(F), -floatmax(F), floatmin(F), nextfloat(zero(F)),
              -nextfloat(zero(F)), 1, -1, 2, 3, 0.5, maxintfloat(F), maxintfloat(F) - 1])
    append!(sp, [T(F(2)^49), T(F(2)^49) + 1, T(F(2)^53) - 1, T(ldexp(one(F), 96)) + 1,
                 T(ldexp(one(F), 107)) + 1, T(ldexp(one(F), 107)) - 1, T(ldexp(one(F), 2p - 10)) + 1])
    for u in sp, v in sp
        push!(xs, u); push!(ys, v)
    end
    return xs, ys
end

@testset "quotient and remainder agree with the exact integer division: $T" for T in (Double64, Double32)
    xs, ys = divisions(T, 12_000)
    bad = 0
    for (x, y) in zip(xs, ys)
        for mode in (RoundToZero, RoundDown, RoundUp)
            q, r = DF._quotrem(x, y, mode)
            a, b = divrem(x, y, mode)
            bad += !(same(q, a) & same(r, b))
            bad += !same(q, div(x, y, mode))
            bad += !same(r, last(DF._quotrem_fast(x, y, mode, false)))
        end
        q, r = DF._quotrem(x, y, RoundToZero)
        qd, rd = DF._quotrem(x, y, RoundDown)
        a, b = divrem(x, y)
        bad += !(same(q, a) & same(r, b))
        a, b = fldmod(x, y)
        bad += !(same(qd, a) & same(rd, b))
        bad += !same(r, rem(x, y)) + !same(rd, mod(x, y)) + !same(rd, rem(x, y, RoundDown))
        bad += !same(qd, fld(x, y)) + !same(q, div(x, y))
        bad += !same(first(DF._quotrem(x, y, RoundUp)), cld(x, y))
        bad += !same(last(DF._quotrem(x, y, RoundUp)), rem(x, y, RoundUp))
    end
    @test bad == 0
end

rational(x) = Rational{BigInt}(HI(x)) + Rational{BigInt}(LO(x))
function nearest_remainder(x::T, y::T) where {T}
    (isnan(x) || isnan(y) || isinf(x) || iszero(y)) && return T(NaN)
    isinf(y) && return x
    a, b = rational(x), rational(y)
    r = a - round(a / b, RoundNearest) * b
    return iszero(r) ? copysign(zero(T), x) : T(r)
end

# The device carrier: the generic kernel on Float32 words, compared with the
# exact integer division of the same words. With subnormal numbers flushed,
# as a device may run, the comparison is over the pairs the kernel accepts
# (`_dr_flush_safe`); the others go to the limb kernel as they did before.
@testset "GPUDouble32 quotient and remainder" begin
    xs, ys = divisions(Double32, 40_000)
    for i in 1:40_000                        # around the kernel's lower limit
        e = -149 + round(Int, 80rnd())
        y = pair(Double32, e); x = pair(Double32, e + round(Int, 70rnd() - 10))
        (isfinite(x) && isfinite(y)) || continue
        push!(xs, x); push!(ys, y)
    end
    modes = (RoundToZero, RoundDown, RoundUp)
    ref = [map(m -> DF._quotrem(x, y, m), modes) for (x, y) in zip(xs, ys)]
    gx = GPUDouble32.(xs); gy = GPUDouble32.(ys)
    function mismatches(keep)
        bad = 0
        for i in eachindex(gx)
            x, y = gx[i], gy[i]
            keep(x, y) || continue
            for k in 1:3
                q, r = ref[i][k]
                a, b = divrem(x, y, modes[k])
                bad += !same(HILO(q), HILO(a)) + !same(HILO(r), HILO(b))
                bad += !same(HILO(q), HILO(div(x, y, modes[k])))
            end
            a, b = fldmod(x, y)
            bad += !same(HILO(ref[i][2][1]), HILO(a)) + !same(HILO(ref[i][2][2]), HILO(b))
            bad += !same(HILO(ref[i][1][2]), HILO(rem(x, y))) + !same(HILO(ref[i][2][2]), HILO(mod(x, y)))
            bad += !same(HILO(ref[i][1][1]), HILO(div(x, y))) + !same(HILO(ref[i][2][1]), HILO(fld(x, y)))
            bad += !same(HILO(ref[i][3][1]), HILO(cld(x, y)))
        end
        return bad
    end
    safe(x, y) = DF._dr_flush_safe(x) & DF._dr_flush_safe(y)
    @test mismatches(Returns(true)) == 0
    @test count(i -> safe(gx[i], gy[i]), eachindex(gx)) > length(gx) ÷ 2
    subnormal_tail = GPUDouble32(1f0, nextfloat(0f0))
    bad = 0
    set_zero_subnormals(true)
    try
        @test !DF._dr_flush_safe(subnormal_tail)
        bad = mismatches(safe)
    finally
        set_zero_subnormals(false)
    end
    @test bad == 0
    # the limit itself: a last nonzero word of floatmin * 2^(p-1), and the one below
    edge = ldexp(floatmin(Float32), 23)
    @test DF._dr_flush_safe(GPUDouble32(edge)) && !DF._dr_flush_safe(GPUDouble32(prevfloat(edge)))
    @test DF._dr_flush_safe(GPUDouble32(1f0, edge)) && !DF._dr_flush_safe(GPUDouble32(1f0, prevfloat(edge)))
    @test !DF._dr_flush_safe(GPUDouble32(0f0)) && !DF._dr_flush_safe(GPUDouble32(1f0, nextfloat(0f0)))
end

@testset "rem to the nearest quotient: $T" for T in (Double64, Double32, Double16)
    F = word(T); p = precision(F)
    xs, ys = T === Double16 ? (T[], T[]) : divisions(T, 4_000)
    for i in 1:2_000                              # ties, and operands one step from a tie
        y = T(F(2 * round(ldexp(1 + rnd(), round(Int, (T === Double16 ? 3 : 10) * rnd())))))
        q = T(F(round(ldexp(1 + rnd(), round(Int, (p - 2) * rnd())))))
        (T !== Double16 && i % 3 == 0) && (q = q * T(ldexp(one(F), p + 3)) + T(F(round(8rnd()))))
        x = q * y + T(HI(y) / 2)
        isfinite(x) || continue
        i % 4 == 1 && (x = T(HI(x), nextfloat(LO(x))))
        i % 4 == 2 && (x = T(HI(x), prevfloat(LO(x))))
        push!(xs, sg() < 0 ? -x : x); push!(ys, sg() < 0 ? -y : y)
    end
    for i in 1:2_000
        push!(xs, pair(T, round(Int, 12rnd() - 4))); push!(ys, pair(T, round(Int, 6rnd() - 3)))
    end
    @test count_bad((x, y) -> same(rem(x, y, RoundNearest), nearest_remainder(x, y)), xs, ys) == 0
    @test rem(T(7), T(2), RoundNearest) == T(-1)
    @test rem(T(5), T(2), RoundNearest) == T(1)
    @test rem(T(2.5), T(1), RoundNearest) == T(0.5)
    @test rem(T(3.5), T(1), RoundNearest) == T(-0.5)
end

# Quotients that are integer pairs or next to one, from 2^p up: the second
# and third tiers of `_div_exact`. The low word of the quotient is small,
# large, zero, or half a last place of the high word, and the dividend is
# the exact multiple, one step to either side, or half a divisor beyond.
function integer_quotients(::Type{T}, n) where {T}
    F = word(T); p = precision(F); top = F === Float64 ? 600 : 70
    xs = T[]; ys = T[]
    for i in 1:n
        k = p + round(Int, (i % 3 == 0 ? top : 3p) * rnd())
        hi = F(round(ldexp(1 + rnd(), k)))
        gap = i % 5 == 0 ? 0 : round(Int, p * rnd())
        lo = F(round(ldexp(rnd() - 0.5, max(k - p - gap, 0))))
        i % 7 == 0 && (lo = F(ldexp(sg(), max(k - p - 1, 0))))
        m = F((1, 1, 3, 5, 7, 255)[1 + i % 6])
        y = T(ldexp(m, round(Int, 40 * (rnd() - 0.5))))
        x = (T(hi) + T(lo)) * y
        c = i % 4
        c == 1 && (x = T(HI(x), nextfloat(LO(x))))
        c == 2 && (x = T(HI(x), prevfloat(LO(x))))
        c == 3 && (x = x + y * T(F(0.5)))
        i % 11 == 0 && (y = T(HI(y), F(ldexp(rnd() - 0.5, exponent(HI(y)) - p - round(Int, 20rnd())))))
        (isfinite(x) && isfinite(y)) || continue
        push!(xs, sg() < 0 ? -x : x); push!(ys, sg() < 0 ? -y : y)
    end
    return xs, ys
end

@testset "large integer quotients agree with the exact integer division: $T" for T in (Double64, Double32)
    xs, ys = integer_quotients(T, 20_000)
    bad = 0
    for (x, y) in zip(xs, ys), mode in (RoundToZero, RoundDown, RoundUp)
        bad += !same(first(DF._quotrem(x, y, mode)), div(x, y, mode))
    end
    @test bad == 0
    T === Double32 && @testset "on the carrier, flushed or not" begin
        gx = GPUDouble32.(xs); gy = GPUDouble32.(ys)
        ref = [map(m -> HILO(first(DF._quotrem(x, y, m))), (RoundToZero, RoundDown, RoundUp)) for (x, y) in zip(xs, ys)]
        function mismatches(keep)
            n = 0
            for i in eachindex(gx), (k, mode) in enumerate((RoundToZero, RoundDown, RoundUp))
                keep(gx[i], gy[i]) && (n += !same(ref[i][k], HILO(div(gx[i], gy[i], mode))))
            end
            return n
        end
        @test mismatches(Returns(true)) == 0
        flushed = 0
        set_zero_subnormals(true)
        try
            flushed = mismatches((x, y) -> DF._dr_flush_safe(x) & DF._dr_flush_safe(y))
        finally
            set_zero_subnormals(false)
        end
        @test flushed == 0
    end
end

# Quotients at and above floatmax 2^-2p (2^80 for Float32 words, 2^918 for
# Float64 words), which the kernel declined before and now takes: the word
# kernel for the remainder and for the quotient, on the pair and on the
# carrier. Every third quotient is an integer, the rest are not.
function huge_quotients(::Type{T}, n) where {T}
    F = word(T); p = precision(F)
    qlo, qhi, ylo, yhi = F === Float64 ? (880, 1020, -1000, -100) : (60, 127, -100, 0)
    xs = T[]; ys = T[]
    for i in 1:n
        y = T(F(1 + rnd())) + T(F(rnd() - 0.5)) * T(eps(F)) * T(F((0, 1, 1, ldexp(1.0, -round(Int, p * rnd())))[1 + i % 4]))
        y *= T(ldexp(one(F), ylo + round(Int, (yhi - ylo) * rnd())))
        k = i % 3 == 0 ? T(F(floor(ldexp(1 + rnd(), round(Int, p * rnd()))))) : T(F(1 + rnd())) + T(F(rnd() - 0.5)) * T(eps(F))
        x = k * y
        i % 5 == 1 && (x = T(HI(x), nextfloat(LO(x))))
        i % 5 == 2 && (x = T(HI(x), prevfloat(LO(x))))
        x *= T(ldexp(one(F), qlo + round(Int, (qhi - qlo) * rnd())))
        (isfinite(x) && isfinite(y)) || continue
        push!(xs, sg() < 0 ? -x : x); push!(ys, sg() < 0 ? -y : y)
    end
    return xs, ys
end

@testset "quotients beyond floatmax 2^-2p agree with the exact integer division: $T" for T in (Double64, Double32)
    xs, ys = huge_quotients(T, T === Double64 ? 1_500 : 20_000)
    modes = (RoundToZero, RoundDown, RoundUp)
    ref = [map(m -> map(HILO, DF._quotrem(x, y, m)), modes) for (x, y) in zip(xs, ys)]
    bad = 0
    for i in eachindex(xs), (k, mode) in enumerate(modes)
        x, y = xs[i], ys[i]
        q, r = DF._quotrem_fast_words(x, y, mode, true)
        bad += !(same(ref[i][k][1], HILO(q)) && same(ref[i][k][2], HILO(r)))
        bad += !same(ref[i][k][2], HILO(last(DF._quotrem_fast_words(x, y, mode, false))))
        bad += !same(ref[i][k][1], HILO(DF._div_wide_words(x, y, mode, abs(HI(x)) / abs(HI(y)))))
        bad += !same(ref[i][k][1], HILO(div(x, y, mode)))
    end
    @test bad == 0
    T === Double32 && @testset "on the carrier, flushed or not" begin
        gx = GPUDouble32.(xs); gy = GPUDouble32.(ys)
        function mismatches(keep)
            n = 0
            for i in eachindex(gx), (k, mode) in enumerate(modes)
                keep(gx[i], gy[i]) || continue
                q, r = divrem(gx[i], gy[i], mode)
                n += !(same(ref[i][k][1], HILO(q)) && same(ref[i][k][2], HILO(r)))
                n += !same(ref[i][k][1], HILO(div(gx[i], gy[i], mode)))
            end
            return n
        end
        @test mismatches(Returns(true)) == 0
        flushed = 0
        set_zero_subnormals(true)
        try
            flushed = mismatches((x, y) -> DF._dr_flush_safe(x) & DF._dr_flush_safe(y))
        finally
            set_zero_subnormals(false)
        end
        @test flushed == 0
    end
end

end # module
