const MFEPS = Double64(2.0)^-90       # comfortably above working precision

@testset "sylvester and lyap" begin
    A = Double64[2 1; 0 3]
    B = Double64[4 0; 1 5]
    C = Double64[1 2; 3 4]
    X = sylvester(A, B, C)
    @test eltype(X) == Double64                       # real data => real solution
    @test maximum(abs.(A*X + X*B + C)) < MFEPS
    # against the LAPACK Float64 route
    Xd = sylvester(Float64.(A), Float64.(B), Float64.(C))
    @test maximum(abs.(Float64.(X) - Xd)) < 1e-12

    # rectangular C (m != n)
    A3 = Double64[1 2 0; 0 3 1; 0 0 5]
    C32 = Double64[1 0; 2 1; 0 3]
    X32 = sylvester(A3, B, C32)
    @test size(X32) == (3, 2)
    @test maximum(abs.(A3*X32 + X32*B + C32)) < MFEPS

    # complex data
    Ac = Complex{Double64}[1+1im 2; 0 3-1im]
    Cc = Complex{Double64}[1 1im; 2 0]
    Xc = sylvester(Ac, B, Cc)
    @test maximum(abs.(Ac*Xc + Xc*B + Cc)) < MFEPS

    # lyap: A*X + X*A' + C = 0; symmetric C gives symmetric X
    S = Double64[3 1; 1 4]
    Cs = Double64[2 1; 1 2]
    Xl = lyap(S, Cs)
    @test maximum(abs.(S*Xl + Xl*S' + Cs)) < MFEPS
    @test maximum(abs.(Xl - Xl')) < MFEPS
    @test maximum(abs.(Float64.(Xl) - lyap(Float64.(S), Float64.(Cs)))) < 1e-12

    # shared spectrum => singular equation
    @test_throws SingularException sylvester(Double64[1 0; 0 2], Double64[-1 0; 0 -3], C)
    @test_throws DimensionMismatch sylvester(A, B, Double64[1 2 3; 4 5 6])
end

@testset "lq" begin
    for A in (
        Double64[1 2 3; 4 5 6],                 # wide
        Double64[1 2; 3 4; 5 6],                # tall
        Double64[1 2; 3 4],                     # square
        Complex{Double64}[1+1im 2 0; 3 4-2im 1im],
    )
        F = lq(A)
        @test F isa LinearAlgebra.LQ
        L, Q = F                                       # destructuring
        QM = Matrix(F.Q)
        @test istril(F.L)
        @test maximum(abs.(F.L * QM - A)) < MFEPS
        @test maximum(abs.(QM * QM' - I)) < MFEPS      # orthonormal rows
    end
    # underdetermined solve through the factorization: A * x = b, minimum norm
    A = Double64[1 2 3; 4 5 6]
    b = Double64[1, 2]
    x = lq(A) \ b
    @test maximum(abs.(A * x - b)) < MFEPS
    @test maximum(abs.(Float64.(x) - (lq(Float64.(A)) \ Float64.(b)))) < 1e-12
end

@testset "exp: defective and hard cases" begin
    N = Double64[1 1; 0 1]                             # defective Jordan block
    E = exp(N)
    @test eltype(E) == Double64
    @test maximum(abs.(E - Double64(ℯ) .* N)) < MFEPS  # exp = e*[1 1; 0 1] exactly

    Z = Double64[0 1; 0 0]                             # nilpotent
    @test maximum(abs.(exp(Z) - (I + Z))) < MFEPS

    R = Double64[0 -1; 1 0]                            # complex-pair spectrum
    ER = exp(R)
    @test eltype(ER) == Double64                       # real result for real input
    c1, s1 = cos(Double64(1)), sin(Double64(1))
    @test maximum(abs.(ER - [c1 -s1; s1 c1])) < MFEPS  # rotation matrix, closed form

    A = Double64[2 1; 1 3] .* 40                       # large norm => deep squaring
    F = eigen(A)                                       # symmetric: eigen is reliable
    refE = F.vectors * Diagonal(exp.(F.values)) * F.vectors'
    @test maximum(abs.(exp(A) - refE)) < Double64(2.0)^-70 * maximum(abs.(refE))
    @test exp(zeros(Double64, 2, 2)) == I

    # complex matrix
    G = Complex{Double64}[1+1im 2; 0 1-1im]
    @test maximum(abs.(exp(G) * exp(-G) - I)) < MFEPS
end

@testset "sqrt/log: defective and branch cases" begin
    N = Double64[1 1; 0 1]
    S = sqrt(N)
    @test eltype(S) == Double64
    @test maximum(abs.(S - Double64[1 0.5; 0 1])) < MFEPS   # closed form
    @test maximum(abs.(S * S - N)) < MFEPS
    L = log(Double64[2 1; 0 2])
    @test eltype(L) == Double64
    @test maximum(abs.(L - [log(Double64(2)) 0.5; 0 log(Double64(2))])) < MFEPS
    @test maximum(abs.(exp(L) - Double64[2 1; 0 2])) < MFEPS

    A = Double64[2 1; 1 3]                             # SPD: real, eigen shortcut
    S = sqrt(A)
    @test eltype(S) == Double64
    @test maximum(abs.(S - S')) < MFEPS               # symmetric up to roundoff
    @test maximum(abs.(S * S - A)) < MFEPS
    @test maximum(abs.(exp(log(A)) - A)) < MFEPS

    B = Double64[-4 0; 0 9]                            # negative eigenvalue
    SB = sqrt(B)
    @test eltype(SB) == Complex{Double64}              # genuinely complex
    @test maximum(abs.(SB * SB - B)) < MFEPS
    LB = log(B)
    @test maximum(abs.(exp(LB) - B)) < MFEPS

    @test_throws SingularException log(Double64[1 0; 0 0])   # exactly singular

    # general nonsymmetric round trip
    M = Double64[1 2 0; -3 4 1; 0 1 2]
    @test maximum(abs.(sqrt(M)^2 - M)) < MFEPS
    @test maximum(abs.(exp(log(M)) - M)) < MFEPS

    # delegations
    @test maximum(abs.(log2(Double64[4 0; 0 8]) - [2 0; 0 3])) < MFEPS
    @test maximum(abs.(expm1(zeros(Double64, 2, 2)))) < MFEPS
    @test maximum(abs.(log1p(Double64[1 0; 0 3]) - log(Double64[2 0; 0 4]))) < MFEPS
end

@testset "trig/hyperbolic: identities, defective, realness" begin
    R = Double64[0 -1; 1 0]
    s, c = sincos(R)
    @test eltype(s) == Double64 && eltype(c) == Double64
    @test maximum(abs.(s*s + c*c - I)) < MFEPS         # sin^2 + cos^2 = I
    @test maximum(abs.(sin(R) - s)) < MFEPS && maximum(abs.(cos(R) - c)) < MFEPS

    N = Double64[3 1; 0 3]                             # defective
    s, c = sincos(N)
    @test maximum(abs.(s*s + c*c - I)) < MFEPS
    @test maximum(abs.(s - [sin(Double64(3)) cos(Double64(3)); 0 sin(Double64(3))])) < MFEPS
    @test maximum(abs.(tan(N) - s / c)) < MFEPS
    @test maximum(abs.(cosh(N)^2 - sinh(N)^2 - I)) < MFEPS
    @test maximum(abs.(tanh(N) * cosh(N) - sinh(N))) < MFEPS
    @test maximum(abs.(sec(N) * c - I)) < MFEPS

    # complex matrix identity
    G = Complex{Double64}[1im 1; 0 2]
    s, c = sincos(G)
    @test maximum(abs.(s*s + c*c - I)) < MFEPS

    # accuracy vs the diagonalizable eigen route on a symmetric matrix
    A = Double64[2 1; 1 3]
    F = eigen(A)
    ref = F.vectors * Diagonal(sin.(F.values)) * F.vectors'
    @test maximum(abs.(sin(A) - ref)) < MFEPS
end

@testset "scalar trig reduction windows" begin
    # the cos branch that fixes cancellation near pi/2 must not swallow
    # the rest of (pi/2, pi) -- its Taylor kernel needs |x - pi/2| <= pi/32
    setprecision(BigFloat, 256) do
        for x in (1.4, 1.47, 1.5, Float64(pi)/2, 1.65, 1.7, 2.0, 2.5, 3.0, 3.1, 3.14, Float64(pi), 3.2, 4.0, 5.0, 6.0)
            d = Double64(x)
            @test abs(BigFloat(cos(d)) - cos(BigFloat(d))) < 1.0e-30
            @test abs(BigFloat(sin(d)) - sin(BigFloat(d))) < 1.0e-30
        end
    end
end

@testset "matrix power realification" begin
    A = Double64[2 1; 1 3]
    P = A ^ Double64(2.5)
    @test eltype(P) == Double64                        # SPD => real power
    @test maximum(abs.(P * P - A^5)) < Double64(2.0)^-80
end

@testset "Structured matrix fast paths" begin
    D = DoubleFloats
    n = 97
    eye = Matrix{Double64}(I, n, n)
    N = zeros(Double64, n, n)
    N[1, 13] = Double64(0.125)
    N[13, 26] = Double64(-0.0625)
    N[26, 97] = Double64(0.125)
    a = Double64(0.75)
    A = a * eye + N
    B = N / a
    B2 = B * B
    B3 = B2 * B
    N2 = N * N
    N3 = N2 * N
    e = exp(a) * (eye + N + N2/2 + N3/6)
    r = sqrt(a) * (eye + B/2 - B2/8 + B3/16)
    l = log(a) * eye + B - B2/2 + B3/3
    s = sin(a) * eye + cos(a) * N - sin(a) * N2/2 - cos(a) * N3/6
    c = cos(a) * eye - sin(a) * N - cos(a) * N2/2 + sin(a) * N3/6
    sh = sinh(a) * eye + cosh(a) * N + sinh(a) * N2/2 + cosh(a) * N3/6
    ch = cosh(a) * eye + sinh(a) * N + cosh(a) * N2/2 + sinh(a) * N3/6

    @test D._sqrt_uppertri_blocked(A, 12) !== nothing
    @test D._mat_triangle(A) === :upper
    @test D._mat_triangle(Matrix(transpose(A))) === :lower
    @test maximum(abs, D._mat_tri_mul(A, A) - A*A) < MFEPS
    for (f, reference) in
        ((sqrt, r), (log, l), (exp, e), (sin, s), (cos, c), (sinh, sh), (cosh, ch), (tan, s/c), (tanh, sh/ch))
        for (input, expected, structural) in
            ((A, reference, istriu), (Matrix(transpose(A)), transpose(reference), istril))
            snapshot = copy(input)
            actual = f(input)
            @test actual isa Matrix{Double64}
            @test structural(actual)
            @test maximum(abs, actual - expected) < MFEPS
            @test isequal(input, snapshot)
        end
    end
    @test maximum(abs, A^Double64(0.5) - r) < MFEPS
    @test maximum(abs, (A^Double64(0.25))^4 - A) < MFEPS
    neighboring_exponent = Double64(0.5, 1e-22)
    @test abs((A ^ neighboring_exponent)[1, 1] - r[1, 1]) > MFEPS

    z = ComplexDF64(a, Double64(0.0625))
    C = z * eye + im * N
    R = sqrt(C)
    L = log(C)
    @test D._sqrt_uppertri_blocked(C, 12) !== nothing
    @test R isa Matrix{ComplexDF64} && istriu(R)
    @test maximum(abs, R*R - C) < MFEPS
    @test maximum(abs, exp(L) - C) < MFEPS
    @test maximum(abs, sqrt(Matrix(transpose(C))) - transpose(R)) < MFEPS
    @test maximum(abs, log(Matrix(transpose(C))) - transpose(L)) < MFEPS
    @test maximum(abs, D._mat_tri_mul(C, C) - C*C) < MFEPS

    raw = copy(A)
    raw[end, 1] = Double64(0.0, 1.0)
    @test D._mat_triangle(raw) === :general
    @test D._mat_diagonal(exp, Double64[1 0; Double64(0.0, 1.0) 2]) === nothing
    bad = copy(A)
    bad[3, 3] = zero(Double64)
    for f in (log, x -> x^Double64(0.5))
        @test_throws SingularException(3) f(bad)
    end
    @test sqrt(zeros(Double64, 2, 2)) == zeros(Double64, 2, 2)
    @test any(isnan, sqrt(zeros(ComplexDF64, 2, 2)))
    @test size(sqrt(zeros(ComplexDF64, 0, 0))) == (0, 0)
    @test sqrt(Matrix(Diagonal(Double64[-1, 2]))) isa Matrix{ComplexDF64}

    values = Double64[0.25, 0.5, 1.25]
    diagonal = Matrix(Diagonal(values))
    for f in (exp, sqrt, log, sin, cos, sinh, cosh)
        @test f(diagonal) == Matrix(Diagonal(f.(values)))
    end
    S, C2 = sincos(diagonal)
    @test S == sin(diagonal)
    @test C2 == cos(diagonal)

    H = Double64(0.5) * Matrix{Double64}(I, 40, 40)
    H[1, 2] = H[2, 1] = Double64(0.125)
    @test D._mat_hermitian_poly_norm(H) == opnorm(H, 1)
    setprecision(256) do
        for f in (exp, sin, cos, sinh, cosh)
            plus, minus = f(big"0.625"), f(big"0.375")
            X = f(H)
            to_big(x) = BigFloat(HI(x)) + BigFloat(LO(x))
            @test abs(to_big(X[1, 1]) - (plus + minus)/2) < big(2.0)^(-95)
            @test abs(to_big(X[1, 2]) - (plus - minus)/2) < big(2.0)^(-95)
        end
        t = Double64(0.005)
        small = t * eye + N/64
        expected = Double64(exp(BigFloat(HI(t)) + BigFloat(LO(t))))
        @test abs(exp(small)[1, 1] - expected) < MFEPS
    end
end

@testset "matrix powers with integer exponents and scalar bases" begin
    N = Double64[0 1; 0 0]
    @test N^2.0 == zeros(Double64, 2, 2)
    @test N^Double64(3) == zeros(Double64, 2, 2)
    A = Double64[1 2; 3 4] ./ 3
    @test all(((x, y),) -> isequal(HILO(x), HILO(y)), zip(A^2.0, A^2))
    @test all(((x, y),) -> isequal(HILO(x), HILO(y)), zip(A^Double64(-3), A^-3))
    @test complex.(A)^2.0 == complex.(A)^2
    @test A^(2.0 + 0im) isa Matrix{ComplexDF64}
    for T in (Double64, Double32)
        B = T[1 2; 3 4] ./ 8
        exact = setprecision(BigFloat, 400) do
            Bb = BigFloat.(B)
            sum((log(big(2)) * Bb)^k / factorial(big(k)) for k in 0:80)
        end
        tol = 64 * eps(T(1)) * maximum(abs, exact)
        @test (2.0^B) isa Matrix{T}
        @test maximum(abs, BigFloat.(2.0^B) - exact) <= tol
        @test maximum(abs, BigFloat.(2^B) - exact) <= tol
        @test maximum(abs, BigFloat.(T(2)^B) - exact) <= tol
        @test ℯ^B == exp(B)
        @test ((2.0 + 0im)^B) isa Matrix{Complex{T}}
        @test maximum(abs, BigFloat.(real.((2.0 + 0im)^B)) - exact) <= tol
    end
end

@testset "matrix expm1" begin
    D = Double64[1e-20 0; 0 -3e-25]
    E = expm1(D)
    @test abs(E[1, 1] - expm1(Double64(1e-20))) <= 4e-20 * eps(Double64(1)) && abs(E[2, 2] - expm1(Double64(-3e-25))) <= 12e-25 * eps(Double64(1))
    @test iszero(E[1, 2]) && iszero(E[2, 1])
    g = SplitMix64(77)
    setprecision(BigFloat, 400) do
        for scale in (1e-30, 1e-8, 1e-3, 0.05, 0.2, 0.24, 0.26, 1.0, 3.0), T in (Double64, ComplexDF64)
            M = [Double64(2 * unitfloat!(g) - 1) for _ in 1:4, _ in 1:4]
            M = T.(M .* (scale / opnorm(M, 1)))
            Mb = Complex{BigFloat}.(M)
            exact = sum(Mb^k / factorial(big(k)) for k in 1:120)
            @test maximum(abs, Complex{BigFloat}.(expm1(M)) - exact) <= 2.0^-98 * max(maximum(abs, exact), scale)
        end
    end
    @test abs(expm1(Double32[1.0f-12;;])[1] - expm1(Double32(1.0f-12))) <= 4.0f-12 * eps(Double32(1))
    @test_throws DimensionMismatch expm1(zeros(Double64, 2, 3))
end

@testset "matrix functions of a matrix that is not square" begin
    for f in (sqrt, log), E in (Double64, Complex{Double64})
        @test_throws DimensionMismatch f(ones(E, 2, 3))
    end
end
