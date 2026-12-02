include("words.jl")
using CUDA, Random
abstract type Car <: AbstractFloat end
struct A32 <: Car; hi::Float32; lo::Float32; end   # all select
struct B32 <: Car; hi::Float32; lo::Float32; end   # core, branch to noinline total
struct C32 <: Car; hi::Float32; lo::Float32; end   # core, branch to inline total
@inline w(x::Car) = (x.hi, x.lo)
@inline ord(z) = (abs(z[1]) > 0f0) & (abs(z[1]) < Inf32)
@noinline add_cold(x, y) = add_w2(x, y); @noinline mul_cold(x, y) = mul_w(x, y); @noinline div_cold(x, y) = div_w(x, y)
@inline Base.:+(x::A32, y::A32) = A32(add_w2(w(x), w(y))...)
@inline Base.:*(x::A32, y::A32) = A32(mul_w(w(x), w(y))...)
@inline Base.:/(x::A32, y::A32) = A32(div_w(w(x), w(y))...)
@inline Base.:+(x::B32, y::B32) = (z = add_core(w(x)..., w(y)...); ord(z) ? B32(z...) : B32(add_cold(w(x), w(y))...))
@inline Base.:*(x::B32, y::B32) = (z = mul_core(w(x)..., w(y)...); ord(z) ? B32(z...) : B32(mul_cold(w(x), w(y))...))
@inline Base.:/(x::B32, y::B32) = (z = div_core(w(x)..., w(y)...); ord(z) ? B32(z...) : B32(div_cold(w(x), w(y))...))
@inline Base.:+(x::C32, y::C32) = (z = add_core(w(x)..., w(y)...); ord(z) ? C32(z...) : C32(add_w2(w(x), w(y))...))
@inline Base.:*(x::C32, y::C32) = (z = mul_core(w(x)..., w(y)...); ord(z) ? C32(z...) : C32(mul_w(w(x), w(y))...))
@inline Base.:/(x::C32, y::C32) = (z = div_core(w(x)..., w(y)...); ord(z) ? C32(z...) : C32(div_w(w(x), w(y))...))
Base.one(x::P) where {P<:Car} = P(1f0, 0f0)
rng = Xoshiro(3); N = 1 << 20
mkp(e) = (h = ldexp(1f0 + rand(rng, Float32), rand(rng, e)) * rand(rng, (-1f0, 1f0)); l = ldexp(rand(rng, Float32) - 0.5f0, exponent(h) - 24); s = h + l; (s, l - (s - h)))
sp = [(0f0,0f0), (-0f0,0f0), (1f0,0f0), (-1f0,0f0), (Inf32,0f0), (-Inf32,0f0), (NaN32,0f0), (floatmax(Float32),0f0), (-floatmax(Float32),0f0), (floatmax(Float32), prevfloat(Float32(0x1p103))), (1f0, Float32(0x1p-149))]
a = vcat([mkp(-90:127) for _ in 1:N], [x for x in sp for y in sp]); b = vcat([mkp(-90:127) for _ in 1:N], [y for x in sp for y in sp])
b[1:1000] .= map(p -> (-p[1], -p[2] * 0.5f0), a[1:1000]); b[1001:2000] .= map(p -> (-p[1], -p[2]), a[1001:2000])
for (n, f) in (("+", +), ("*", *), ("/", /))
    ra = map((x, y) -> w(f(A32(x...), A32(y...))), a, b)
    for P in (B32, C32)
        pa = [P(x...) for x in a]; pb = [P(x...) for x in b]
        rb = map(w, map(f, pa, pb)); gb = map(w, Array(map(f, CuArray(pa), CuArray(pb))))
        dif = findall(i -> rb[i] !== gb[i], eachindex(rb))
        println(n, " ", P, ": same as all-select ", count(ra .=== rb), "/", length(a), "  CPU==GPU ", count(rb .=== gb), "  differing all NaN: ", all(i -> isnan(rb[i][1]) & isnan(gb[i][1]), dif))
    end
end
M = 1 << 22
a32 = CUDA.rand(Float32, M) .* 1.5f0 .- 0.75f0
const base = Array(map(x -> add_core(x, 0f0, x * 1f-8, 0f0), a32))
mk(::Type{P}) where {P} = CuArray([P(z...) for z in base])
h(x) = (y = one(x); for i in 1:64; y = y * x + one(x); end; y)
m(x) = (y = x; for i in 1:64; y = y * x; end; y); s(x) = (y = x; for i in 1:64; y = y + x; end; y)
d(x) = (y = x; for i in 1:16; y = x / (y + one(x)); end; y)
tput(f, a) = (out = f.(a); CUDA.@sync f.(a); round(M / minimum(CUDA.@elapsed(CUDA.@sync(out .= f.(a))) for _ in 1:9) / 1e9, digits = 1))
cpu(f, a) = (b = f.(a); round(length(a) / minimum(@elapsed(b .= f.(a)) for _ in 1:7) / 1e6, digits = 2))
for P in (A32, B32, C32)
    g = mk(P); c = Array(g)[1:1<<16]
    println(P, " GPU 1e9/s: horner ", tput(h, g), " mul ", tput(m, g), " add ", tput(s, g), " div ", tput(d, g), "   CPU 1e6/s: horner ", cpu(h, c), " mul ", cpu(m, c), " add ", cpu(s, c), " div ", cpu(d, c))
end
# one cold lane in 32
cz = [i % 32 == 0 ? (0f0, 0f0) : base[i] for i in 1:M]; gz = CuArray([C32(z...) for z in cz]); gb = CuArray([B32(z...) for z in cz]); ga = CuArray([A32(z...) for z in cz])
println("one zero lane per 32, mul chain: all-select ", tput(m, ga), " noinline ", tput(m, gb), " inline ", tput(m, gz))
