@testset "Matmul" begin

    # Test multiplications with Double64 and Float64
    A1 = [1.0 2 3; 4 5 6; 7 8 9]
    B1 = [7.0 8; 9 10; 11 12]
    A1B1 = A1*B1

    DA1DB1 = Double64.(A1)*Double64.(B1)
    DA1FB1 = Double64.(A1)*B1
    FA1DB1 = A1*Double64.(B1)

    @test DA1DB1 == Double64.(A1B1)
    @test DA1FB1 == Double64.(A1B1)
    @test FA1DB1 == Double64.(A1B1)
    @test DA1DB1 isa Array{Double64,2}
    @test DA1FB1 isa Array{Double64,2}
    @test FA1DB1 isa Array{Double64,2}

    # Also test transpose
    @test Double64.(B1)'Double64.(A1)' == Double64.(A1B1')
    # Incompatible Dimension
    @test_throws DimensionMismatch Double64.(B1)*Double64.(A1)

    #Test with zero inner dimension (zero result)
    A2 = Array{Float64,2}(undef, 2, 0)
    B2 = Array{Float64,2}(undef, 0, 3)
    A2B2 = A2*B2

    DA2DB2 = Double64.(A2)*Double64.(B2)
    DA2FB2 = Double64.(A2)*B2
    FA2DB2 = A2*Double64.(B2)

    @test DA2DB2 == Double64.(A2B2)
    @test DA2FB2 == Double64.(A2B2)
    @test FA2DB2 == Double64.(A2B2)
    @test DA2DB2 isa Array{Double64,2}
    @test DA2FB2 isa Array{Double64,2}
    @test FA2DB2 isa Array{Double64,2}

    #Test with zero outer dimensions (empty result)
    A3 = Array{Float64,2}(undef, 0, 3)
    B3 = Array{Float64,2}(undef, 3, 0)
    A3B3 = A3*B3

    DA3DB3 = Double64.(A3)*Double64.(B3)
    DA3FB3 = Double64.(A3)*B3
    FA3DB3 = A3*Double64.(B3)

    @test DA3DB3 == Double64.(A3B3)
    @test DA3FB3 == Double64.(A3B3)
    @test FA3DB3 == Double64.(A3B3)
    @test DA3DB3 isa Array{Double64,2}
    @test DA3FB3 isa Array{Double64,2}
    @test FA3DB3 isa Array{Double64,2}

    #Test multiplications with ComplexD64
    C1 = [1.0+2*im 3 4*im; 5 6 7-im]
    C1T = transpose(C1)
    C2 = [im; 0; 5-7*im]
    C1C2 = C1*C2
    C1C1T = C1*C1T
    DC1DC2 = ComplexDF64.(C1)*ComplexDF64.(C2)
    DC1DC1T = ComplexDF64.(C1)*ComplexDF64.(C1T)
    DC1FC2 = ComplexDF64.(C1)*C2
    FC1DC2 = C1*ComplexDF64.(C2)

    @test DC1DC2 == ComplexDF64.(C1C2)
    @test DC1DC1T == ComplexDF64.(C1C1T)
    @test DC1FC2 == ComplexDF64.(C1C2)
    @test FC1DC2 == ComplexDF64.(C1C2)
    # ComplexD64 is not a type, it is a constructor function
    @test DC1DC2 isa Array{Complex{DoubleFloat{Float64}},1}
    @test DC1DC1T isa Array{Complex{DoubleFloat{Float64}},2}
    @test DC1FC2 isa Array{Complex{DoubleFloat{Float64}},1}
    @test FC1DC2 isa Array{Complex{DoubleFloat{Float64}},1}
end

@testset "Guarded dense CPU matrix kernels" begin
    rng = MersenneTwister(343)
    for T in (Double16, Double32, Double64)
        A = rand(rng, T, 16, 16) .- T(0.5)
        B = rand(rng, T, 16, 16) .- T(0.5)
        x = rand(rng, T, 16) .- T(0.5)
        wideA, wideB, widex = BigFloat.(A), BigFloat.(B), BigFloat.(x)
        tolerance = 32 * BigFloat(eps(T))
        product = wideA * wideB
        @test maximum(abs, BigFloat.(A * B) - product) <= tolerance * maximum(abs, product)
        @test maximum(abs, BigFloat.(A * x) - wideA * widex) <= tolerance * maximum(abs, wideA * widex)
        if T !== Double16
            F = lu(A)
            @test maximum(abs, BigFloat.(F.L) * BigFloat.(F.U) - wideA[F.p, :]) <= tolerance
            @test maximum(abs, wideA * BigFloat.(A \ x) - widex) <= tolerance
            singular = fill(one(T), 16, 16)
            @test_throws SingularException lu(singular)
            @test !issuccess(lu(singular; check = false))
        end
    end
end

@testset "narrow product with an adjoint or a transpose" begin
    rng = MersenneTwister(335)
    words(X) = [HILO(x) for x in X]
    for T in (Double16, Double32), n in (3, 24)
        A = rand(rng, T, n, n) .- T(0.5)
        B = rand(rng, T, n, n) .- T(0.5)
        for (X, Y) in ((A', B), (A, B'), (A', B'), (transpose(A), B), (A, transpose(B)), (transpose(A), B'))
            @test X * Y isa Matrix{T}
            # Below the size the wider product admits, the generic loop
            # runs as before, in the order LinearAlgebra gives it.
            expected = n == 24 ? Matrix(X) * Matrix(Y) : invoke(*, Tuple{AbstractMatrix,AbstractMatrix}, X, Y)
            @test words(X * Y) == words(expected)
        end
    end
end

@testset "packed product with non-finite entries" begin
    g = SplitMix64(31)
    entry() = Double64(2 * unitfloat!(g) - 1)
    reference(A, B) = [sum(A[i, k] * B[k, j] for k in axes(A, 2)) for i in axes(A, 1), j in axes(B, 2)]
    same(X, Y) = all(((x, y),) -> isequal(x, y) || (isfinite(x) && isfinite(y) && abs(x - y) <= 64 * eps(abs(y))), zip(X, Y))
    for n in (8, 32, 64), bad in (Inf, -Inf, NaN)
        A = [entry() for _ in 1:n, _ in 1:n]
        B = [entry() for _ in 1:n, _ in 1:n]
        A[2, 3] = Double64(bad)
        C = A * B
        R = reference(A, B)
        @test all(iscanonical, C)
        @test all(i -> isnan(C[i]) == isnan(R[i]) && isinf(C[i]) == isinf(R[i]), eachindex(C))
        @test same(C, R)
        D0 = [entry() for _ in 1:n, _ in 1:n]
        D = copy(D0)
        mul!(D, A, B, true, true)
        @test same(D, R .+ D0)
        Az = complex.(A, [entry() for _ in 1:n, _ in 1:n])
        Bz = complex.(B, [entry() for _ in 1:n, _ in 1:n])
        Cz = Az * Bz
        Rz = reference(Az, Bz)
        @test all(i -> isnan(Cz[i]) == isnan(Rz[i]) && isfinite(Cz[i]) == isfinite(Rz[i]), eachindex(Cz))
    end
    A = fill(Double64(1e200), 40, 40)
    @test all(==(Double64(Inf)), A * A)
end

@testset "plane kernel with adjoints, transposes, and views" begin
    g = SplitMix64(41)
    entry() = Double64(2 * unitfloat!(g) - 1) + Double64(unitfloat!(g)) * 1.0e-17
    words(X) = [HILO(x) for x in X]
    zwords(X) = [(HILO(real(x)), HILO(imag(x))) for x in X]
    for n in (6, 24, 40)
        A = [entry() for _ in 1:n, _ in 1:n]
        B = [entry() for _ in 1:n, _ in 1:n]
        big = [entry() for _ in 1:(n + 3), _ in 1:(n + 2)]
        V = view(big, 2:(n + 1), 3:(n + 2))
        @test words(A' * B) == words(Matrix(A') * B)
        @test words(A * B') == words(A * Matrix(B'))
        @test words(transpose(A) * transpose(B)) == words(Matrix(transpose(A)) * Matrix(transpose(B)))
        @test words(V * B) == words(Matrix(V) * B)
        @test words(A * V') == words(A * Matrix(V'))
        C0 = [entry() for _ in 1:n, _ in 1:n]
        @test words(mul!(copy(C0), A', B, 2.0, 0.5)) == words(mul!(copy(C0), Matrix(A'), B, 2.0, 0.5))
        Az = complex.(A, [entry() for _ in 1:n, _ in 1:n])
        Bz = complex.(B, [entry() for _ in 1:n, _ in 1:n])
        @test zwords(Az' * Bz) == zwords(Matrix(Az') * Bz)
        @test zwords(Az * Bz') == zwords(Az * Matrix(Bz'))
        @test zwords(transpose(Az) * Bz) == zwords(Matrix(transpose(Az)) * Bz)
        @test zwords(Az' * Bz') == zwords(Matrix(Az') * Matrix(Bz'))
        exact = Complex{BigFloat}.(Az)' * Complex{BigFloat}.(Bz)
        @test maximum(abs, Complex{BigFloat}.(Az' * Bz) - exact) <= 8 * n * eps(Double64(1))
    end
end

@testset "mul!(y, A, x) uses the matrix-vector kernel" begin
    g = SplitMix64(43)
    for T in (Double64, Double32), (m, n) in ((12, 9), (40, 40), (5, 5))
        A = [T(2 * unitfloat!(g) - 1) for _ in 1:m, _ in 1:n]
        x = [T(2 * unitfloat!(g) - 1) for _ in 1:n]
        y0 = [T(2 * unitfloat!(g) - 1) for _ in 1:m]
        p = A * x
        @test all(((a, b),) -> HILO(a) === HILO(b), zip(mul!(copy(y0), A, x), p))
        if m >= 8
            @test all(((a, b),) -> HILO(a) === HILO(b), zip(mul!(copy(y0), A, x, 2.0, 0.5), T[2.0 * p[i] + 0.5 * y0[i] for i in 1:m]))
        end
        if m == n && m >= 8
            z = copy(x)
            @test all(((a, b),) -> HILO(a) === HILO(b), zip(mul!(z, A, z), p))
        end
        @test_throws DimensionMismatch mul!(zeros(T, m + 1), A, x)
    end
end
