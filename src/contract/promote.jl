# Promotion never narrows: the common type of two operands holds every
# value of both, to rounding.
#
#   two pairs                      the pair of the wider word type
#   a pair and a machine float     the pair of the wider of the two word types,
#                                  so Double32 with Float64 is Double64
#   a pair and an integer, a rational, or an irrational
#                                  the pair's own type
#   a pair and a BigFloat          BigFloat
#
# The rule for Float128 is with the rest of the Quadmath code.

Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{DoubleFloat{G}}) where {F<:IEEEFloat,G<:IEEEFloat} =
    DoubleFloat{promote_type(F, G)}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{G}) where {F<:IEEEFloat,G<:IEEEFloat} =
    DoubleFloat{promote_type(F, G)}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{<:Union{Integer,Rational}}) where {F<:IEEEFloat} = DoubleFloat{F}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{<:AbstractIrrational}) where {F<:IEEEFloat} = DoubleFloat{F}
# Base promotes an irrational with any real type through Float64, which
# would make pi * Double32 a Double64.
Base.promote_rule(::Type{<:AbstractIrrational}, ::Type{DoubleFloat{F}}) where {F<:IEEEFloat} = DoubleFloat{F}
Base.promote_rule(::Type{DoubleFloat{F}}, ::Type{BigFloat}) where {F<:IEEEFloat} = BigFloat
# Base promotes BigInt with any AbstractFloat to BigFloat.
Base.promote_rule(::Type{BigInt}, ::Type{DoubleFloat{F}}) where {F<:IEEEFloat} = DoubleFloat{F}

Base.widen(::Type{DoubleFloat{Float16}}) = DoubleFloat{Float32}
Base.widen(::Type{DoubleFloat{Float32}}) = DoubleFloat{Float64}
Base.widen(::Type{DoubleFloat{Float64}}) = BigFloat
