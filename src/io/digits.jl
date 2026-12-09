# Decimal digits with an exponent locating the decimal point:
# (false, "125", 0) denotes 0.125, and (true, "125", 2) denotes -12.5.
function _decimal_digits(text::AbstractString)
    negative = startswith(text, '-')
    marker = findfirst(==('e'), text)
    start = negative ? 2 : 1
    mantissa = SubString(text, start, marker === nothing ? lastindex(text) : marker - 1)
    exponent = marker === nothing ? 0 : parse(Int, SubString(text, marker + 1))
    point = findfirst(==('.'), mantissa)
    exponent += point === nothing ? length(mantissa) : point - 1
    untrimmed = replace(mantissa, "." => "")
    first_digit = findfirst(!=('0'), untrimmed)
    first_digit === nothing && return (; negative, digits = "0", exponent = 1)
    digits = rstrip(SubString(untrimmed, first_digit), '0')
    return (; negative, digits, exponent = exponent - first_digit + 1)
end

@inline _decimal_candidate(b::BigFloat, n::Int) = Printf.@sprintf("%.*e", n - 1, b)

function _exact_decimal(x::DoubleFloat)
    n, scale, _ = Base.decompose(x)
    coefficient = scale < 0 ? BigInt(n) * big(5)^(-scale) : BigInt(n) << scale
    digits = string(coefficient)
    exponent = length(digits) + min(scale, 0)
    return (; negative = signbit(HI(x)), digits = rstrip(digits, '0'), exponent)
end

"""
    _shortest(x)

Return a sign, decimal digits, and a decimal point position. Parsing the
result recovers the normalized value and the sign of zero. Near the
working precision the digits are found by a short search. For more widely
separated words the search jumps to the required precision, and an exact
terminating decimal bounds the search even at the extremes of the range.
"""
function _shortest(x::DoubleFloat{F}) where {F<:IEEEFloat}
    hi = HI(x)
    if !isfinite(hi) || iszero(hi)
        return (; negative = signbit(hi) && !isnan(hi),
            digits = isnan(hi) ? "NaN" : isinf(hi) ? "Inf" : "0", exponent = 1)
    end

    lo = LO(x)
    if iszero(lo) && abs(hi) <= maxintfloat(F) && isinteger(hi)
        digits = string(abs(trunc(Int64, hi)))
        return (; negative = signbit(hi), digits = rstrip(digits, '0'), exponent = length(digits))
    end

    if (F === Float16 || !iszero(lo)) && !Base.get_zero_subnormals()
        fast = _ryu_digits(hi, lo)
        fast === nothing || return fast
    end

    # A word's own shortest decimal sometimes also parses to the pair,
    # particularly for integers and values originally read from decimal.
    text = replace(string(hi), 'f' => 'e')
    isequal(tryparse(typeof(x), text), x) && return _decimal_digits(text)
    iszero(lo) && return _exact_decimal(x)

    b = _exactbig(x)
    first_count = 2 + floor(Int, precision(F) * log10(2))
    dense_limit = ceil(Int, 2precision(F) * log10(2)) + 3
    # The low word's spacing determines the absolute error we can allow.
    # Start nearby to avoid repeated decimal conversions of the same pair.
    low_spacing = max(exponent(lo), exponent(floatmin(F))) - precision(F) + 1
    span = exponent(hi) - low_spacing + 1
    estimated = ceil(Int, span * log10(2))
    if 0.125 <= abs(hi) <= 8 && estimated <= dense_limit
        candidate = _decimal_candidate(b, max(first_count, estimated))
        isequal(tryparse(typeof(x), candidate), x) && return _decimal_digits(candidate)
    end
    for n in max(first_count, estimated - 2):max(dense_limit, estimated + 2)
        candidate = _decimal_candidate(b, n)
        isequal(tryparse(typeof(x), candidate), x) && return _decimal_digits(candidate)
    end

    return _exact_decimal(x)
end

function _print_decimal(io::IO, value; upper_exponent::Int = 20)
    (; negative, digits, exponent) = value
    negative && print(io, '-')
    if digits == "Inf" || digits == "NaN"
        print(io, digits)
    elseif exponent - 1 < -5 || exponent - 1 > upper_exponent
        print(io, digits[1], '.', length(digits) == 1 ? "0" : SubString(digits, 2), 'e', exponent - 1)
    elseif exponent <= 0
        print(io, "0.", repeat("0", -exponent), digits)
    elseif exponent >= length(digits)
        print(io, digits, repeat("0", exponent - length(digits)), ".0")
    else
        print(io, SubString(digits, 1, exponent), '.', SubString(digits, exponent + 1))
    end
    return nothing
end

function _print_compact(io::IO, x::DoubleFloat)
    value = isfinite(x) && !iszero(x) ? _decimal_digits(_decimal_candidate(_exactbig(x), 6)) : _shortest(x)
    return _print_decimal(io, value; upper_exponent = 5)
end
