include("words.jl")
using Random
setprecision(BigFloat, 600)
ex(p) = big(p[1]) + big(p[2])
const U = big(2.0)^-46; const B = big(2.0)^128 - big(2.0)^103; const fm = floatmax(T)
norm(h, l) = (s = h + l; (s, l - (s - h)))
isnorm(p) = !isfinite(p[1]) || (p[1] + p[2] == p[1] && (iszero(p[2]) || abs(p[2]) <= eps(p[1]) / 2))
rng = Xoshiro(11)
function rp(e)   # random normalized pair with head exponent e
    h = ldexp(1f0 + rand(rng, T), e) * rand(rng, (-1f0, 1f0))
    k = rand(rng, (24, 24, 24, 25, 30, 40, 60))
    l = ldexp(rand(rng, T) - 0.5f0, e - k + 1); rand(rng) < 0.1 && (l = 0f0)
    p = norm(h, l); isfinite(p[1]) ? p : (fm, 0f0)
end
function check(name, f, ref, exps; N = 400_000, C = 4)
    nan = 0; cls = 0; worst = big(0.0); wx = nothing; nn = 0; n = 0
    for _ in 1:N
        x = rp(rand(rng, exps)); y = rp(rand(rng, exps))
        z = f(x, y); r = ref(ex(x), ex(y)); n += 1
        if isnan(z[1]); nan += 1; continue; end
        if abs(r) >= B * (1 + 8U)
            (isinf(z[1]) && signbit(z[1]) == (r < 0)) || (cls += 1)
        elseif abs(r) > B * (1 - 8U)
            continue                                  # either class admitted at the plateau edge
        elseif isinf(z[1])
            cls += 1
        elseif abs(r) >= big(2.0)^-100
            isnorm(z) || (nn += 1)
            e = abs(ex(z) - r) / abs(r) / U
            e > worst && (worst = e; wx = (x, y))
        end
    end
    println(rpad(name, 26), "n=", n, " NaN=", nan, " wrong class=", cls, " not normalized=", nn, " max err=", round(Float64(worst), digits = 3), worst > C ? "  at $(wx)" : "")
end
top = 120:127; mid = -20:20; wide = -60:60
check("add top binade", add_w, +, top); check("add mid", add_w, +, mid); check("add wide", add_w, +, wide)
check("sub top", (x, y) -> add_w2(x, (-y[1], -y[2])), -, top)
check("mul top x unit", mul_w, *, (-3:3..., 120:127...)); check("mul mid", mul_w, *, mid); check("mul to overflow", mul_w, *, 60:67)
check("div top", div_w, /, (-3:3..., 120:127...)); check("div mid", div_w, /, mid); check("div to overflow", div_w, /, (-66:-60..., 60:66...))
# cases from the audit
println("G-4 ", mul_w((fm, -5.07f30), (fm, 0f0)), "  G-5 ", add_w2((-6.634221f37, 2.9f-11), (fm, 0f0)))
# specials
sp = [(0f0,0f0), (-0f0,0f0), (1f0,0f0), (-1f0,0f0), (T(Inf),0f0), (T(-Inf),0f0), (T(NaN),0f0), (fm,0f0), (-fm,0f0), (fm, prevfloat(Float32(0x1p103))), (floatmin(T),0f0), (1f0, Float32(0x1p-149)), (1f0, -Float32(0x1p-149))]
badsp = 0
for x in sp, y in sp, (f, g) in ((add_w, +), (mul_w, *), (div_w, /))
    z = f(x, y); bx(p) = iszero(p[1]) ? big(p[1]) : ex(p); r = try g(bx(x), bx(y)) catch; big(NaN) end
    okc = isnan(r) ? isnan(z[1]) : isinf(r) ? (z[1] == T(r)) : abs(r) >= B ? isinf(z[1]) : iszero(r) ? (iszero(z[1]) && signbit(z[1]) == signbit(r)) : (isfinite(z[1]) && (abs(r) < big(2.0)^-100 || abs(ex(z) - r) <= 4U * abs(r)))
    okc || (global badsp += 1; badsp <= 8 && println("  special ", nameof(g), x, y, " -> ", z, " want ", Float64(r)))
end
println("specials wrong: ", badsp, " of ", 3length(sp)^2)
println("exact tails: ", add_w2((fm, Float32(0x1p-149)), (-fm, Float32(0x1p-149))), " ", add_w2((1f0, Float32(0x1p-149)), (-1f0, Float32(0x1p-140))))
# rounding
function rcheck(name, f, ref; N = 400_000)
    bad = 0; nn = 0; first = nothing
    for i in 1:N
        m = i % 4
        x = if m == 0; norm(T(rand(rng, -2^30:2^30)) * rand(rng, (1f0, 64f0, 4096f0)), (rand(rng, T) - 0.5f0) * rand(rng, (1f0, 2f0, 60f0)))
        elseif m == 1; norm(T(rand(rng, -5000:5000)) + rand(rng, (0f0, 0.5f0, -0.5f0, 0.25f0)), ldexp(rand(rng, T) - 0.5f0, -rand(rng, 26:60)) * rand(rng, (0f0, 1f0)))
        elseif m == 2; norm(T(rand(rng, -2^26:2^26)), rand(rng, (0.5f0, -0.5f0, 1.5f0, -1.5f0, 0.25f0, 0f0)))
        else rp(rand(rng, -5:40)) end
        z = f(x); r = ref(ex(x))
        isnorm(z) || (nn += 1)
        ex(z) == r || (bad += 1; first === nothing && (first = (x, z)))
    end
    println(rpad(name, 8), "wrong=", bad, " not normalized=", nn, first === nothing ? "" : "  e.g. $first")
end
rcheck("floor", floor_w, floor); rcheck("ceil", ceil_w, ceil); rcheck("trunc", trunc_w, trunc); rcheck("round", round_w, x -> round(x, RoundNearest))
println("audit case trunc: ", trunc_w((6.18011264f8, -0.863f0)), "  round(2.5)=", round_w((2.5f0, 0f0)), " round(2.5+)=", round_w((2.5f0, 1f-20)), " zeros ", floor_w((-0f0, 0f0)), round_w((-0.3f0, 0f0)))
# flush-to-zero emulation
function band(lo, hi; N = 200_000)
    w = big(0.0)
    for _ in 1:N
        e = rand(rng, lo:hi); ea = rand(rng, -60:20)
        x = rp(ea); y = rp(e - ea)
        z = mul_w(x, y); r = ex(x) * ex(y)
        (iszero(r) || !isfinite(z[1])) && continue
        w = max(w, abs(ex(z) - r) / abs(r) / U)
    end
    round(Float64(w), sigdigits = 4)
end
for ftz in (false, true)
    set_zero_subnormals(ftz)
    println("flush=", ftz, "  mul err, result exponent in [-60,-40]: ", band(-60, -40), "  [-76,-62]: ", band(-76, -62), "  [-100,-80]: ", band(-100, -80), "  [-125,-104]: ", band(-125, -104))
end
set_zero_subnormals(false)

function aband(lo, hi; N = 200_000)
    w = big(0.0)
    for _ in 1:N
        e = rand(rng, lo:hi); x = rp(e); y = rp(e - rand(rng, 0:3))
        z = add_w2(x, y); r = ex(x) + ex(y)
        (iszero(r) || abs(r) < big(2.0)^(lo-2)) && continue
        w = max(w, abs(ex(z) - r) / abs(r) / U)
    end
    round(Float64(w), sigdigits = 4)
end
set_zero_subnormals(true)
println("flush=true add err, head exponent [-70,-60]: ", aband(-70,-60), " [-77,-72]: ", aband(-77,-72), " [-100,-80]: ", aband(-100,-80))
set_zero_subnormals(false)
println("flush=false add err [-100,-80]: ", aband(-100,-80), " [-125,-104]: ", aband(-125,-104))
println("zeros: floor(-0)=", floor_w((-0f0,0f0)), " ceil(-0.5)=", ceil_w((-0.5f0,0f0)), " round(-0.3)=", round_w((-0.3f0,0f0)), " trunc(-0.7)=", trunc_w((-0.7f0,0f0)))
