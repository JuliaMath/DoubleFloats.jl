@inline function csgn(r, i)
    HI(r) > 0 && return 1
    HI(r) < 0 && return -1
    return HI(i) > 0 ? 1 : -1
end

function square(x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    a, b = reim(x)
    return Complex(square(a) - square(b), 2 * a * b)
end
Base.abs2(x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat} = square(real(x)) + square(imag(x))

_complex_kernel(::typeof(sqrt), x::ComplexDF64) = ComplexDF64ComplexF128(sqrt, x)

# development from functions.wolfram.com

#=
Julia(evalc(Re(sqrt(r+i*sqrt(-1)))), optimize = true);
t1 = i ^ 2
t2 = r ^ 2
t4 = sqrt(t1 + t2)
t7 = sqrt(2) * sqrt(t4 + r) / 2
Julia(evalc(Im(sqrt(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t3 = csgn(-1im * r + i)
t4 = i ^ 2
t5 = r ^ 2
t7 = sqrt(t4 + t5)
t11 = sqrt(2) * sqrt(t7 - r) * t3 / 2
=#
#=
function sqrt(x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    fourthroot = sqrt(hypot(rea, ima))
    halfatan = atan(ima, rea) * 0.5
    rea = fourthroot * cos(halfatan)
    ima = fourthroot * sin(halfatan)
    return Complex{DoubleFloat{T}}(rea, ima)
end
=#

#=
Julia(evalc(Re(exp(r+i*sqrt(-1)))), optimize = true);
t1 = exp(r)
t2 = cos(i)
t3 = t2 * t1
Julia(evalc(Im(exp(r+i*sqrt(-1)))), optimize = true);
t1 = exp(r)
t2 = sin(i)
t3 = t2 * t1
=#
function _complex_kernel(::typeof(exp), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        signbit(HI(real(x))) ? zero(Complex{DoubleFloat{T}}) : Complex{DoubleFloat{T}}(T(Inf), zero(T))
    else
        rea, ima = reim(x)
        erea = exp(rea)
        realpart = erea * cos(ima)
        imagpart = erea * sin(ima)
        return Complex{DoubleFloat{T}}(realpart, imagpart)
    end
end

#=

Julia(evalc(Re(log(r+i*sqrt(-1)))), optimize = true);
t1 = i ^ 2
t2 = r ^ 2
t4 = log(t1 + t2)
t5 = t4 / 2
Julia(evalc(Im(log(r+i*sqrt(-1)))), optimize = true);
t1 = atan2(i, r)
=#
function _complex_kernel(::typeof(log), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-real(x), T(pi)) : Complex{DoubleFloat{T}}(real(x), zero(T))
    else
        rea, ima = reim(x)
        realpart = log(square(rea) + square(ima)) * T(0.5)
        imagpart = atan(ima, rea)
        return Complex{DoubleFloat{T}}(realpart, imagpart)
    end
end

#=
Julia(evalc(Re(sin(r+i*sqrt(-1)))), optimize = true);
t1 = sin(r)
t2 = cosh(i)
t3 = t2 * t1
Julia(evalc(Im(sin(r+i*sqrt(-1)))), optimize = true);
t1 = cos(r)
t2 = sinh(i)
t3 = t2 * t1
=#
function _complex_kernel(::typeof(sin), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    rea, ima = sin(rea) * cosh(ima), cos(rea) * sinh(ima)
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(cos(r+i*sqrt(-1)))), optimize = true);
t1 = cos(r)
t2 = cosh(i)
t3 = t2 * t1
Julia(evalc(Im(cos(r+i*sqrt(-1)))), optimize = true);
t1 = sin(r)
t2 = sinh(i)
t4 = -t2 * t1
=#
function _complex_kernel(::typeof(cos), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    rea, ima = cos(rea) * cosh(ima), -sin(rea) * sinh(ima)
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(tan(r+i*sqrt(-1)))), optimize = true);
t1 = sin(r)
t2 = cos(r)
t4 = t2 ^ 2
t5 = sinh(i)                        # real(x), t5=0
t6 = t5 ^ 2                         # real(x), t6=0
t9 = 0.1e1 / (t4 + t6) * t2 * t1    # real(x), 1 / t4 * t2 * t1 = t2*t1/t4
Julia(evalc(Im(tan(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(i)
t2 = cosh(i)
t4 = cos(r)
t5 = t4 ^ 2
t6 = t1 ^ 2
t9 = 0.1e1 / (t5 + t6) * t2 * t1
=#
# The sum of squares keeps the denominator accurate near a real pole.
function _tangent_near_pole(x::ComplexDF64)
    s, c = sincos(real(x))
    sh, ch = sinh(imag(x)), cosh(imag(x))
    denominator = square(c) + square(sh)
    return ComplexDF64((s * c) / denominator, (sh * ch) / denominator)
end

function _complex_kernel(::typeof(tan), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = 2*real(x), 2*imag(x)
    den = cos(rea) + cosh(ima)
    if T === Float32 && abs(HI(den)) < 0.125f0 && isfinite(x)
        return ComplexDF32(_tangent_near_pole(ComplexDF64(x)))
    end
    rea = sin(rea) / den
    ima = sinh(ima) / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(csc(r+i*sqrt(-1)))), optimize = true);
t1 = sin(r)
t2 = cosh(i)
t4 = t1 ^ 2
t5 = sinh(i)
t6 = t5 ^ 2
t9 = 0.1e1 / (t4 + t6) * t2 * t1
Julia(evalc(Im(csc(r+i*sqrt(-1)))), optimize = true);
t1 = cos(r)
t2 = sinh(i)
t4 = sin(r)
t5 = t4 ^ 2
t6 = t2 ^ 2
t10 = -0.1e1 / (t5 + t6) * t2 * t1
=#
function _complex_kernel(::typeof(csc), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    den = cos(2*rea) - cosh(2*ima)
    rea, ima = 2*(sin(rea)*cosh(ima)), 2*(cos(rea)*sinh(ima))
    rea = -rea / den
    ima = ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(sec(r+i*sqrt(-1)))), optimize = true);
t1 = cos(r)
t2 = cosh(i)
t4 = t1 ^ 2
t5 = sinh(i)
t6 = t5 ^ 2
t9 = 0.1e1 / (t4 + t6) * t2 * t1
Julia(evalc(Im(sec(r+i*sqrt(-1)))), optimize = true);
t1 = sin(r)
t2 = sinh(i)
t4 = cos(r)
t5 = t4 ^ 2
t6 = t2 ^ 2
t9 = 0.1e1 / (t5 + t6) * t2 * t1
=#
function _complex_kernel(::typeof(sec), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = reim(x)
    den = cos(2*rea) + cosh(2*ima)
    rea, ima = 2*(cos(rea)*cosh(ima)), 2*(sin(rea)*sinh(ima))
    rea = rea / den
    ima = ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(cot(r+i*sqrt(-1)))), optimize = true);
t1 = sin(r)
t2 = cos(r)
t4 = t1 ^ 2
t5 = sinh(i)
t6 = t5 ^ 2
t9 = 0.1e1 / (t4 + t6) * t2 * t1
Julia(evalc(Im(cot(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(i)
t2 = cosh(i)
t4 = sin(r)
t5 = t4 ^ 2
t6 = t1 ^ 2
t10 = -0.1e1 / (t5 + t6) * t2 * t1
=#
function _complex_kernel(::typeof(cot), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    rea, ima = 2*real(x), 2*imag(x)
    den = cos(rea) - cosh(ima)
    rea = -sin(rea) / den
    ima = sinh(ima) / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(sinh(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(r)
t2 = cos(i)
t3 = t2 * t1
Julia(evalc(Im(sinh(r+i*sqrt(-1)))), optimize = true);
t1 = cosh(r)
t2 = sin(i)
t3 = t2 * t1
=#
function _complex_kernel(::typeof(sinh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return x
    end
    rea, ima = reim(x)
    rea, ima = sinh(rea) * cos(ima), cosh(rea) * sin(ima)
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(cosh(r+i*sqrt(-1)))), optimize = true);
t1 = cosh(r)
t2 = cos(i)
t3 = t2 * t1
Julia(evalc(Im(cosh(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(r)
t2 = sin(i)
t3 = t2 * t1
=#
function _complex_kernel(::typeof(cosh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(DoubleFloat{T}(abs(real(x))), DoubleFloat{T}(-zero(T))) :
               x
    end
    rea, ima = reim(x)
    rea, ima = cosh(rea) * cos(ima), sinh(rea) * sin(ima)
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(tanh(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(r)
t2 = cosh(r)
t4 = t1 ^ 2
t5 = cos(i)
t6 = t5 ^ 2
t9 = 0.1e1 / (t4 + t6) * t2 * t1
Julia(evalc(Im(tanh(r+i*sqrt(-1)))), optimize = true);
t1 = sin(i)
t2 = cos(i)
t4 = sinh(r)
t5 = t4 ^ 2
t6 = t2 ^ 2
t9 = 0.1e1 / (t5 + t6) * t2 * t1
=#
function _complex_kernel(::typeof(tanh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-one(T), zero(T)) :
               Complex{DoubleFloat{T}}(one(T), zero(T))
    end
    rea, ima = 2*real(x), 2*imag(x)
    den = cosh(rea) + cos(ima)
    if T === Float32 && abs(HI(den)) < 0.125f0 && isfinite(x)
        wide = _tangent_near_pole(ComplexDF64(-imag(x), real(x)))
        return ComplexDF32(imag(wide), -real(wide))
    end
    rea = sinh(rea) / den
    ima = sin(ima) / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(csch(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(r)
t2 = cos(i)
t4 = t1 ^ 2
t5 = sin(i)
t6 = t5 ^ 2
t9 = 0.1e1 / (t4 + t6) * t2 * t1
Julia(evalc(Im(csch(r+i*sqrt(-1)))), optimize = true);
t1 = cosh(r)
t2 = sin(i)
t4 = sinh(r)
t5 = t4 ^ 2
t6 = t2 ^ 2
=#
function _complex_kernel(::typeof(csch), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-zero(T), -zero(T)) :
               Complex{DoubleFloat{T}}(zero(T), zero(T))
    end
    rea, ima = reim(x)
    den = cos(2*ima) - cosh(2*rea)
    rea, ima = 2*(sinh(rea)*cos(ima)), 2*(cosh(rea)*sin(ima))
    rea = -rea / den
    ima = ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(sech(r+i*sqrt(-1)))), optimize = true);
t1 = cos(i)
t2 = cosh(r)
t4 = sinh(r)
t5 = t4 ^ 2
t6 = t1 ^ 2
t9 = 0.1e1 / (t5 + t6) * t2 * t1
Julia(evalc(Im(sech(r+i*sqrt(-1)))), optimize = true);
t1 = sin(i)
t2 = sinh(r)
t4 = t2 ^ 2
t5 = cos(i)
t6 = t5 ^ 2
t10 = -0.1e1 / (t4 + t6) * t2 * t1
=#
function _complex_kernel(::typeof(sech), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return zero(Complex{DoubleFloat{T}})
    end
    rea, ima = reim(x)
    den = cos(2*ima) + cosh(2*rea)
    rea, ima = 2*(cos(ima)*cosh(rea)), 2*(sin(ima)*sinh(rea))
    rea = rea / den
    ima = -ima / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(coth(r+i*sqrt(-1)))), optimize = true);
t1 = sinh(r)
t2 = cosh(r)
t4 = t1 ^ 2
t5 = sin(i)
t6 = t5 ^ 2
t9 = 0.1e1 / (t4 + t6) * t2 * t1
Julia(evalc(Im(coth(r+i*sqrt(-1)))), optimize = true);
t1 = sin(i)
t2 = cos(i)
t4 = sinh(r)
t5 = t4 ^ 2
t6 = t1 ^ 2
t10 = -0.1e1 / (t5 + t6) * t2 * t1
=#
function _complex_kernel(::typeof(coth), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-one(T), -zero(T)) :
               Complex{DoubleFloat{T}}(one(T), zero(T))
    end
    rea, ima = 2*real(x), 2*imag(x)
    den = cos(ima) - cosh(rea)
    rea = -sinh(rea) / den
    ima = sin(ima) / den
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(arcsin(r+i*sqrt(-1)))), optimize = true);
t2 = (r + 1) ^ 2
t3 = i ^ 2
t5 = sqrt(t2 + t3)
t7 = (r - 1) ^ 2
t9 = sqrt(t7 + t3)
t11 = asin(-t5 / 2 + t9 / 2)
t12 = -t11
Julia(evalc(Im(arcsin(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t3 = csgn(-1im * r + i)
t5 = (r + 1) ^ 2
t6 = i ^ 2
t8 = sqrt(t5 + t6)
t11 = (r - 1) ^ 2
t13 = sqrt(t11 + t6)
t18 = sqrt((t8 + t13) ^ 2 / 4 - 1)
t20 = log(t8 / 2 + t13 / 2 + t18)
t21 = t20 * t3
=#
function _complex_kernel(::typeof(asin), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(DoubleFloat{T}(T(-halfpi)), -real(x)) :
               Complex{DoubleFloat{T}}(DoubleFloat{T}(T(halfpi)), real(x))
    end
    rea, ima = reim(x)
    xp1sq = square(rea + 1)
    xm1sq = square(rea - 1)
    ysq = square(ima)
    xp1py = sqrt(xp1sq + ysq)
    xm1py = sqrt(xm1sq + ysq)
    rea = asin((xp1py - xm1py) * T(0.5))
    x = (xm1py + xp1py) * T(0.5)
    ima = sign(ima) * log(x + sqrt(square(x) - 1))
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(arccos(r+i*sqrt(-1)))), optimize = true);
t2 = (r + 1) ^ 2
t3 = i ^ 2
t5 = sqrt(t2 + t3)
t7 = (r - 1) ^ 2
t9 = sqrt(t7 + t3)
t11 = acos(-t5 / 2 + t9 / 2)
t12 = pi - t11
Julia(evalc(Im(arccos(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t3 = csgn(-1im * r + i)
t5 = (r + 1) ^ 2
t6 = i ^ 2
t8 = sqrt(t5 + t6)
t11 = (r - 1) ^ 2
t13 = sqrt(t11 + t6)
t18 = sqrt((t8 + t13) ^ 2 / 4 - 1)
t20 = log(t8 / 2 + t13 / 2 + t18)
t22 = -t20 * t3
=#
function _complex_kernel(::typeof(acos), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(DoubleFloat{T}(T(onepi)), real(x)) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), -real(x))
    end
    rea, ima = reim(x)
    xp1sq = square(rea + 1)
    xm1sq = square(rea - 1)
    ysq = square(ima)
    xp1py = sqrt(xp1sq + ysq)
    xm1py = sqrt(xm1sq + ysq)
    rea = acos((xp1py - xm1py) * T(0.5))
    x = (xm1py + xp1py) * T(0.5)
    ima = -sign(ima) * log(x + sqrt(square(x) - 1))
    return Complex{DoubleFloat{T}}(rea, ima)
end

#=
Julia(evalc(Re(arctan(r+i*sqrt(-1)))), optimize = true);
t2 = atan2(r, 1 - i)
t4 = atan2(-r, i + 1)
t6 = t2 / 2 - t4 / 2
Julia(evalc(Im(arctan(r+i*sqrt(-1)))), optimize = true);
t1 = r ^ 2
t3 = (i + 1) ^ 2
t6 = (i - 1) ^ 2
t10 = log(1 / (t1 + t6) * (t1 + t3))
t11 = t10 / 4
=#
function _complex_kernel(::typeof(atan), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(DoubleFloat{T}(T(-halfpi)), zero(DoubleFloat{T})) :
               Complex{DoubleFloat{T}}(DoubleFloat{T}(T(halfpi)), zero(DoubleFloat{T}))
    end
    rea, ima = reim(x)
    ima2 = square(ima)
    rea2 = square(rea)
    realpart = T(0.5)*(atan(2*rea/(1-rea2-ima2)) + (pi1o2(DoubleFloat{T})*(sign(rea2+ima2-1)+1)) * sign(rea))
    imagpart = (log(square(ima + 1) + rea2) - log(rea2 + square(1 - ima))) * T(0.25)
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

#=
Julia(evalc(Re(arccsc(r+i*sqrt(-1)))), optimize = true);
t1 = i ^ 2
t2 = r ^ 2
t3 = t1 + t2
t5 = 0.1e1 / t3 * r
t7 = (t5 + 1) ^ 2
t8 = t3 ^ 2
t10 = 0.1e1 / t8 * t1
t12 = sqrt(t7 + t10)
t14 = (t5 - 1) ^ 2
t16 = sqrt(t14 + t10)
t18 = asin(-t12 / 2 + t16 / 2)
t19 = -t18
Julia(evalc(Im(arccsc(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t2 = csgn(1im * r + i)
t3 = i ^ 2
t4 = r ^ 2
t5 = t3 + t4
t7 = 0.1e1 / t5 * r
t9 = (t7 + 1) ^ 2
t10 = t5 ^ 2
t12 = 0.1e1 / t10 * t3
t14 = sqrt(t9 + t12)
t17 = (t7 - 1) ^ 2
t19 = sqrt(t17 + t12)
t24 = sqrt((t14 + t19) ^ 2 / 4 - 1)
t26 = log(t14 / 2 + t19 / 2 + t24)
t28 = -t26 * t2
=#
function _complex_kernel(::typeof(acsc), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-zero(DoubleFloat{T}), -zero(DoubleFloat{T})) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), zero(DoubleFloat{T}))
    end
    return asin(inv(x))
end

#=
Julia(evalc(Re(arcsec(r+i*sqrt(-1)))), optimize = true);
t1 = i ^ 2
t2 = r ^ 2
t3 = t1 + t2
t5 = 0.1e1 / t3 * r
t7 = (t5 + 1) ^ 2
t8 = t3 ^ 2
t10 = 0.1e1 / t8 * t1
t12 = sqrt(t7 + t10)
t14 = (t5 - 1) ^ 2
t16 = sqrt(t14 + t10)
t18 = acos(-t12 / 2 + t16 / 2)
t19 = pi - t18
Julia(evalc(Im(arcsec(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t2 = csgn(1im * r + i)
t3 = i ^ 2
t4 = r ^ 2
t5 = t3 + t4
t7 = 0.1e1 / t5 * r
t9 = (t7 + 1) ^ 2
t10 = t5 ^ 2
t12 = 0.1e1 / t10 * t3
t14 = sqrt(t9 + t12)
t17 = (t7 - 1) ^ 2
t19 = sqrt(t17 + t12)
t24 = sqrt((t14 + t19) ^ 2 / 4 - 1)
t26 = log(t14 / 2 + t19 / 2 + t24)
t27 = t26 * t2
=#
function _complex_kernel(::typeof(asec), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(DoubleFloat{T}(halfpi), zero(DoubleFloat{T})) :
               Complex{DoubleFloat{T}}(DoubleFloat{T}(halfpi), -zero(DoubleFloat{T}))
    end
    return acos(inv(x))
end

#=
Julia(evalc(Re(arccot(r+i*sqrt(-1)))), optimize = true);
t2 = atan2(r, 1 - i)
t4 = atan2(-r, i + 1)
t6 = pi / 2 - t2 / 2 + t4 / 2
Julia(evalc(Im(arccot(r+i*sqrt(-1)))), optimize = true);
t1 = r ^ 2
t3 = (i + 1) ^ 2
t6 = (i - 1) ^ 2
t10 = log(1 / (t1 + t6) * (t1 + t3))
t12 = -t10 / 4
=#
function _complex_kernel(::typeof(acot), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-zero(DoubleFloat{T}), -zero(DoubleFloat{T})) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), zero(DoubleFloat{T}))
    end
    rea, ima = reim(x)
    ima2 = square(ima)
    rea2 = square(rea)
    den = rea2 + ima2
    realpart = (atanxy((1 + (ima/den)), (rea/den)) - atanxy((1 - (ima/den)), -(rea/den))) * 0.5
    imagpart = (log((square(ima - 1) + rea2)/den) - log((square(ima + 1) + rea2)/den)) * 0.25
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

#=
Julia(evalc(Re(arcsinh(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t2 = csgn(r + 1im * i)
t3 = r ^ 2
t5 = (i + 1) ^ 2
t7 = sqrt(t3 + t5)
t10 = (i - 1) ^ 2
t12 = sqrt(t3 + t10)
t17 = sqrt((t7 + t12) ^ 2 / 4 - 1)
t19 = log(t7 / 2 + t12 / 2 + t17)
t20 = t19 * t2
Julia(evalc(Im(arcsinh(r+i*sqrt(-1)))), optimize = true);
t1 = r ^ 2
t3 = (i + 1) ^ 2
t5 = sqrt(t1 + t3)
t7 = (i - 1) ^ 2
t9 = sqrt(t1 + t7)
t11 = asin(-t5 / 2 + t9 / 2)
t12 = -t11
=#

function _complex_kernel(::typeof(asinh), x::Complex{DoubleFloat{T}}) where {T}
    if isinf(x)
        return x
    end
    r, i = real(x), imag(x)
    signbit(r) && return - asinh(-x)
    r2 = r*r
    ip1sqr = (i + 1)^2
    sqrta = sqrt(r2 + ip1sqr)
    im1sqr = (i - 1)^2
    sqrtb = sqrt(r2 + im1sqr)
    t1 = sqrt((sqrta + sqrtb)^2 / 4 - 1)
    t2 = log(sqrta / 2 + sqrtb / 2 + t1)
    r = t2 * csgn(real(r + 1im * i), imag(r+1im * i))
    t3 = asin(-sqrta / 2 + sqrtb / 2)
    i = - t3
    return Complex{DoubleFloat{T}}(r, i)
end

#=

Julia(evalc(Re(arccosh(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t1 = -1im * r
t3 = csgn(t1 + 1im + i)
t5 = csgn(t1 + i)
t8 = (r + 1) ^ 2
t9 = i ^ 2
t11 = sqrt(t8 + t9)
t14 = (r - 1) ^ 2
t16 = sqrt(t14 + t9)
t21 = sqrt((t11 + t16) ^ 2 / 4 - 1)
t23 = log(t11 / 2 + t16 / 2 + t21)
t24 = t23 * t5 * t3
Julia(evalc(Im(arccosh(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t3 = csgn(-1im * r + 1im + i)
t5 = (r + 1) ^ 2
t6 = i ^ 2
t8 = sqrt(t5 + t6)
t10 = (r - 1) ^ 2
t12 = sqrt(t10 + t6)
t14 = acos(-t8 / 2 + t12 / 2)
t16 = (pi - t14) * t3
=#
function _complex_kernel(::typeof(acosh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-real(x), DoubleFloat{T}(T(onepi))) :
               Complex{DoubleFloat{T}}(real(x), zero(DoubleFloat{T}))
    end
    rea, ima = reim(x)
    t2 = (rea - 1) ^ 2
    t3 = ima ^ 2
    t5 = sqrt(t2 + t3)
    t8 = (rea + 1) ^ 2
    t10 = sqrt(t8 + t3)
    t15 = sqrt((t5 + t10) ^ 2 / 4 - 1)
    t17 = log(t5 / 2 + t10 / 2 + t15)
    t19 = acos(-t10 / 2 + t5 / 2)
    t19 = copysign(pi1o1(DoubleFloat{T}) - t19, ima)
    return Complex{DoubleFloat{T}}(t17, t19)
end

#=
Julia(evalc(Re(arctanh(r+i*sqrt(-1)))), optimize = true);
t2 = (r + 1) ^ 2
t3 = i ^ 2
t6 = (r - 1) ^ 2
t10 = log(1 / (t6 + t3) * (t2 + t3))
t11 = t10 / 4
Julia(evalc(Im(arctanh(r+i*sqrt(-1)))), optimize = true);
t2 = atan2(i, r + 1)
t4 = atan2(-i, 1 - r)
t6 = t2 / 2 - t4 / 2
=#

function _complex_kernel(::typeof(atanh), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-zero(DoubleFloat{T}), DoubleFloat{T}(T(halfpi))) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), DoubleFloat{T}(T(halfpi)))
    end
    rea, ima = reim(x)
    ima2 = square(ima)
    rea2 = square(rea)
    realpart = (log(square(rea + 1) + ima2) - log(square(rea) - 2*rea + ima2 + 1)) * 0.25
    imagpart = 0.5*(atan(2*ima/(1-rea2-ima2)) + (pi1o2(DoubleFloat{T})*(sign(rea2+ima2-1)+1)) * sign(ima))
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

#=

Julia(evalc(Re(arccsch(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t2 = csgn(1im * i - r)
t3 = r ^ 2
t4 = i ^ 2
t5 = t4 + t3
t6 = t5 ^ 2
t8 = 0.1e1 / t6 * t3
t10 = 0.1e1 / t5 * i
t12 = (-t10 + 1) ^ 2
t14 = sqrt(t8 + t12)
t17 = (-t10 - 1) ^ 2
t19 = sqrt(t8 + t17)
t24 = sqrt((t14 + t19) ^ 2 / 4 - 1)
t26 = log(t14 / 2 + t19 / 2 + t24)
t28 = -t26 * t2
Julia(evalc(Im(arccsch(r+i*sqrt(-1)))), optimize = true);
t1 = r ^ 2
t2 = i ^ 2
t3 = t2 + t1
t4 = t3 ^ 2
t6 = 0.1e1 / t4 * t1
t8 = 0.1e1 / t3 * i
t10 = (-t8 + 1) ^ 2
t12 = sqrt(t10 + t6)
t14 = (-t8 - 1) ^ 2
t16 = sqrt(t6 + t14)
t18 = asin(-t12 / 2 + t16 / 2)
t19 = -t18
=#
function _complex_kernel(::typeof(acsch), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-zero(DoubleFloat{T}), -zero(DoubleFloat{T})) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), zero(DoubleFloat{T}))
    end
    rea, ima = reim(x)
    t1 = square(ima)
    t2 = square(rea)
    t3 = t1 + t2
    t4 = inv(t3)
    t6 = square(t2)
    t8 = square(t1 - 1)
    t13 = square(t3)
    t14 = inv(t13)
    t16 = t14 * (t6 + t8 + 2 * (t1 + 1) * t2)
    t16 = sqrt(sqrt(t16))
    t23 = atanxy(1 + t14 * (-t1 + t2), -2 * t14 * ima * rea)
    t24 = t23 / 2
    t25 = cos(t24)
    t28 = square(t4 * rea + t25 * t16)
    t30 = sin(t24)
    t33 = square(t4 * ima - t30 * t16)
    t35 = log(t28 + t33)/2
    t37 = t16 * t3
    t44 = atanxy((t25 * t37 + rea) * t4, (t30 * t37 - ima) * t4)
    return Complex{DoubleFloat{T}}(t35, t44)
end

#=

Julia(evalc(Re(arcsech(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t1 = i ^ 2
t2 = r ^ 2
t5 = csgn(1im * t1 + 1im * t2 + -1im * r - i)
t7 = csgn(1im * r + i)
t9 = t1 + t2
t11 = 0.1e1 / t9 * r
t13 = (t11 + 1) ^ 2
t14 = t9 ^ 2
t16 = 0.1e1 / t14 * t1
t18 = sqrt(t13 + t16)
t21 = (t11 - 1) ^ 2
t23 = sqrt(t21 + t16)
t28 = sqrt((t18 + t23) ^ 2 / 4 - 1)
t30 = log(t18 / 2 + t23 / 2 + t28)
t32 = -t30 * t7 * t5
Julia(evalc(Im(arcsech(r+i*sqrt(-1)))), optimize = true);
Warning, type signature [complex] for function sqrt is not recognized
Warning, the function names {csgn} are not recognized in the target language
t1 = i ^ 2
t2 = r ^ 2
t5 = csgn(1im * t1 + 1im * t2 + -1im * r - i)
t6 = t1 + t2
t8 = 0.1e1 / t6 * r
t10 = (t8 + 1) ^ 2
t11 = t6 ^ 2
t13 = 0.1e1 / t11 * t1
t15 = sqrt(t10 + t13)
t17 = (t8 - 1) ^ 2
t19 = sqrt(t17 + t13)
t21 = acos(-t15 / 2 + t19 / 2)
t23 = (pi - t21) * t5
=#
function _complex_kernel(::typeof(asech), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), DoubleFloat{T}(T(halfpi))) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), -DoubleFloat{T}(T(halfpi)))
    end
    return log((sqrt(1-square(x))+1)/x)
end

#=
Julia(evalc(Re(arccoth(r+i*sqrt(-1)))), optimize = true);
t2 = (r + 1) ^ 2
t3 = i ^ 2
t6 = (r - 1) ^ 2
t10 = log(1 / (t6 + t3) * (t2 + t3))
t11 = t10 / 4
Julia(evalc(Im(arccoth(r+i*sqrt(-1)))), optimize = true);
t2 = atan2(i, r + 1)
t4 = atan2(i, r - 1)
t6 = t2 / 2 - t4 / 2
=#
function _complex_kernel(::typeof(acoth), x::Complex{DoubleFloat{T}}) where {T<:IEEEFloat}
    if isinf(x)
        return signbit(HI(real(x))) ? Complex{DoubleFloat{T}}(-zero(DoubleFloat{T}), -zero(DoubleFloat{T})) :
               Complex{DoubleFloat{T}}(zero(DoubleFloat{T}), zero(DoubleFloat{T}))
    end
    rea, ima = reim(x)
    rea2 = square(rea)
    ima2 = square(ima)
    den = rea2 + ima2
    num = den + 1
    num1 = num + 2*rea
    num2 = num - 2*rea
    realpart = (log(num1/den) - log(num2/den)) * 0.25
    num1 = rea / den
    num2 = ima / den
    imagpart = (atanxy(num1 + 1, -num2) - atanxy(1 - num1, num2)) * 0.5
    return Complex{DoubleFloat{T}}(realpart, imagpart)
end

struct _ComplexScalar{F}
    operation::F
end

@inline (k::_ComplexScalar)(x) = _complex_kernel(k.operation, x)

struct _ComplexWide{F}
    operation::F
end

@inline function _complex_word128(x)
    h, l = HILO(x)
    high, low = Float128(h), Float128(l)
    combined = iszero(l) ? high : high + low
    return combined, combined - high == low
end

@static if VERSION < v"1.12"
    const _COMPLEX_BIG_PRECISION_LOCK = ReentrantLock()

    # Base's complex MPFR operations allocate at the current precision.
    # Protect these package fallbacks from one another on older Julia,
    # where that setting is process-wide.
    function _with_complex_big_precision(f, p)
        return lock(_COMPLEX_BIG_PRECISION_LOCK) do
            setprecision(f, BigFloat, p)
        end
    end
else
    _with_complex_big_precision(f, p) = setprecision(f, BigFloat, p)
end

@noinline function _complex_big(f, x::Complex{T}) where {T<:DoubleFloat}
    a, b = reim(x)
    p = max(256, _exact_precision(a) + 64, _exact_precision(b) + 64)
    return _with_complex_big_precision(p) do
        result = f(complex(_exactbig(a, p), _exactbig(b, p)))
        complex(T(real(result)), T(imag(result)))
    end
end

@inline function (k::_ComplexWide)(x::Complex{T}) where {T<:DoubleFloat}
    a, exact_a = _complex_word128(real(x))
    b, exact_b = _complex_word128(imag(x))
    exact_a && exact_b || return _complex_big(k.operation, x)
    result = k.operation(complex(a, b))
    return complex(_normalized_from_quad(T, real(result)), _normalized_from_quad(T, imag(result)))
end

# The complex Float128 inverse circular functions can produce different low
# words across platforms. Use the high-precision kernel for these wide routes.
@inline (k::_ComplexWide{F})(x::ComplexDF64) where {F<:Union{typeof(asin),typeof(acos)}} =
    _complex_big(k.operation, x)

const _COMPLEX_WIDE = (
    csc, cot, csch, coth, asin, acos, acsc, asec, asinh, acosh, atanh, acsch,
)
const _COMPLEX_WIDE_HALF = (log, sin, tan, tanh)

@inline _complex_scalar_window(f, x) = false
@inline _complex_scalar_window(::Union{typeof(csc),typeof(cot)}, x::ComplexDF64) =
    _batch_complex_circular_double_range(x)
@inline _complex_scalar_window(::Union{typeof(csch),typeof(coth)}, x::ComplexDF64) =
    _batch_complex_hyp_double_range(x)
@inline _complex_scalar_window(::Union{typeof(acos),typeof(acosh)}, x::ComplexDF64) =
    abs(HI(real(x))) <= 0.75 && 0.25 <= abs(HI(imag(x))) <= 0.75

@inline _complex_wide_admits(f, x) = isfinite(x) && !iszero(x) && !_complex_scalar_window(f, x)

@inline function _complex_routes(f, ::Type{T}) where {T<:DoubleFloat}
    band = (-0.75, 0.75)
    scalar_band = (f === csch || f === coth) && T === Double64 ? (-5.0, 5.0) : band
    scalar = _host_elementary_route("scalar complex kernel", Returns(true), _ComplexScalar(f), (-Inf, Inf), scalar_band)
    if any(g -> f === g, _COMPLEX_WIDE) ||
       (T !== Double64 && f === atan) ||
       (T === Double16 && any(g -> f === g, _COMPLEX_WIDE_HALF))
        wide = _host_elementary_route(
            "wide principal complex kernel",
            x -> _complex_wide_admits(f, x),
            _ComplexWide(f),
            (-Inf, Inf),
            band,
        )
        return wide, scalar
    end
    return (scalar,)
end

for f in (
    :exp, :log, :sin, :cos, :tan, :csc, :sec, :cot, :sinh, :cosh, :tanh, :csch, :sech, :coth, :asin,
    :acos, :atan, :acsc, :asec, :acot, :asinh, :acosh, :atanh, :acsch, :asech, :acoth,
)
    @eval begin
        @inline routes(::typeof($f), ::Type{Complex{T}}) where {T<:DoubleFloat} = _complex_routes($f, T)
        @inline Base.$f(x::Complex{T}) where {T<:DoubleFloat} = evaluate(routes($f, Complex{T}), x)
    end
end

@inline routes(::typeof(sqrt), ::Type{ComplexDF64}) = (
    _host_elementary_route("ComplexF128 square root", Returns(true), _ComplexScalar(sqrt),
        (-Inf, Inf), (-0.75, 0.75); precondition = "Each component representable in Float128"),
)
Base.sqrt(x::ComplexDF64) = evaluate(routes(sqrt, ComplexDF64), x)

# The measured rectangles stay in the positive real kernels, including
# after doubling. In the double-angle quotients cosh(2h) >= cosh(2.2) > 4,
# so either sign of the circular term leaves the denominator away from zero.
@inline _batch_complex_range(z) = _batch_hyp_range(real(z)) & _batch_trig_range(imag(z))
@inline _batch_complex_circular_range(z) = _batch_trig_range(real(z)) & _batch_hyp_range(imag(z))
@inline _batch_complex_circular_double_range(z) = _batch_bounded(real(z), 0.005, 0.045) & _batch_hyp_range(imag(z))
@inline _batch_complex_hyp_double_range(z) = _batch_hyp_range(real(z)) & _batch_bounded(imag(z), 0.005, 0.045)

# Scaling by 2 is exact in these ranges. The finite DD product with a
# zero low limb also canonicalizes the low limb's zero sign.
@inline _batch_twice(x) = _batch_mul(Double64(2.0), x)

@inline function _batch_complex_square(z)
    a, b = reim(z)
    return ComplexDF64(_batch_sub(_batch_square(a), _batch_square(b)), _batch_mul(_batch_twice(a), b))
end
@inline _batch_complex_abs2(z) = _batch_add(_batch_square(real(z)), _batch_square(imag(z)))

@inline function _batch_complex_exp(z)
    w = _batch_exp(real(z))
    s, c = _batch_sincos(imag(z))
    return ComplexDF64(_batch_mul(w, c), _batch_mul(w, s))
end

@inline function _batch_complex_sin(z)
    s, c = _batch_sincos(real(z))
    sh, ch = _batch_sinhcosh(imag(z))
    return ComplexDF64(_batch_mul(s, ch), _batch_mul(c, sh))
end
@inline function _batch_complex_cos(z)
    s, c = _batch_sincos(real(z))
    sh, ch = _batch_sinhcosh(imag(z))
    return ComplexDF64(_batch_mul(c, ch), _batch_mul(-s, sh))
end
@inline function _batch_complex_sinh(z)
    sh, ch = _batch_sinhcosh(real(z))
    s, c = _batch_sincos(imag(z))
    return ComplexDF64(_batch_mul(sh, c), _batch_mul(ch, s))
end
@inline function _batch_complex_cosh(z)
    sh, ch = _batch_sinhcosh(real(z))
    s, c = _batch_sincos(imag(z))
    return ComplexDF64(_batch_mul(ch, c), _batch_mul(sh, s))
end

@inline function _batch_complex_tan(z)
    s, c = _batch_sincos(_batch_twice(real(z)))
    sh, ch = _batch_sinhcosh(_batch_twice(imag(z)))
    den = _batch_add(c, ch)
    return ComplexDF64(_batch_div(s, den), _batch_div(sh, den))
end
@inline function _batch_complex_cot(z)
    s, c = _batch_sincos(_batch_twice(real(z)))
    sh, ch = _batch_sinhcosh(_batch_twice(imag(z)))
    den = _batch_sub(c, ch)
    return ComplexDF64(_batch_div(-s, den), _batch_div(sh, den))
end
@inline function _batch_complex_csc(z)
    a, b = reim(z)
    s, c = _batch_sincos(a)
    sh, ch = _batch_sinhcosh(b)
    den = _batch_sub(_batch_cos(_batch_twice(a)), _batch_cosh(_batch_twice(b)))
    return ComplexDF64(
        _batch_div(-_batch_twice(_batch_mul(s, ch)), den),
        _batch_div(_batch_twice(_batch_mul(c, sh)), den),
    )
end
@inline function _batch_complex_sec(z)
    a, b = reim(z)
    s, c = _batch_sincos(a)
    sh, ch = _batch_sinhcosh(b)
    den = _batch_add(_batch_cos(_batch_twice(a)), _batch_cosh(_batch_twice(b)))
    return ComplexDF64(
        _batch_div(_batch_twice(_batch_mul(c, ch)), den),
        _batch_div(_batch_twice(_batch_mul(s, sh)), den),
    )
end
@inline function _batch_complex_tanh(z)
    sh, ch = _batch_sinhcosh(_batch_twice(real(z)))
    s, c = _batch_sincos(_batch_twice(imag(z)))
    den = _batch_add(ch, c)
    return ComplexDF64(_batch_div(sh, den), _batch_div(s, den))
end
@inline function _batch_complex_coth(z)
    sh, ch = _batch_sinhcosh(_batch_twice(real(z)))
    s, c = _batch_sincos(_batch_twice(imag(z)))
    den = _batch_sub(c, ch)
    return ComplexDF64(_batch_div(-sh, den), _batch_div(s, den))
end
@inline function _batch_complex_csch(z)
    a, b = reim(z)
    sh, ch = _batch_sinhcosh(a)
    s, c = _batch_sincos(b)
    den = _batch_sub(_batch_cos(_batch_twice(b)), _batch_cosh(_batch_twice(a)))
    return ComplexDF64(
        _batch_div(-_batch_twice(_batch_mul(sh, c)), den),
        _batch_div(_batch_twice(_batch_mul(ch, s)), den),
    )
end
@inline function _batch_complex_sech(z)
    a, b = reim(z)
    sh, ch = _batch_sinhcosh(a)
    s, c = _batch_sincos(b)
    den = _batch_add(_batch_cos(_batch_twice(b)), _batch_cosh(_batch_twice(a)))
    return ComplexDF64(
        _batch_div(_batch_twice(_batch_mul(c, ch)), den),
        -_batch_div(_batch_twice(_batch_mul(s, sh)), den),
    )
end

for (scalar, kernel, eligible, result) in (
    (square, _batch_complex_square, _batch_complex_range, ComplexDF64),
    (abs2, _batch_complex_abs2, _batch_complex_range, Double64),
    (exp, _batch_complex_exp, _batch_complex_range, ComplexDF64),
    (sin, _batch_complex_sin, _batch_complex_circular_range, ComplexDF64),
    (cos, _batch_complex_cos, _batch_complex_circular_range, ComplexDF64),
    (sinh, _batch_complex_sinh, _batch_complex_range, ComplexDF64),
    (cosh, _batch_complex_cosh, _batch_complex_range, ComplexDF64),
    (tan, _batch_complex_tan, _batch_complex_circular_double_range, ComplexDF64),
    (cot, _batch_complex_cot, _batch_complex_circular_double_range, ComplexDF64),
    (csc, _batch_complex_csc, _batch_complex_circular_double_range, ComplexDF64),
    (sec, _batch_complex_sec, _batch_complex_circular_double_range, ComplexDF64),
    (tanh, _batch_complex_tanh, _batch_complex_hyp_double_range, ComplexDF64),
    (coth, _batch_complex_coth, _batch_complex_hyp_double_range, ComplexDF64),
    (csch, _batch_complex_csch, _batch_complex_hyp_double_range, ComplexDF64),
    (sech, _batch_complex_sech, _batch_complex_hyp_double_range, ComplexDF64),
)
    @eval routes(::typeof($scalar), ::Type{ComplexDF64}, ::_BatchCall{$result,Nothing}) = _BatchKernel($eligible, $kernel)
end
