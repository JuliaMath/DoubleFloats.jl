# Operations on `DoubleFloat` values, built on the tuple kernels. In names,
# `db` is a `DoubleFloat` and `fp` a single word.

# --- DoubleFloat in, DoubleFloat out ---------------------------------------

@inline inv_db_db(x::DoubleFloat{F}) where {F<:IEEEFloat} = unsafe_double(F, inv_g(HILO(x)...)...)
@inline square_db_db(x::DoubleFloat{F}) where {F<:IEEEFloat} = unsafe_double(F, square_g(HILO(x)...)...)
@inline cube_db_db(x::DoubleFloat{F}) where {F<:IEEEFloat} = unsafe_double(F, cube_g(HILO(x)...)...)
@inline cbrt_db_db(x::DoubleFloat{F}) where {F<:IEEEFloat} = unsafe_double(F, cbrt_g(HILO(x)...)...)

@inline function sqrt_db_db(x::DoubleFloat{F}) where {F<:IEEEFloat}
    HI(x) < zero(F) && Base.Math.throw_complex_domainerror(:sqrt, HI(x))
    return unsafe_double(F, sqrt_g(HILO(x)...)...)
end

# Here the reciprocal head is between 2^-256 and 2^256 in magnitude.
# The normalized low limb bounds the correction to a few ulps, so the
# finite fast path in inv_db_db applies throughout the window.
@inline _batch_inv_range(x) = _batch_abs_bounded(x, 0x1p-256, 0x1p256)

routes(::typeof(inv), ::Type{Double64}, ::_BatchCall{Double64,Nothing}) = _BatchKernel(_batch_inv_range, _batch_inv)

# --- two words in, DoubleFloat out -----------------------------------------

@inline function add_fpfp_db(x::T, y::T) where {T<:IEEEFloat}
    return DoubleFloat{T}(add_fpfp_dd(x, y)...)
end

@inline function sub_fpfp_db(x::T, y::T) where {T<:IEEEFloat}
    return DoubleFloat{T}(sub_fpfp_dd(x, y)...)
end

@inline function mul_fpfp_db(x::T, y::T) where {T<:IEEEFloat}
    return DoubleFloat{T}(mul_fpfp_dd(x, y)...)
end

@inline function dvi_fpfp_db(x::T, y::T) where {T<:IEEEFloat}
    return DoubleFloat{T}(dvi_fpfp_dd(x, y)...)
end

# --- one word and one pair ---------------------------------------------------
#
# The kernels for a word and a pair are shorter than those for two pairs.
# Each is run bare, and unless its result is an ordinary number (finite and
# not zero) the total form for two pairs is taken, with a zero low word for
# the word. That gives these operations the whole range: infinities, NaN,
# overflow, the sign of a zero result. Division also takes the total form
# where its numerator is so large or so small that the bare kernel would
# overflow or lose precision.

@inline _pair(::Type{T}, z::Tuple{T,T}) where {T<:IEEEFloat} = unsafe_double(T, z[1], z[2])
@inline _midrange(h::T) where {T<:IEEEFloat} = (abs(h) >= _small(T)) & (abs(h) < _big(T))

@inline function add_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = add_fpdd_dd(x, (y.hi, y.lo))
    return _pair(T, _ordinary(z[1]) ? z : _add_slow(x, zero(T), y.hi, y.lo))
end
@inline function sub_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = sub_fpdd_dd(x, (y.hi, y.lo))
    return _pair(T, _ordinary(z[1]) ? z : _add_slow(x, zero(T), -y.hi, -y.lo))
end
# A word times a pair, and a word over a pair, use the forms for two pairs.
# These forms preserve normalization and the low word near the top of the range.
@inline mul_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = _pair(T, mul_g(x, zero(T), y.hi, y.lo))
@inline dvi_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = _pair(T, div_g(x, zero(T), y.hi, y.lo))

@inline function add_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = add_ddfp_dd((x.hi, x.lo), y)
    return _pair(T, _ordinary(z[1]) ? z : _add_slow(x.hi, x.lo, y, zero(T)))
end
@inline function sub_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = sub_ddfp_dd((x.hi, x.lo), y)
    return _pair(T, _ordinary(z[1]) ? z : _add_slow(x.hi, x.lo, -y, zero(T)))
end
@inline function mul_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = mul_ddfp_dd((x.hi, x.lo), y)
    return _pair(T, _ordinary(z[1]) ? z : _mul_slow(x.hi, x.lo, y, zero(T)))
end
@inline function dvi_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = dvi_ddfp_dd((x.hi, x.lo), y)
    return _pair(T, _ordinary(z[1]) & _midrange(x.hi) ? z : _div_slow(x.hi, x.lo, y, zero(T)))
end

# --- two DoubleFloats in ---------------------------------------------------

Base.:(+)(x::DoubleFloat{T}, y::Tuple{T,T}) where {T<:IEEEFloat} = x + unsafe_double(T, y[1], y[2])
Base.:(+)(x::Tuple{T,T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, x[1], x[2]) + y

Base.:(-)(x::DoubleFloat{T}, y::Tuple{T,T}) where {T<:IEEEFloat} = x - unsafe_double(T, y[1], y[2])
Base.:(-)(x::Tuple{T,T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, x[1], x[2]) - y

Base.:(*)(x::DoubleFloat{T}, y::Tuple{T,T}) where {T<:IEEEFloat} = x * unsafe_double(T, y[1], y[2])
Base.:(*)(x::Tuple{T,T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, x[1], x[2]) * y

Base.:(/)(x::DoubleFloat{T}, y::Tuple{T,T}) where {T<:IEEEFloat} = x / unsafe_double(T, y[1], y[2])
Base.:(/)(x::Tuple{T,T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = unsafe_double(T, x[1], x[2]) / y

# The four operations on two pairs are the total word functions of
# totals.jl, in their guarded form.
@inline add_dbdb_db(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} =
    unsafe_double(T, add_g(x.hi, x.lo, y.hi, y.lo)...)
@inline sub_dbdb_db(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} =
    unsafe_double(T, add_g(x.hi, x.lo, -y.hi, -y.lo)...)
@inline mul_dbdb_db(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} =
    unsafe_double(T, mul_g(x.hi, x.lo, y.hi, y.lo)...)
@inline function mul_dbdb_db(x::Double64, y::Double64)
    # Only the cross products depend on the operand order. Start the
    # symmetric high product while the ordering is determined.
    product, error = two_prod_(HI(x), HI(y))
    a, b = _ordered_mul_words(x, y)
    correction = fma(a[2], b[1], a[1] * b[2])
    hi, lo = two_hilo_sum_(product, error + correction)
    return _ordinary(hi) ? unsafe_double(Float64, hi, lo) :
           unsafe_double(Float64, _mul_slow(a..., b...)...)
end

@inline dvi_dbdb_db(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} =
    unsafe_double(T, div_g(x.hi, x.lo, y.hi, y.lo)...)

@inline _double64_head_exponent(h::Float64) = (reinterpret(UInt64, h) << 1) >> 53

@inline function _double64_div_window(xh::Float64, yh::Float64)
    xe, ye = _double64_head_exponent(xh), _double64_head_exponent(yh)
    # Require a numerator exponent in [-900, 1000], a normal divisor,
    # and a head exponent gap of at most 1000. Unsigned subtraction
    # checks both ends of each interval of biased exponents.
    return ((xe - UInt64(1023 - 900)) <= UInt64(1900)) &
           ((ye - UInt64(1)) < UInt64(2046)) &
           ((xe + UInt64(1000) - ye) <= UInt64(2000))
end

@inline function dvi_dbdb_db(x::Double64, y::Double64)
    xh, xl = HILO(x)
    yh, yl = HILO(y)
    if _double64_div_window(xh, yh)
        q = xh / yh
        # The rounded high product is close enough to xh for exact
        # subtraction, and its error is representable. FMA recovers
        # the same residual without materializing either product word.
        residual = fma(-q, yh, xh) + xl
        hi, lo = two_hilo_sum_(q, fma(-q, yl, residual) / yh)
        return unsafe_double(Float64, hi, lo)
    end
    return _double64_div_unbounded(x, y)
end

@noinline _double64_div_unbounded(x::Double64, y::Double64) =
    unsafe_double(Float64, div_g(HILO(x)..., HILO(y)...)...)

@inline function add_dbdb_db_nonfinite(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = HI(x) + HI(y)
    return unsafe_double(T, z, z)
end

@inline function sub_dbdb_db_nonfinite(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = HI(x) - HI(y)
    return unsafe_double(T, z, z)
end

@inline function mul_dbdb_db_nonfinite(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = HI(x) * HI(y)
    return unsafe_double(T, z, z)
end

@inline function dvi_dbdb_db_nonfinite(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = HI(x) / HI(y)
    return unsafe_double(T, z, z)
end

# --- Base operators --------------------------------------------------------

Base.inv(x::DoubleFloat{T}) where {T<:IEEEFloat} = inv_db_db(x)

"""
    square(x)

Compute the square of `x`.

```jldoctest
julia> square(Double64(3)) == Double64(9)
true
```
"""
square(x::DoubleFloat{T}) where {T<:IEEEFloat} = square_db_db(x)
"""
    cube(x)

Compute the cube of `x`.

```jldoctest
julia> cube(Double64(-2)) == Double64(-8)
true
```
"""
cube(x::DoubleFloat{T}) where {T<:IEEEFloat} = cube_db_db(x)

Base.abs2(x::DoubleFloat{T}) where {T<:IEEEFloat} = square(x)

Base.sqrt(x::DoubleFloat{T}) where {T<:IEEEFloat} = sqrt_db_db(x)
Base.cbrt(x::DoubleFloat{T}) where {T<:IEEEFloat} = cbrt_db_db(x)

(Base.:(+))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = add_fpdb_db(x, y)
(Base.:(+))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = add_dbfp_db(x, y)
(Base.:(+))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = add_dbdb_db(x, y)

(Base.:(-))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = sub_fpdb_db(x, y)
(Base.:(-))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = sub_dbfp_db(x, y)
(Base.:(-))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = sub_dbdb_db(x, y)

(Base.:(*))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = mul_fpdb_db(x, y)
(Base.:(*))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = mul_dbfp_db(x, y)
(Base.:(*))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = mul_dbdb_db(x, y)
@inline Base.:(*)(x::Double64, y::Double64) = mul_dbdb_db(x, y)

(Base.:(/))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = dvi_fpdb_db(x, y)
(Base.:(/))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = dvi_dbfp_db(x, y)
(Base.:(/))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = dvi_dbdb_db(x, y)
@inline Base.:(/)(x::Double64, y::Double64) = dvi_dbdb_db(x, y)

# Also provide arithmetic to add two floating point numbers in a higher precision
# without first converting them
"""
    add2(x::T, y::T) where {T<:IEEEFloat}

Add `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then adding.

```jldoctest
julia> add2(4.0, 2.0) == Double64(6)
true
```
"""
add2(x::T, y::T) where {T<:IEEEFloat} = add_fpfp_db(x, y)

"""
    ⊕(x::T, y::T) where {T<:IEEEFloat}

Add `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then adding.
This is the inline version of [`add2`](@ref) and written as ``\\oplus``.

```jldoctest
julia> (DoubleFloats.:(⊕)(4.0, 2.0)) == Double64(6)
true
```
"""
⊕(x::T, y::T) where {T<:IEEEFloat} = add2(x, y)

"""
    sub2(x::T, y::T) where {T<:IEEEFloat}

Subtract `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then subtracting.

```jldoctest
julia> sub2(4.0, 2.0) == Double64(2)
true
```
"""
sub2(x::T, y::T) where {T<:IEEEFloat} = sub_fpfp_db(x, y)

"""
    ⊖(x::T, y::T) where {T<:IEEEFloat}

Subtract `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then subtracting.
This is the inline version of [`sub2`](@ref) and written as `\\ominus`.

```jldoctest
julia> (DoubleFloats.:(⊖)(4.0, 2.0)) == Double64(2)
true
```
"""
⊖(x::T, y::T) where {T<:IEEEFloat} = sub2(x, y)

"""
    mul2(x::T, y::T) where {T<:IEEEFloat}

Multiply `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then multiplying.

```jldoctest
julia> mul2(4.0, 2.0) == Double64(8)
true
```
"""
mul2(x::T, y::T) where {T<:IEEEFloat} = mul_fpfp_db(x, y)

"""
    ⊗(x::T, y::T) where {T<:IEEEFloat}

Multiply `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then multiplying.
This is the inline version of [`mul2`](@ref) and written as `\\otimes`.

```jldoctest
julia> (DoubleFloats.:(⊗)(4.0, 2.0)) == Double64(8)
true
```
"""
⊗(x::T, y::T) where {T<:IEEEFloat} = mul2(x, y)

"""
    div2(x::T, y::T) where {T<:IEEEFloat}

Divide `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then dividing.

```jldoctest
julia> div2(4.0, 2.0) == Double64(2)
true
```
"""
div2(x::T, y::T) where {T<:IEEEFloat} = dvi_fpfp_db(x, y)

"""
    ⊘(x::T, y::T) where {T<:IEEEFloat}

Divide `x` and `y` as if they are `DoubleFloat{T}` numbers. This is more
efficient as first converting to `DoubleFloat{T}` and then dividing.
This is the inline version of [`div2`](@ref) and written as ``\\oslash``.

```jldoctest
julia> (DoubleFloats.:(⊘)(4.0, 2.0)) == Double64(2)
true
```
"""
⊘(x::T, y::T) where {T<:IEEEFloat} = div2(x, y)

# --- cube root of a word, as a pair ------------------------------------

function two_cbrt(a::T) where {T<:FloatWithFMA}
    return HILO(unsafe_double(T, a, zero(T))^(one(T)/3))
end
