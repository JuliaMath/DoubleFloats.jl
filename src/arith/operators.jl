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
# Each is run bare and without a branch, and unless its result is an
# ordinary number (finite and not zero) the cold exit for two pairs is
# taken (totals.jl), with a zero low word for the word. That gives these
# operations the whole range: infinities, NaN, overflow, the sign of a zero
# result. Division also takes the exit where its numerator is so small that
# the bare kernel would lose precision, or so large that the total form
# scales it. The operand order of each kernel is
# that of the checked kernel of the same name in kernels.jl, so ordinary
# results have the same words.

@inline _pair(::Type{T}, z::Tuple{T,T}) where {T<:IEEEFloat} = unsafe_double(T, z[1], z[2])

@inline function add_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = two_sum3_(x, y.hi, y.lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x, zero(T), y.hi, y.lo))
end
@inline function sub_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat}
    z = two_diff3_(x, y.hi, y.lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x, zero(T), -y.hi, -y.lo))
end
# A word times a pair, and a word over a pair, use the forms for two pairs.
# These forms preserve normalization and the low word near the top of the range.
@inline mul_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = _pair(T, mul_g(x, zero(T), y.hi, y.lo))
@inline dvi_fpdb_db(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = _pair(T, div_g(x, zero(T), y.hi, y.lo))

@inline function add_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = two_sum3_(x.hi, y, x.lo)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x.hi, x.lo, y, zero(T)))
end
@inline function sub_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = two_sum3_(x.hi, x.lo, -y)
    return _pair(T, _ordinary(z[1]) ? z : _add_rare_word(x.hi, x.lo, -y, zero(T)))
end
@inline function mul_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = mul_pair_word_core((x.hi, x.lo), y)
    return _pair(T, _ordinary_bits(z[1]) ? z : _mul_rare_word(x.hi, x.lo, y, zero(T)))
end
@inline function dvi_dbfp_db(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat}
    z = div_pair_word_core((x.hi, x.lo), y)
    return _pair(T, (_ordinary_bits(z[1]) & _midrange_bits(x.hi)) ? z : _div_rare_word(x.hi, x.lo, y))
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
@inline dvi_dbdb_db(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} =
    unsafe_double(T, div_g(x.hi, x.lo, y.hi, y.lo)...)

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

# Inlined by annotation: without it the bodies of `*` and `/` are over the
# compiler's inlining budget and every call returns its result through memory.
@inline (Base.:(+))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = add_fpdb_db(x, y)
@inline (Base.:(+))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = add_dbfp_db(x, y)
@inline (Base.:(+))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = add_dbdb_db(x, y)

@inline (Base.:(-))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = sub_fpdb_db(x, y)
@inline (Base.:(-))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = sub_dbfp_db(x, y)
@inline (Base.:(-))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = sub_dbdb_db(x, y)

@inline (Base.:(*))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = mul_fpdb_db(x, y)
@inline (Base.:(*))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = mul_dbfp_db(x, y)
@inline (Base.:(*))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = mul_dbdb_db(x, y)

@inline (Base.:(/))(x::T, y::DoubleFloat{T}) where {T<:IEEEFloat} = dvi_fpdb_db(x, y)
@inline (Base.:(/))(x::DoubleFloat{T}, y::T) where {T<:IEEEFloat} = dvi_dbfp_db(x, y)
@inline (Base.:(/))(x::DoubleFloat{T}, y::DoubleFloat{T}) where {T<:IEEEFloat} = dvi_dbdb_db(x, y)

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

# A Float64 holds the exact value of any finite half pair.
@inline _half_value(x::Double16) = Float64(HI(x)) + Float64(LO(x))
@inline _half_arith_range(x::Double16) = Float16(0.0625) <= abs(HI(x)) <= Float16(8)
@noinline _half_add_fallback(x, y) = add_dbdb_db(x, y)
@noinline _half_mul_fallback(x, y) = mul_dbdb_db(x, y)
@noinline _half_div_fallback(x, y) = dvi_dbdb_db(x, y)
@inline function Base.:+(x::Double16, y::Double16)
    if _half_arith_range(x) & _half_arith_range(y)
        return Double16(_half_value(x) + _half_value(y))
    end
    return _half_add_fallback(x, y)
end
@inline function Base.:*(x::Double16, y::Double16)
    if _half_arith_range(x) & _half_arith_range(y)
        return Double16(_half_value(x) * _half_value(y))
    end
    return _half_mul_fallback(x, y)
end
@inline function Base.:/(x::Double16, y::Double16)
    if _half_arith_range(x) & _half_arith_range(y)
        return Double16(_half_value(x) / _half_value(y))
    end
    return _half_div_fallback(x, y)
end

@inline function _half_root_argument(x::Double16)
    a, b = Float32(HI(x)), Float32(LO(x))
    s = a + b
    return (0.0625f0 <= s <= 32f0) & (s - a == b) & (s - b == a) ? s : nothing
end

@inline function _half_root_split(x::Float32)
    root = Core.Intrinsics.sqrt_llvm(x)
    hi = Float16(root)
    lo = Float16(root - Float32(hi))
    s = Float16(Float32(hi) + Float32(lo))
    return unsafe_double(Float16, s, Float16(Float32(lo) - (Float32(s) - Float32(hi))))
end

@inline function Base.sqrt(x::Double16)
    a = _half_root_argument(x)
    return a === nothing ? sqrt_db_db(x) : _half_root_split(a)
end

# Recover both addends to exclude exponent gaps where the low word would
# disappear. Callers either widen subnormals from bits or exclude them.
@inline function _exact_float64_pair(hi::Float64, lo::Float64)
    s = hi + lo
    return (s - hi == lo) & (s - lo == hi) ? s : nothing
end

@inline function _bounded_float64(x::Double32)
    h, l = HILO(x)
    if (0.0625f0 <= abs(h) <= 32f0) & _normal_or_zero(l)
        return _exact_float64_pair(Float64(h), Float64(l))
    end
    return nothing
end

@inline function _normal_or_zero(x::F) where {F<:IEEEFloat}
    bits = _word_magnitude_bits(x)
    return iszero(bits) | ((reinterpret(_uinttype(F), floatmin(F)) <= bits) &
                          (bits < reinterpret(_uinttype(F), F(Inf))))
end

# An exactly known Float64 value to its nearest Double32 pair, both words
# rounded exactly. For a value that is the mathematical result: the
# reciprocal below, quotients and remainders (contract/divrem.jl).
# `Double32(::Float64)` is the general constructor and costs about 4 ns; the
# plain split of elementary/double32.jl does not round the low word exactly.
@inline _pair32(v::Float64) =
    (h = Float32(v); _nearest_pair(Float32, h, Float32(v - Float64(h))))

# The pair value as one Float64, for the reciprocal: exact, with a high word
# of 2^-70 to 2^70 in magnitude and a low word that is zero or normal. The
# reciprocal is then within 2^-70 to 2^70 too, and the low word of its pair,
# at least 2^-53 of it when not zero, is normal: nothing on this route is
# subnormal, on a processor that flushes such numbers as well.
@inline function _inv_float64(x::Double32)
    h, l = HILO(x)
    if (Float32(0x1p-70) <= abs(h) <= Float32(0x1p70)) & _normal_or_zero(l)
        return _exact_float64_pair(Float64(h), Float64(l))
    end
    return nothing
end

@inline function Base.inv(x::Double32)
    a = _inv_float64(x)
    return a === nothing ? inv_db_db(x) : _pair32(inv(a))
end
