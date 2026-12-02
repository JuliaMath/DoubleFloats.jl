# Error-free transformations on words: each identity is exact inside the
# range its docstring states. Included twice: in the test process, where
# subnormal numbers exist, and in a child process that flushes them to zero
# (see test/eft32.jl). `FLUSHED` says which.

using DoubleFloats: two_sum_, two_sum_ord_, two_diff_, two_hilo_sum_, two_prod_

include("fixtures.jl")

function eftcases(::Type{F}, flushed::Bool) where {F}
    p = precision(F)
    emax = exponent(floatmax(F))
    emin = exponent(floatmin(F))
    g = SplitMix64(0xef7 + sizeof(F))
    least = flushed ? emin + p - 1 : emin             # least exponent of a sum operand
    @testset "sums $F" begin
        bad = 0
        for _ in 1:20_000
            ea = least + Int(next!(g) % (emax - 2 - least))
            eb = max(least, ea - Int(next!(g) % (2p + 4)))
            a, b = randword(g, F, ea), randword(g, F, eb)
            isodd(next!(g)) && ((a, b) = (b, a))
            want = exactword(a) + exactword(b)
            for f in (two_sum_, two_sum_ord_)
                s, e = f(a, b)
                (s === a + b && exactword(s) + exactword(e) == want) || (bad += 1)
            end
            s, e = two_diff_(a, b)
            exactword(s) + exactword(e) == exactword(a) - exactword(b) || (bad += 1)
            hi, lo = abs(a) >= abs(b) ? (a, b) : (b, a)
            s, e = two_hilo_sum_(hi, lo)
            exactword(s) + exactword(e) == want || (bad += 1)
        end
        @test bad == 0
    end
    @testset "sums at the top of the range $F" begin
        bad = 0
        for _ in 1:20_000
            a = randword(g, F, emax - Int(next!(g) % 3))
            b = randword(g, F, emax - Int(next!(g) % 6))
            isfinite(a + b) || continue
            s, e = two_sum_ord_(a, b)
            (isfinite(e) && exactword(s) + exactword(e) == exactword(a) + exactword(b)) || (bad += 1)
        end
        @test bad == 0
        # The case that defeats the unordered form: s - a overflows.
        a, b = -prevfloat(floatmax(F) / 5), floatmax(F)
        s, e = two_sum_ord_(a, b)
        @test isfinite(s) && exactword(s) + exactword(e) == exactword(a) + exactword(b)
    end
    @testset "products $F" begin
        # |a * b| at or above the stated threshold: floatmin * 2^(p+1), or
        # floatmin * 2^(2p) when flushing.
        low = emin + (flushed ? 2p : p + 1)
        bad = 0
        for _ in 1:20_000
            total = low + Int(next!(g) % (emax - 1 - low))          # exponent of the product, at least
            ea = max(emin, min(emax - 1, emin + Int(next!(g) % (emax - emin))))
            eb = total - ea
            emin <= eb < emax || continue
            a, b = randword(g, F, ea), randword(g, F, eb)
            q, e = two_prod_(a, b)
            isfinite(q) || continue
            exactword(q) + exactword(e) == exactword(a) * exactword(b) || (bad += 1)
        end
        @test bad == 0
    end
    return nothing
end

@testset "error-free transformations, $(FLUSHED ? "subnormals flushed" : "gradual underflow")" begin
    for F in (Float32, Float64, Float16)
        eftcases(F, FLUSHED)
    end
end
