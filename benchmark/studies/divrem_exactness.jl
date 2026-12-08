# Compare rem and div on random pairs with a 600-bit exact reference.
# Run with: julia --project=<env with DoubleFloats> benchmark/studies/divrem_exactness.jl
using DoubleFloats, Random
rng=MersenneTwister(3); setprecision(BigFloat,600)
function test(T,lo,hi,ylo,yhi)
  bad_rem=0; bad_div=0; n=2000; worst=0.0
  for _ in 1:n
    F = T===Double64 ? Float64 : Float32
    x=T(F(lo+(hi-lo)*rand(rng)))+T(F(lo+(hi-lo)*rand(rng)))*T(2.0^-(T===Double64 ? 56 : 27))
    y=T(F(ylo+(yhi-ylo)*rand(rng)))+T(F(ylo+(yhi-ylo)*rand(rng)))*T(2.0^-(T===Double64 ? 56 : 27))
    bx=BigFloat(HI(x))+BigFloat(LO(x)); by=BigFloat(HI(y))+BigFloat(LO(y))
    q=trunc(bx/by); r=bx-q*by      # exact: precision 600 holds the product
    ref_r=r; ref_q=q
    rr=BigFloat(HI(rem(x,y)))+BigFloat(LO(rem(x,y))); dq=div(x,y); qq=BigFloat(HI(dq))+BigFloat(LO(dq))
    rr==ref_r || (bad_rem+=1; worst=max(worst,Float64(abs(rr-ref_r)/abs(by))))
    qq==ref_q || (bad_div+=1)
  end
  println(T," x in ($lo,$hi) y in ($ylo,$yhi): rem differs from exact in $bad_rem/$n (worst error/|y| $worst); div differs in $bad_div/$n")
end
HI(x)=DoubleFloats.HI(x); LO(x)=DoubleFloats.LO(x)
test(Double64,0.5,20,0.5,2); test(Double64,1e3,1e6,0.5,2); test(Double64,1e15,1e18,0.5,2); test(Double32,0.5,20,0.5,2); test(Double32,1e3,1e6,0.5,2)
