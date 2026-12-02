# The public wrappers preserve Base's domain behavior, and every real
# result has a normalized pair or a special head with a zero low word.
total_storage(x) = isfinite(HI(x)) ? DoubleFloats.isnormalized(x) : LO(x) === zero(LO(x))

function total_result(z, want::AbstractFloat)
    total_storage(z) || return false
    return isnan(want) ? isnan(HI(z)) : HI(z) === want
end

total_result(z, want::Rational{BigInt}, negative_zero::Bool) =
    total_storage(z) && acceptable(z, want, negative_zero)

@testset "remaining total arithmetic" begin
    for T in CONFORMANCE_TYPES
        F = wordof(T)
        inputs = vcat(arithgrid(T), T[F(-0.5), nextfloat(zero(F)), -nextfloat(zero(F))])
        finite = filter(isfinite, inputs)
        for (name, op, reference) in (("square", square, r -> r^2), ("cube", cube, r -> r^3),
                ("inv", inv, inv), ("sqrt", sqrt, sqrt), ("cbrt", cbrt, cbrt))
            @testset "$name/$T" begin
                for x in inputs
                    h = HI(x)
                    if op === sqrt && h < 0
                        @test_throws DomainError op(x)
                    elseif !isfinite(h) || iszero(h)
                        want = op === square ? h * h : op === cube ? h * h * h : F(op(h))
                        @test total_result(op(x), want)
                    else
                        r = exact(x)
                        w = op === square ? h * h : op === cube ? h * h * h : F(op(h))
                        want = op in (sqrt, cbrt) ? Rational{BigInt}(reference(BigFloat(r; precision = 256))) : reference(r)
                        @test total_result(op(x), want, signbit(w))
                    end
                end
            end
        end
        @testset "hypot/$T" begin
            for a in inputs, b in inputs
                x, y = HI(a), HI(b)
                if !isfinite(x) || !isfinite(y)
                    @test total_result(hypot(a, b), F(hypot(x, y)))
                else
                    want = Rational{BigInt}(sqrt(BigFloat(exact(a)^2 + exact(b)^2; precision = 256)))
                    @test total_result(hypot(a, b), want, false)
                end
            end
        end
        @testset "ldexp and frexp/$T" begin
            for x in inputs
                h = HI(x)
                y, exp = frexp(x)
                if isfinite(h) && !iszero(h)
                    @test 1//2 <= abs(exact(y)) < 1
                    @test total_result(ldexp(y, exp), exact(x), signbit(h))
                else
                    @test exp == 0 && total_result(y, h)
                end
                for k in (-2 * precision(F), -1, 0, 1, 2 * precision(F))
                    if isfinite(h)
                        @test total_result(ldexp(x, k), exact(x) * (big(2) // 1)^k, signbit(h))
                    else
                        @test total_result(ldexp(x, k), h)
                    end
                end
            end
            # A remote opposing word can underflow when scaled into the
            # mantissa. In that case the rounded mantissa uses the next binade.
            h = ldexp(one(F), exponent(floatmax(F)) - 1)
            x = T(h, -nextfloat(zero(F)))
            m, e = frexp(x)
            @test 1//2 <= abs(exact(m)) < 1
            @test total_result(ldexp(m, e), exact(x), false)
        end
        @testset "integer powers/$T" begin
            for x in finite, n in (-5, -2, -1, 0, 1, 2, 3, 5)
                h = HI(x)
                if iszero(h)
                    # The sign of a zero base survives exactly odd powers.
                    magnitude = n < 0 ? F(Inf) : n == 0 ? one(F) : zero(F)
                    want = copysign(magnitude, isodd(n) ? h : one(F))
                    @test total_result(x^n, want)
                else
                    @test total_result(x^n, exact(x)^n, signbit(h) && isodd(n))
                end
            end
            @test total_result(T(2)^typemin(Int), zero(F))
            @test total_result(T(-1)^typemin(Int), one(F))
            @test total_result(T(-1)^typemax(Int), -one(F))
        end
        @testset "fused multiply-add/$T" begin
            for x in inputs, y in reverse(inputs), z in (T(-1), T(0), T(1), T(Inf))
                a, b, c = HI(x), HI(y), HI(z)
                if isfinite(a) && isfinite(b) && isfinite(c)
                    want = exact(x) * exact(y) + exact(z)
                    @test total_result(fma(x, y, z), want, signbit(fma(a, b, c)))
                else
                    @test total_result(fma(x, y, z), fma(a, b, c))
                end
            end
            a = T(floatmax(F))
            @test total_result(fma(a, T(2), -a), Rational{BigInt}(floatmax(F)), false)
        end
    end
end
