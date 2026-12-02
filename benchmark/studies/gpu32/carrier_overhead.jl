include("words.jl")
using CUDA
struct A32 <: AbstractFloat; hi::Float32; lo::Float32; end
@inline w(x::A32) = (x.hi, x.lo)
@inline Base.:+(x::A32, y::A32) = A32(add_w2(w(x), w(y))...)
@inline Base.:*(x::A32, y::A32) = A32(mul_w(w(x), w(y))...)
Base.one(x::A32) = A32(1f0, 0f0)
M = 1 << 22
a32 = CUDA.rand(Float32, M) .* 1.5f0 .- 0.75f0
base = Array(map(x -> add_core(x, 0f0, x * 1f-8, 0f0), a32)); ga = CuArray([A32(z...) for z in base]); gt = CuArray(base)
h(x) = (y = one(x); for i in 1:64; y = y * x + one(x); end; y)
s(x) = (y = x; for i in 1:64; y = y + x; end; y); m(x) = (y = x; for i in 1:64; y = y * x; end; y)
ht(r) = (y = (1f0, 0f0); for i in 1:64; y = add_w2(mul_w(y, r), (1f0, 0f0)); end; y)
st(r) = (y = r; for i in 1:64; y = add_w2(y, r); end; y); mt(r) = (y = r; for i in 1:64; y = mul_w(y, r); end; y)
tput(f, a) = (out = f.(a); CUDA.@sync f.(a); round(M / minimum(CUDA.@elapsed(CUDA.@sync(out .= f.(a))) for _ in 1:15) / 1e9, digits = 2))
for (n, f, g) in (("horner", h, ht), ("add", s, st), ("mul", m, mt)); println(n, ": carrier ", tput(f, ga), "  tuples ", tput(g, gt)); end
ca = Array(ga)[1:1<<16]; ct = base[1:1<<16]
cpu(f, a) = (b = f.(a); round(length(a) / minimum(@elapsed(b .= f.(a)) for _ in 1:9) / 1e6, digits = 2))
for (n, f, g) in (("horner", h, ht), ("add", s, st), ("mul", m, mt)); println("CPU ", n, ": carrier ", cpu(f, ca), "  tuples ", cpu(g, ct)); end
