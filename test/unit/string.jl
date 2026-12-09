@testset "string" begin
    @test string(Double64(2)) == "2.0"
    @test string(Double64(-0.0)) == "-0.0"
    @test string(Double64(1 // 100_000)) == "0.00001"
    @test length(filter(isdigit, string(Double32(1) / 3))) <= 17
    @test stringtyped(Double64(pi)) == "Double64(3.141592653589793, 1.2246467991473532e-16)"
    @test stringtyped(ComplexDF64(1.0, 1.0)) == "ComplexDF64(Double64(1.0, 0.0), Double64(1.0, 0.0))"
end

@testset "display and Printf $T" for (T, prefix) in ((Double16, "df16"), (Double32, "df32"), (Double64, "df64"))
    x = T(1) / 3
    @test repr(x) == string(prefix, '"', string(x), '"')
    @test repr([x]) == string(T, '[', string(x), ']')
    @test sprint(show, MIME"text/plain"(), x) == string(x)
    @test sprint(show, x; context = :compact => true) == "0.333333"
    @test occursin("0.333333", sprint(show, MIME"text/plain"(), [x]))
    @test occursin("0.333333", sprint(show, MIME"text/plain"(), fill(x, 2, 2)))
    @test sprint(showtyped, x) == stringtyped(x)

    for z in (Complex(x, -x), Complex(T(-0.0), T(-0.0)), Complex(T(Inf), T(-Inf)))
        @test isequal(Core.eval(@__MODULE__, Meta.parse(repr(z))), z)
        @test isequal(Core.eval(@__MODULE__, Meta.parse(stringtyped(z))), z)
        @test sprint(showtyped, z) == stringtyped(z)
        @test isequal(parse(typeof(z), string(z)), z)
    end

    for fmt in ("%.30f", "%.22e", "%.18g", "%a")
        spec = Printf.Format(fmt)
        @test Printf.format(spec, x) == Printf.format(spec, BigFloat(x))
    end
    word = typeof(HI(x))(0.1)
    full = @sprintf("%.30f", T(word))
    @test setprecision(() -> @sprintf("%.30f", T(word)), BigFloat, 8) == full
end

@testset "Rounding interval decimal formatting" begin
    rng = MersenneTwister(2861)
    for T in (Double16, Double32, Double64)
        F = typeof(HI(one(T)))
        for h in (F(0.1), prevfloat(one(F)), one(F), nextfloat(one(F)), F(10), F(100))
            for lo in (eps(h) / F(4), -eps(h) / F(4), eps(h) / F(2), -eps(h) / F(2))
                for s in (one(F), -one(F))
                    x = T(s * h, s * lo)
                    @test isequal(parse(T, string(x)), x)
                end
            end
        end
        # Sample near-unit, large and small heads, including pairs with
        # exponent gaps that require the general formatter.
        for _ in 1:512
            hi = ldexp(F(1 + rand(rng)), rand(rng, -12:12))
            lo = F(eps(hi) * ldexp(rand(rng) - 0.5, -rand(rng, 0:40)))
            x = rand(rng, Bool) ? T(hi, lo) : T(-hi, -lo)
            @test isequal(parse(T, string(x)), x)
        end
        hi = F(2)
        lo = -eps(hi) / F(8)
        @test DoubleFloats._ryu_digits(hi, lo) !== nothing
        for x in (T(floatmax(F)), T(floatmin(F)), T(-zero(F)), T(Inf), T(-Inf), T(NaN))
            @test isequal(parse(T, string(x)), x)
        end
    end
end
