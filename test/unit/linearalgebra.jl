using GenericLinearAlgebra, GenericSchur

@testset "linear algebra" begin
    @test DoubleFloats.issquare(reshape(rand(Double32, 3*3), 3, 3))

    # issue #77: exp of a defective (non-diagonalizable) matrix.
    # formerly threw "matrix is not diagonalizable"; the scaling-and-squaring
    # implementation handles it: exp([1 0; 1 1]) == e .* [1 0; 1 1]
    M = Double64.([1 0; 1 1])
    @test maximum(abs.(exp(M) - Double64(ℯ) .* M)) < Double64(2.0)^-90
    M = Complex{Double64}.([1 0; 1 1])
    @test maximum(abs.(exp(M) - Complex{Double64}(ℯ) .* M)) < Double64(2.0)^-90

    # Matrix functions should use one paired eigendecomposition and solve on
    # the right, rather than a separate eigenvalue solve and explicit inverse.
    M = Double64.([1.0 2.0; 3.0 4.0])
    @test isapprox(Float64.(exp(M)), exp([1.0 2.0; 3.0 4.0]), rtol = 1e-13)
    @test isapprox(Float64.(sin(M)), sin([1.0 2.0; 3.0 4.0]), rtol = 1e-13)
    sinM, cosM = sincos(M)
    @test sinM == sin(M)
    @test cosM == cos(M)

    CM = Complex{Double64}.([
        1.0 + 0.5im 2.0 - 1.0im;
        -0.25 + 1.0im 0.75 - 0.5im
    ])
    CM64 = ComplexF64.([
        1.0 + 0.5im 2.0 - 1.0im;
        -0.25 + 1.0im 0.75 - 0.5im
    ])
    @test isapprox(ComplexF64.(exp(CM)), exp(CM64), rtol = 1e-13)

    t=[
        Complex{Double64}(1.0, 0.0) Complex{Double64}(0.0, 1.0);
        Complex{Double64}(0.0, -1.0) Complex{Double64}(1.0, 0.0)
    ]
    @test ishermitian(t)

    @test norm(Complex{Double64}[2, 2im]) ≈ norm(ComplexF64[2, 2im])
    @test norm(Complex{Double64}[2, 2im]) isa Double64

    @test norm(Complex{Double64}[2, 2im], 3.0) ≈ norm(ComplexF64[2, 2im], 3.0)
    @test norm(Complex{Double64}[2, 2im], 3.0) isa Double64

    @test norm(Double64[2, 1]) ≈ norm(Float64[2, 1])
    @test norm(Double64[2, 1], 3.0) ≈ norm(Float64[2, 1], 3.0)

    # issue #159
    @test norm(Double64[-1, -1], 1) ≈ 2

    # issue #105
    for T in [Double16, Double32, Double64]
        for p in [0, 1.0, 2.0, Inf, -Inf]
            @test norm(T[], p) == zero(T)
            @test norm(Complex{T}[], p) == zero(T)

            @test normalize(T[]) == T[]
            @test normalize(Complex{T}[]) == Complex{T}[]
        end
    end
end

@testset "packed LU returns the generic method's factors" begin
    g = SplitMix64(91)
    generic(A) = invoke(LinearAlgebra.lu!, Tuple{AbstractMatrix,LinearAlgebra.RowMaximum}, copy(A), RowMaximum(); check = false)
    same(F, G) = F.ipiv == G.ipiv && all(((a, b),) -> HILO(a) === HILO(b), zip(F.factors, G.factors))
    for T in (Double64, Double32)
        W = typeof(HI(one(T)))
        span = T === Double64 ? 200 : 12
        word() = W(2 * unitfloat!(g) - 1)
        scale(k) = W(2.0^round(Int, k * (2 * unitfloat!(g) - 1)))
        kinds = (
            n -> [T(word()) + T(word()) * eps(W) / 4 for _ in 1:n, _ in 1:n],
            n -> [T(word()) * scale(span ÷ 3) for _ in 1:n, _ in 1:n],
            n -> [T(word()) for _ in 1:n, _ in 1:n] .* [scale(span) for _ in 1:n],
            n -> [inv(T(i + j - 1)) for i in 1:n, j in 1:n],
            n -> T[round(Int, 9 * word()) for _ in 1:n, _ in 1:n],
            n -> [i <= j ? T(word()) + 3 * (i == j) : zero(T) for i in 1:n, j in 1:n],
        )
        packed = 0
        for make in kinds, n in (8, 21, 64, 130)
            A = make(n)
            F = lu(A; check = false)
            @test same(F, generic(A))
            packed += DoubleFloats._packed_lu!(copy(A)) !== nothing
        end
        @test packed >= 8
    end
    @test !DoubleFloats._lu_head_admitted(0.0) && !DoubleFloats._lu_head_admitted(0x1p-401) && DoubleFloats._lu_head_admitted(-0x1p-400)
    @test !DoubleFloats._lu_head_admitted(Float32(0x1p31)) && DoubleFloats._lu_head_admitted(Float32(0x1p-30))
end
