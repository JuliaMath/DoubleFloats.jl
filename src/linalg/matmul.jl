# SIMD-friendly matrix multiplication for Double64 matrices
# ---------------------------------------------------------
# Double-double arithmetic is a branch-free chain of fma/add operations,
# which LLVM vectorizes well -- provided the data layout cooperates.
# Matrix{Double64} stores hi/lo interleaved (array-of-structs); splitting
# once into separate hi and lo Float64 planes (struct-of-arrays) lets the
# inner accumulation loop run down contiguous columns under @simd.
# The O(n^2) split cost is amortized against O(n^3) work.
#
# Complex matrices multiply through four real plane-gemms
# (real*real - imag*imag, real*imag + imag*real), avoiding the 4x-cost
# elementwise Complex{Double64} arithmetic.
#
# Accuracy: each accumulation step is an exact two_prod with cross terms
# plus a branch-free two_sum accumulate -- the same error profile
# (~2^-105 per operation) as the generic scalar path.

# one fused step: (ch,cl) += (ah,al) * (bh,bl), all branch-free
@inline function _dd_fma_acc(ah::Float64, al::Float64, bh::Float64, bl::Float64, ch::Float64, cl::Float64)
    p = ah * bh
    e = fma(ah, bh, -p)
    e = fma(ah, bl, fma(al, bh, e))
    s = p + e                       # renormalize the product
    e -= (s - p)
    s1 = ch + s                     # two_sum accumulate
    v = s1 - ch
    err = (ch - (s1 - v)) + (s - v)
    lo = err + (cl + e)
    hi = s1 + lo
    lo -= (hi - s1)
    return hi, lo
end

# Split the words of `part(A[i, j])` into the planes H and L. Indexing
# through `axes` serves a matrix, a view, an adjoint, or a transpose; an
# adjoint's getindex conjugates, so the planes of `A'` need no flag.
function _pack_planes!(H, L, A::AbstractMatrix, part::P = identity) where {P}
    @inbounds for j in axes(A, 2), i in axes(A, 1)
        H[i, j], L[i, j] = HILO(part(A[i, j]))
    end
    return nothing
end

function _planes(A::AbstractMatrix, part::P = identity) where {P}
    H = Matrix{Float64}(undef, size(A))
    L = Matrix{Float64}(undef, size(A))
    _pack_planes!(H, L, A, part)
    return H, L
end

# C-planes += A-planes * B-planes
function _dd_gemm_acc!(Ch, Cl, Ah, Al, Bh, Bl, negate = false)
    m, K = size(Ah)
    n = size(Bh, 2)
    @inbounds for j in 1:n, k in 1:K
        bh = Bh[k, j]
        bl = Bl[k, j]
        if negate
            bh, bl = -bh, -bl
        end
        @simd for i in 1:m
            h, l = _dd_fma_acc(Ah[i, k], Al[i, k], bh, bl, Ch[i, j], Cl[i, j])
            Ch[i, j] = h
            Cl[i, j] = l
        end
    end
    return nothing
end

# The branch-free accumulation turns an infinite entry or an overflow
# into NaN. The scalar kernel gives the IEEE result, so a product with a
# non-finite high word is recomputed there; C is still untouched.
_planes_finite(planes...) = all(P -> all(isfinite, P), planes)

# The four real products of a complex product, by the accumulator `acc!`:
# real = Ar*Br - Ai*Bi, imaginary = Ar*Bi + Ai*Br.
function _complex_gemm!(acc!::K, C, A, B) where {K}
    Crh, Crl, Cih, Cil = C
    Arh, Arl, Aih, Ail = A
    Brh, Brl, Bih, Bil = B
    acc!(Crh, Crl, Arh, Arl, Brh, Brl)
    acc!(Crh, Crl, Aih, Ail, Bih, Bil, true)
    acc!(Cih, Cil, Arh, Arl, Bih, Bil)
    acc!(Cih, Cil, Aih, Ail, Brh, Brl)
    return nothing
end

@inline _complex_entry(planes, idx...) = @inbounds ComplexDF64(
    unsafe_double(Float64, planes[1][idx...], planes[2][idx...]),
    unsafe_double(Float64, planes[3][idx...], planes[4][idx...]),
)

@inline function _combine!(C::Matrix{TT}, Ch, Cl, α, β) where {TT}
    if α === true && (β === false || iszero(β))
        @inbounds for idx in eachindex(C)
            C[idx] = TT(unsafe_double(Float64, Ch[idx], Cl[idx]))
        end
    else
        @inbounds for idx in eachindex(C)
            C[idx] = α * TT(unsafe_double(Float64, Ch[idx], Cl[idx])) + β * C[idx]
        end
    end
    return C
end

# scalar fallback for small problems, where the plane split does not pay
function _dd_matmul_small!(C, A, B, α, β)
    m, K = size(A)
    n = size(B, 2)
    @inbounds for j in 1:n, i in 1:m
        acc = A[i, 1] * B[1, j]
        for k in 2:K
            acc += A[i, k] * B[k, j]
        end
        C[i, j] = (α === true && (β === false || iszero(β))) ? acc : α * acc + β * C[i, j]
    end
    return C
end

# Operands the plane kernels read: a strided matrix, or its adjoint or
# transpose. The destination is a Matrix.
const _PlaneOperand{T} = Union{
    StridedMatrix{T},
    LinearAlgebra.Adjoint{T,<:StridedMatrix{T}},
    LinearAlgebra.Transpose{T,<:StridedMatrix{T}},
}

function LinearAlgebra.mul!(
    C::Matrix{Double64},
    A::_PlaneOperand{Double64},
    B::_PlaneOperand{Double64},
    α::Number,
    β::Number,
)
    m, K = size(A)
    K2, n = size(B)
    (K == K2 && size(C) == (m, n)) || throw(DimensionMismatch("mul!: sizes $(size(C)) = $(size(A)) * $(size(B))"))
    (m == 0 || n == 0) && return C
    K == 0 && return fill!(C, zero(Double64))
    m * n * K < 4096 && return _dd_matmul_small!(C, A, B, α, β)
    Ah, Al = _planes(A)
    Bh, Bl = _planes(B)
    Ch = zeros(Float64, m, n)
    Cl = zeros(Float64, m, n)
    _dd_gemm_acc!(Ch, Cl, Ah, Al, Bh, Bl)
    _planes_finite(Ch) || return _dd_matmul_small!(C, A, B, α, β)
    return _combine!(C, Ch, Cl, α, β)
end

function LinearAlgebra.mul!(
    C::Matrix{Complex{Double64}},
    A::_PlaneOperand{Complex{Double64}},
    B::_PlaneOperand{Complex{Double64}},
    α::Number,
    β::Number,
)
    m, K = size(A)
    K2, n = size(B)
    (K == K2 && size(C) == (m, n)) || throw(DimensionMismatch("mul!: sizes $(size(C)) = $(size(A)) * $(size(B))"))
    (m == 0 || n == 0) && return C
    K == 0 && return fill!(C, zero(Complex{Double64}))
    m * n * K < 1024 && return _dd_matmul_small!(C, A, B, α, β)
    left = (_planes(A, real)..., _planes(A, imag)...)
    right = (_planes(B, real)..., _planes(B, imag)...)
    product = ntuple(_ -> zeros(Float64, m, n), Val(4))
    _complex_gemm!(_dd_gemm_acc!, product, left, right)
    _planes_finite(product[1], product[3]) || return _dd_matmul_small!(C, A, B, α, β)
    if α === true && (β === false || iszero(β))
        @inbounds for idx in eachindex(C)
            C[idx] = _complex_entry(product, idx)
        end
    else
        @inbounds for idx in eachindex(C)
            C[idx] = α * _complex_entry(product, idx) + β * C[idx]
        end
    end
    return C
end

# A conservative envelope for the unchecked packed products. Even with
# typemax(Int) summands, products and partial sums have exponent headroom.
@inline function _mat_packable(x::Double64)
    h, l = HILO(x)
    return (abs(h) <= 0x1p200) & (abs(l) <= 0x1p200)
end
@inline _mat_packable(x::ComplexDF64) = _mat_packable(real(x)) & _mat_packable(imag(x))

# Both operands are known to be upper triangular by the matrix-function
# driver. Retain the dense accumulator's ascending k order.
function _dd_tri_acc!(Ch, Cl, Ah, Al, Bh, Bl, negate = false)
    n = size(Ah, 1)
    @inbounds for j in 1:n, k in 1:j
        bh, bl = Bh[k, j], Bl[k, j]
        if negate
            bh, bl = -bh, -bl
        end
        @simd for i in 1:k
            Ch[i, j], Cl[i, j] = _dd_fma_acc(Ah[i, k], Al[i, k], bh, bl, Ch[i, j], Cl[i, j])
        end
    end
    return nothing
end

function _mat_tri_mul(A::Matrix{Double64}, B::Matrix{Double64})
    all(_mat_packable, A) && all(_mat_packable, B) || return A * B
    Ah, Al = _planes(A)
    Bh, Bl = _planes(B)
    Ch = zeros(Float64, size(A))
    Cl = zeros(Float64, size(A))
    _dd_tri_acc!(Ch, Cl, Ah, Al, Bh, Bl)
    return _combine!(similar(A), Ch, Cl, true, false)
end

function _mat_tri_mul(A::Matrix{ComplexDF64}, B::Matrix{ComplexDF64})
    all(_mat_packable, A) && all(_mat_packable, B) || return A * B
    left = (_planes(A, real)..., _planes(A, imag)...)
    right = (_planes(B, real)..., _planes(B, imag)...)
    product = ntuple(_ -> zeros(Float64, size(A)), Val(4))
    _complex_gemm!(_dd_tri_acc!, product, left, right)
    C = similar(A)
    for i in eachindex(C)
        C[i] = _complex_entry(product, i)
    end
    return C
end

# A blocked root reuses one set of packed buffers. Views cover only the
# active rectangle, including the short block at the end of the matrix.
_packed_planes(::Type{Double64}, dims) = ntuple(_ -> Matrix{Float64}(undef, dims), Val(2))
_packed_planes(::Type{ComplexDF64}, dims) = ntuple(_ -> Matrix{Float64}(undef, dims), Val(4))

function _root_product_workspace(::Type{E}, width, n) where {E}
    return (_packed_planes(E, (width, n)), _packed_planes(E, (n, width)), _packed_planes(E, (width, width)))
end

@inline _root_panel(planes, m, n) = map(p -> view(p, 1:m, 1:n), planes)

_pack_planes!(planes::NTuple{2,Any}, A::AbstractMatrix{Double64}) = _pack_planes!(planes..., A)
function _pack_planes!(planes::NTuple{4,Any}, A::AbstractMatrix{ComplexDF64})
    _pack_planes!(planes[1], planes[2], A, real)
    return _pack_planes!(planes[3], planes[4], A, imag)
end

function _root_subproduct!(F, A, B, workspace)
    m, n = size(F)
    k = size(A, 2)
    threshold = eltype(F) === Double64 ? 4096 : 1024
    if m * n * k < threshold
        F .-= Matrix(A) * Matrix(B)
        return F
    end
    left = _root_panel(workspace[1], m, k)
    right = _root_panel(workspace[2], k, n)
    product = _root_panel(workspace[3], m, n)
    _pack_planes!(left, A)
    _pack_planes!(right, B)
    foreach(p -> fill!(p, 0.0), product)
    return _root_subproduct!(F, left, right, product, eltype(F))
end

function _root_subproduct!(F, A, B, C, ::Type{Double64})
    Ch, Cl = C
    _dd_gemm_acc!(Ch, Cl, A..., B...)
    @inbounds for j in axes(F, 2), i in axes(F, 1)
        F[i, j] -= unsafe_double(Float64, Ch[i, j], Cl[i, j])
    end
    return F
end

function _root_subproduct!(F, A, B, C, ::Type{ComplexDF64})
    _complex_gemm!(_dd_gemm_acc!, C, A, B)
    for j in axes(F, 2), i in axes(F, 1)
        F[i, j] -= _complex_entry(C, i, j)
    end
    return F
end

# Exponent room for the unscaled Float64 accumulator and for all possible
# partial sums. Reject flushing mode before converting Float32 words.
const _NarrowPair = Union{Double16,Double32}
const _MatrixVectorPair = Union{Double32,Double64}

@inline function _packed_operand(x::DoubleFloat)
    h, l = HILO(x)
    return (abs(h) <= 0x1p200) & (abs(l) <= 0x1p200) &
           ((abs(h) >= 0x1p-200) | iszero(h)) &
           ((abs(l) >= 0x1p-200) | iszero(l))
end

@inline _narrow_matrix_operand(x) = abs(HI(x)) <= 8 && _packed_operand(x)
@inline _matvec_operand(x::Double32) = abs(HI(x)) <= 0x1p30 && _packed_operand(x)
@inline _matvec_operand(x::Double64) = _packed_operand(x)

# A matrix, or the adjoint or transpose of one: `A' * B` takes the wider
# product as `A * B` does.
const _NarrowOperand{T} = Union{
    Matrix{T},
    LinearAlgebra.Adjoint{T,Matrix{T}},
    LinearAlgebra.Transpose{T,Matrix{T}},
}

function Base.:*(A::_NarrowOperand{T}, B::_NarrowOperand{T}) where {T<:_NarrowPair}
    m, k = size(A)
    kb, n = size(B)
    if k == kb && m >= 4 && n >= 4 && 4 <= k <= 256 && m * n * k >= 4096 &&
       !Base.get_zero_subnormals() && all(_narrow_matrix_operand, A) && all(_narrow_matrix_operand, B)
        return T.(Double64.(A) * Double64.(B))
    end
    return invoke(*, Tuple{AbstractMatrix,AbstractMatrix}, A, B)
end

@inline function _matvec_admitted(A, x)
    m, n = size(A)
    return n == length(x) && m >= 8 && n >= 8 && !Base.get_zero_subnormals() &&
           all(_matvec_operand, A) && all(_matvec_operand, x)
end

# The words of A*x in two Float64 buffers. Requires _matvec_admitted.
function _matvec_planes(A::Matrix{T}, x::Vector{T}) where {T}
    m, n = size(A)
    heads, tails = zeros(m), zeros(m)
    @inbounds for j in 1:n
        bh, bl = _matvec_words(x[j])
        @simd for i in 1:m
            ah, al = _matvec_words(A[i, j])
            heads[i], tails[i] = _dd_fma_acc(ah, al, bh, bl, heads[i], tails[i])
        end
    end
    return heads, tails
end

function Base.:*(A::Matrix{T}, x::Vector{T}) where {T<:_MatrixVectorPair}
    _matvec_admitted(A, x) || return invoke(*, Tuple{AbstractMatrix,AbstractVector}, A, x)
    heads, tails = _matvec_planes(A, x)
    return [T(unsafe_double(Float64, heads[i], tails[i])) for i in eachindex(heads)]
end

# The buffers are complete before y is written, so y may alias x.
function LinearAlgebra.mul!(y::Vector{T}, A::Matrix{T}, x::Vector{T}, α::Number, β::Number) where {T<:_MatrixVectorPair}
    if length(y) != size(A, 1) || !_matvec_admitted(A, x)
        return invoke(LinearAlgebra.mul!,
            Tuple{AbstractVector,AbstractVecOrMat,AbstractVector,Number,Number}, y, A, x, α, β)
    end
    heads, tails = _matvec_planes(A, x)
    plain = α === true && (β === false || iszero(β))
    @inbounds for i in eachindex(y)
        v = T(unsafe_double(Float64, heads[i], tails[i]))
        y[i] = plain ? v : α * v + β * y[i]
    end
    return y
end

@inline _matvec_words(x::Double64) = HILO(x)
@inline _matvec_words(x::Double32) = two_hilo_sum_(Float64(HI(x)), Float64(LO(x)))

# The packed factorization multiplies and subtracts with the unguarded
# kernels, which are exact only while no intermediate overflows and no
# error term underflows. With every head between 1/L and L in magnitude,
# a product of two heads lies in [L^-2, L^2] and its error term is no
# smaller than L^-2 * 2^-2p, which must stay a normal number: L = 2^400
# for Float64 (2^-906 against 2^-1022) and 2^30 for Float32 (2^-108
# against 2^-126). Every head stored during the elimination is tested, so
# the condition holds by induction. A zero head is refused as well: the
# generic method's sign of a zero is not reproduced here.
@inline _lu_head_limit(::Type{Float64}) = 0x1p400
@inline _lu_head_limit(::Type{Float32}) = Float32(0x1p30)
@inline _lu_head_admitted(h::F) where {F} = inv(_lu_head_limit(F)) <= abs(h) <= _lu_head_limit(F)

function _packed_lu!(A::Matrix{T}) where {F,T<:DoubleFloat{F}}
    m, n = size(A)
    H = Matrix{F}(undef, m, n)
    L = similar(H)
    @inbounds for i in eachindex(A)
        h, l = HILO(A[i])
        _lu_head_admitted(h) && isfinite(l) || return nothing
        H[i], L[i] = h, l
    end
    pivots = Vector{Int}(undef, min(m, n))
    @inbounds for k in eachindex(pivots)
        pivot = k
        for i in (k + 1):m
            h, best = H[i, k], H[pivot, k]
            lo = ifelse(signbit(h), -L[i, k], L[i, k])
            bestlo = ifelse(signbit(best), -L[pivot, k], L[pivot, k])
            if (abs(h) > abs(best)) | ((abs(h) == abs(best)) & (lo > bestlo))
                pivot = i
            end
        end
        pivots[k] = pivot
        iszero(H[pivot, k]) && return nothing
        if k != pivot
            for j in 1:n
                H[k, j], H[pivot, j] = H[pivot, j], H[k, j]
                L[k, j], L[pivot, j] = L[pivot, j], L[k, j]
            end
        end
        ih, il = HILO(inv(unsafe_double(F, H[k, k], L[k, k])))
        for i in (k + 1):m
            H[i, k], L[i, k] = _panel_product(H[i, k], L[i, k], ih, il)
            _lu_head_admitted(H[i, k]) || return nothing
        end
        for j in (k + 1):n
            bh, bl = H[k, j], L[k, j]
            good = true
            @simd for i in (k + 1):m
                ah, al = _panel_product(H[i, k], L[i, k], bh, bl)
                h, l = sub_pair_core((H[i, j], L[i, j]), (ah, al))
                H[i, j], L[i, j] = h, l
                good &= _lu_head_admitted(h)
            end
            good || return nothing
        end
    end
    @inbounds for i in eachindex(A)
        A[i] = unsafe_double(F, H[i], L[i])
    end
    return LinearAlgebra.LU{T}(A, pivots, 0)
end

function LinearAlgebra.lu!(A::Matrix{T}, pivot::LinearAlgebra.RowMaximum; kwargs...) where {T<:_MatrixVectorPair}
    supported = VERSION < v"1.11" ? (:check,) : (:check, :allowsingular)
    if all(k -> k in supported && kwargs[k] isa Bool, keys(kwargs)) &&
       all(n -> n >= 8, size(A)) && !Base.get_zero_subnormals()
        factors = _packed_lu!(A)
        factors === nothing || return factors
    end
    return invoke(LinearAlgebra.lu!, Tuple{AbstractMatrix,LinearAlgebra.RowMaximum}, A, pivot; kwargs...)
end
