@inline function _trigpi_pair(x::T) where {F,T<:DoubleFloat{F}}
    r, q = _reduce_half(x)
    if iszero(r)
        if iseven(q)
            z = T(copysign(zero(F), HI(x)))
            return z, q == 0 ? one(T) : -one(T)
        end
        return q == 1 ? one(T) : -one(T), zero(T)
    end

    angle = unsafe_double(Float64, mul322(_trig_pi, HILO(r))...)
    s, c = sincos_quadrant(angle)
    if q == 0
        return T(s), T(c)
    elseif q == 1
        return T(c), T(-s)
    elseif q == 2
        return T(-s), T(-c)
    end
    return T(-c), T(s)
end

@inline function _sinpi_reduced(x)
    isnan(x) && return x
    _trig_domain(x, "sinpi(x) is defined only for finite x")
    return first(_trigpi_pair(x))
end

@inline function _cospi_reduced(x)
    isnan(x) && return x
    _trig_domain(x, "cospi(x) is defined only for finite x")
    return last(_trigpi_pair(x))
end

@inline _trigpi_routes(kernel) = (
    _host_elementary_route("half-integer reduction and native sine and cosine", Returns(true), kernel,
        (-Inf, Inf), (-64.0, 64.0)),
)

@inline routes(::typeof(sinpi), ::Type{T}) where {T<:DoubleFloat} = _trigpi_routes(_sinpi_reduced)
@inline routes(::typeof(cospi), ::Type{T}) where {T<:DoubleFloat} = _trigpi_routes(_cospi_reduced)

Base.sinpi(x::T) where {T<:DoubleFloat} = evaluate(routes(sinpi, T), x)
Base.cospi(x::T) where {T<:DoubleFloat} = evaluate(routes(cospi, T), x)

function Base.tanpi(x::DoubleFloat)
    isnan(x) && return x
    _trig_domain(x, "tanpi(x) is defined only for finite x")
    s, c = _trigpi_pair(x)
    return s / c
end

function Base.sincospi(x::DoubleFloat)
    isnan(x) && return x, x
    _trig_domain(x, "sincospi(x) is defined only for finite x")
    return _trigpi_pair(x)
end

function Base.cispi(x::DoubleFloat)
    isnan(x) && return complex(x, x)
    _trig_domain(x, "cis(x) is defined only for finite x")
    s, c = _trigpi_pair(x)
    return complex(c, s)
end
