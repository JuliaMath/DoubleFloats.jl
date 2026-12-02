#   :asin, :acos, :atan, :acsc, :asec, :acot, in arctrig.jl

const _DOUBLE32_WIDENED = (:atan, :tan, :sinh, :cosh, :tanh)

for F in (# :mod2pi, :square, :cube, :sqrt,
    :sin,
    :cos,
    :tan,
    :csc,
    :sec,
    :cot,
    :sinh,
    :cosh,
    :tanh,
    :csch,
    :sech,
    :coth,
    :asinh,
    :acosh,
    :atanh,
    :acsch,
    :asech,
    :acoth,
)
    G = :(Base.$F)
    @eval begin
        if $(F ∉ _DOUBLE32_WIDENED)
            $G(x::Double32) = Double32($F(Double64(x)))
        end
        $G(x::Double16) = Double16($F(Double64(x)))
    end
end
