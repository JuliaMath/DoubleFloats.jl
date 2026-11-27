for (F, D) in ((:Float64, :Double64), (:Float32, :Double32), (:Float16, :Double16))
    @eval begin
        function $D(x::BigFloat)
            hi = $F(x)
            lo = $F(x - hi)
            return $D(hi, lo)
        end
        $D(x::BigInt) = $D(BigFloat(x))
    end
end

Double64(x::Int128) = Double64(BigInt(x))
Double32(x::Int128) = Double32(BigInt(x))
Double16(x::Int128) = Double16(BigInt(x))

# constants for BigFloat precision are > 2*significandbits(DoubleT)
Double64(x::Irrational{S}) where {S} = Double64(BigFloat(x; precision = 250))
Double32(x::Irrational{S}) where {S} = Double32(BigFloat(x; precision = 122))
Double16(x::Irrational{S}) where {S} = Double16(BigFloat(x; precision = 60))

Double64(x::Rational{S}) where {S} = Double64(BigFloat(x; precision = 250))
Double32(x::Rational{S}) where {S} = Double32(BigFloat(x; precision = 122))
Double16(x::Rational{S}) where {S} = Double16(BigFloat(x; precision = 60))

Complex{Double64}(x::T) where {T<:AbstractIrrational} = Complex(Double64(x))
Complex{Double32}(x::T) where {T<:AbstractIrrational} = Complex(Double32(x))
Complex{Double16}(x::T) where {T<:AbstractIrrational} = Complex(Double16(x))
