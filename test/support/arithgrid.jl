function arithgrid(::Type{DoubleFloat{F}}) where {F}
    T = DoubleFloat{F}
    p = precision(F)
    g = SplitMix64(0xa417 + sizeof(F))
    emax = exponent(floatmax(F))
    rnd(e) = (h = ldexp(F(1 + unitfloat!(g)), e) * (isodd(next!(g)) ? 1 : -1);
              l = ldexp(F(unitfloat!(g) - 0.5), e - p - Int(next!(g) % 3)) * (next!(g) % 5 == 0 ? 0 : 1);
              isfinite(h + l) ? T(h, l) : T(prevfloat(floatmax(F))))
    xs = T[T(F(0)), T(F(-0.0)), T(F(1)), T(F(-1)), T(F(Inf)), T(F(-Inf)), T(F(NaN)),
           T(floatmax(F)), T(-floatmax(F)), floatmax(T), -floatmax(T), T(floatmin(F)), T(F(2)), T(F(0.5)), T(F(3)) / 7]
    for e in (emax, emax, emax, emax - 1, emax - 1, emax - 2, emax - 3, fld(emax, 2), fld(emax, 2) + 1, fld(emax, 2) - 1,
              -fld(emax, 2), 0, 0, 1, -1, 5, -7)
        push!(xs, rnd(e))
    end
    return xs
end
