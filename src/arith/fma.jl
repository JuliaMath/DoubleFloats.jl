@inline function _fma_words(xhi::T, xlo::T, yhi::T, ylo::T, zhi::T, zlo::T) where {T<:IEEEFloat}
    chi, c1 = two_prod(xhi, yhi)
    hi, lo = _fma_pair(xhi, xlo, yhi, ylo, zhi, zlo, chi, c1, two_sum, two_hilo_sum)
    return unsafe_double(T, hi, lo)
end

# The checked and finite paths use the same rounding sequence.
@inline function _fma_pair(xhi, xlo, yhi, ylo, zhi, zlo, chi, c1, sum::S, fastsum::H) where {S,H}
    t0 = xlo * ylo
    t1 = fma(xhi, ylo, t0)
    c2 = fma(xlo, yhi, t1)
    c3 = c1 + c2
    dhi, dlo = fastsum(chi, c3)

    shi, slo = sum(zhi, dhi)
    thi, tlo = sum(zlo, dlo)
    c = slo + thi
    vhi, vlo = fastsum(shi, c)
    w = tlo + vlo
    return fastsum(vhi, w)
end

# Deep cancellation keeps an expansion of the four component products.
@inline function _fma_cancellation_ratio(
    xhi::F,
    xlo::F,
    yhi::F,
    ylo::F,
    zhi::F,
    zlo::F,
    rhi::F,
) where {F<:IEEEFloat}
    p0 = abs(xhi * yhi)
    p1 = abs(xhi * ylo)
    p2 = abs(xlo * yhi)
    p3 = abs(xlo * ylo)
    bound = p0 + p1 + p2 + p3 + abs(zhi) + abs(zlo)
    return isfinite(bound) && !iszero(bound) ? abs(rhi) / bound : F(Inf)
end

@inline function _fma_grow_expansion(e::NTuple{N,F}, n::Int, b::F) where {N,F<:IEEEFloat}
    # Only the first n entries are live.  Keeping n separate avoids using a
    # sentinel value: zero is deliberately removed by the original expansion
    # algorithm and therefore cannot distinguish live from unused entries.
    h = ntuple(_ -> zero(F), Val(N + 1))
    hn = 0
    q = b
    @inbounds for i in 1:n
        a = e[i]
        qnext, err = two_sum(q, a)
        if !iszero(err)
            hn += 1
            h = @inbounds Base.setindex(h, err, hn)
        end
        q = qnext
    end
    if !iszero(q)
        hn += 1
        h = @inbounds Base.setindex(h, q, hn)
    end
    return h, hn
end

@inline function _fma_grow_product(e::NTuple{N,F}, n::Int, a::F, b::F) where {N,F<:IEEEFloat}
    p, err = two_prod(a, b)
    e, n = _fma_grow_expansion(e, n, err)
    return _fma_grow_expansion(e, n, p)
end

function _fma_refined(xh::F, xl::F, yh::F, yl::F, zh::F, zl::F, sum_pair::A) where {F<:IEEEFloat,A}
    # Each two_prod pair is exact.  Grow the expansion rather than summing
    # the terms into a Double64 so cancellation cannot discard their tails.
    # Four products contribute at most two terms each, and z contributes two
    # more. Each stage reserves just one extra tuple slot.
    e = ()
    n = 0
    e, n = _fma_grow_product(e, n, xh, yh)
    e, n = _fma_grow_product(e, n, xh, yl)
    e, n = _fma_grow_product(e, n, xl, yh)
    e, n = _fma_grow_product(e, n, xl, yl)
    e, n = _fma_grow_expansion(e, n, zl)
    e, n = _fma_grow_expansion(e, n, zh)

    # The expansion is ordered from low to high.  Pair accumulation then
    # rounds the exact expansion only at the target precision.
    h = l = zero(F)
    @inbounds for i in 1:n
        h, l = sum_pair(h, l, e[i], zero(F))
    end
    return h, l
end

@inline function Base.fma(x::DoubleFloat{F}, y::DoubleFloat{F}, z::DoubleFloat{F}) where {F<:IEEEFloat}
    if F !== Float64
        xh, xl = HILO(x)
        yh, yl = HILO(y)
        zh, zl = HILO(z)
        p = xh * yh
        if (_small(F) <= p <= _big(F)) & (zero(F) < zh <= _big(F)) & (xh > zero(F)) & (yh > zero(F))
            pe = fma(xh, yh, -p)
            return unsafe_double(F, _fma_pair(xh, xl, yh, yl, zh, zl, p, pe, two_sum_, two_hilo_sum_)...)
        end
    end
    return unsafe_double(F, fma_g(HILO(x)..., HILO(y)..., HILO(z)...)...)
end

@inline function _fma_words(x::T, y::T, zhi::T, zlo::T) where {T<:IEEEFloat}
    chi, c1 = two_prod(x, y)
    shi, slo = two_sum(zhi, chi)
    thi, tlo = two_sum(zlo, c1)
    c = slo + thi
    vhi, vlo = two_hilo_sum(shi, c)
    w = tlo + vlo
    hi, lo = two_hilo_sum(vhi, w)
    return unsafe_double(T, hi, lo)
end

@inline function Base.fma(x::T, y::T, z::DoubleFloat{T}) where {T<:IEEEFloat}
    r = _fma_words(x, y, z.hi, z.lo)
    return isfinite(r) && !iszero(r) ? r : unsafe_double(T, fma_g(x, zero(T), y, zero(T), HILO(z)...)...)
end

@inline function _fma_words(xhi::T, xlo::T, yhi::T, ylo::T, z::T) where {T<:IEEEFloat}
    chi, c1 = two_prod(xhi, yhi)
    t0 = xlo * ylo
    t1 = fma(xhi, ylo, t0)
    c2 = fma(xlo, yhi, t1)
    c3 = c1 + c2
    dhi, dlo = two_hilo_sum(chi, c3)
    shi, slo = two_sum(z, dhi)
    c = slo + dlo
    hi, lo = two_hilo_sum(shi, c)
    return unsafe_double(T, hi, lo)
end

@inline function Base.fma(x::DoubleFloat{T}, y::DoubleFloat{T}, z::T) where {T<:IEEEFloat}
    r = _fma_words(x.hi, x.lo, y.hi, y.lo, z)
    return isfinite(r) && !iszero(r) ? r : unsafe_double(T, fma_g(HILO(x)..., HILO(y)..., z, zero(T))...)
end

@inline function Base.muladd(x::DoubleFloat{T}, y::DoubleFloat{T}, z::DoubleFloat{T}) where {T<:IEEEFloat}
    return fma(x, y, z)
end
@inline function Base.muladd(x::DoubleFloat{T}, y::DoubleFloat{T}, z::T) where {T<:IEEEFloat}
    return fma(x, y, z)
end
@inline function Base.muladd(x::T, y::T, z::DoubleFloat{T}) where {T<:IEEEFloat}
    return fma(x, y, z)
end
