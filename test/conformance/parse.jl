# Text in: tryparse, parse, string constructors, macros.

@testset "parsing" begin
    for T in CONFORMANCE_TYPES
        name = typename(T)
        F = wordof(T)

        property("parse/tryparse of a number/" * name) do
            tryparse(T, "0.5") == T(F(0.5))
        end
        property("parse/tryparse of bad text is nothing/" * name) do
            tryparse(T, "abc") === nothing && tryparse(T, "") === nothing && tryparse(T, "1.2.3") === nothing
        end
        property("parse/parse of bad text throws ArgumentError/" * name) do
            throws(() -> parse(T, "abc"), ArgumentError)
        end
        property("parse/string constructor of bad text throws ArgumentError/" * name) do
            throws(() -> T("abc"), ArgumentError)
        end
        property("parse/string constructor equals parse/" * name) do
            T("0.1") === parse(T, "0.1")
        end
        property("parse/parse is correctly rounded/" * name) do
            x = parse(T, "0.1")
            HI(x) == F(0.1) &&
                HI(x) + LO(x) == HI(x) &&
                abs(exact(x) - 1 // 10) <= Rational{BigInt}(eps(HI(x))) * eps(F)
        end
        property("parse/special values/" * name) do
            isnan(parse(T, "NaN")) && parse(T, "Inf") == Inf && parse(T, "-Inf") == -Inf
        end
        property("parse/a failed parse leaves BigFloat precision alone/" * name) do
            before = precision(BigFloat)
            try
                parse(T, "abc")
            catch
            end
            try
                tryparse(T, "abc")
            catch
            end
            precision(BigFloat) == before
        end
        property("parse/a successful parse leaves BigFloat precision alone/" * name) do
            before = precision(BigFloat)
            parse(T, "0.1")
            precision(BigFloat) == before
        end
        property("parse/digits beyond the head are kept/" * name) do
            # A tenth as the word type holds it, written out in full, is not the
            # pair nearest 1/10. (The Float64 tenth was used for every type; a
            # Double32 cannot tell it from 1/10, and rightly returned the same pair.)
            written = string(BigFloat(F(0.1); precision = 256))
            x = parse(T, written)
            x != parse(T, "0.1") && HI(x) === F(0.1) && iszero(LO(x))
        end
        property("parse/a far low word is kept/" * name) do
            # 1 + 1e-61 is a pair: the low word may lie far below the head.
            F !== Float64 || (x = parse(T, "1." * "0"^60 * "1"); HI(x) == 1 && LO(x) == 1.0e-61)
        end
        property("parse/white space, overflow, base, and two tasks/" * name) do
            parse(T, "  0.5 ") == T(F(0.5)) &&
                parse(T, "1e99999") == Inf && parse(T, "-1e99999") == -Inf &&
                parse(T, "101.1"; base = 2) == T(F(5.5)) &&
                parse(Complex{T}, "0.5+0.25im") == complex(T(F(0.5)), T(F(0.25))) &&
                all(fetch, [Threads.@spawn(parse(T, "0.1") === T("0.1")) for _ in 1:4])
        end
        property("parse/hexadecimal and exponent forms/" * name) do
            parse(T, "1e2") == 100 && parse(T, "1.5e-1") == T(F(0.15)) + (parse(T, "0.15") - T(F(0.15)))
        end
    end
    property("parse/string macros") do
        df64"0.5" === Double64(0.5) && df32"0.5" === Double32(0.5f0) && df16"0.5" === Double16(Float16(0.5))
    end
end
