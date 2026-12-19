@testset "Compatibility aliases" begin
    T = Double64
    @test isequal(HILO(@test_deprecated nan(T)), (NaN, 0.0))
    @test HILO(@test_deprecated inf(T)) === (Inf, 0.0)
    @test HILO(@test_deprecated posinf(T)) === (Inf, 0.0)
    @test HILO(@test_deprecated neginf(T)) === (-Inf, 0.0)
    @test (@test_deprecated isposinf(T(Inf))) === true
    @test (@test_deprecated isneginf(T(-Inf))) === true
    @test (@test_deprecated DoubleFloats.normalize(T(3), T(4))) == DoubleFloats._unit_pair(T(3), T(4))
    redirect_stdout(devnull) do
        @test (@test_deprecated showall(T(2))) === nothing
    end
    for (name, expected) in ((Symbol("@via_df32"), Float32[4, 9]), (Symbol("@via_df64"), Float64[4, 9]))
        call = Expr(:macrocall, name, LineNumberNode(0), :square, :([2, 3]))
        lowered = @test_deprecated macroexpand(@__MODULE__, call)
        @test Core.eval(@__MODULE__, lowered) == expected
    end
    for name in (:⊕, :⊖, :⊗, :⊘)
        @test isdefined(DoubleFloats, name) && !Base.isexported(DoubleFloats, name)
        @static if isdefined(Base, :ispublic)
            @test Base.ispublic(DoubleFloats, name)
        end
    end
end
