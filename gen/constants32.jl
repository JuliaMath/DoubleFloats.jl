module Constants32

const Q = Rational{BigInt}
const OUTPUT = joinpath(@__DIR__, "..", "src", "constants", "generated32.jl")
power2(n) = (big(2) // big(1))^n

function directed(f)
    lo = setrounding(f, BigFloat, RoundDown)
    hi = setrounding(f, BigFloat, RoundUp)
    return Q(lo), Q(hi)
end

function atan_inverse_bounds(denominator)
    x = inv(Q(denominator))
    power = x
    k = 1
    total = zero(Q)
    while true
        total += power / k
        power *= -x^2
        k += 2
        next = power / k
        abs(next) < power2(-1024) && return extrema((total, total + next))
    end
end

function machin_bounds()
    a, b = atan_inverse_bounds(5)
    c, d = atan_inverse_bounds(239)
    return (16a - 4d, 16b - 4c)
end

# Best approximations of the second kind occur at convergents. Keep the
# first one beyond the denominator limit to certify where the search ends.
function convergents(x::Q, limit)
    a, b = numerator(x), denominator(x)
    pp, p = big(0), big(1)
    qq, q = big(1), big(0)
    result = Tuple{BigInt,BigInt}[]
    while b != 0
        c, r = divrem(a, b)
        pp, p = p, c*p + pp
        qq, q = q, c*q + qq
        push!(result, (p, q))
        q >= limit && return result
        a, b = b, r
    end
    error("directed endpoint exhausted before the denominator limit")
end

function lattice_separation(lo::Q, hi::Q, limit)
    left, right = convergents(lo, limit), convergents(hi, limit)
    @assert left == right && length(left) >= 2
    p, q = left[end-1]
    low, high = q*lo - p, q*hi - p
    @assert low * high > 0
    return min(abs(low), abs(high))
end

# Sum floor((a*i+b)/m) for 0 <= i < n, with signed a and b. After removing
# complete multiples of m, exchanging the axes of the integer count gives
# the next Euclidean step.
function floor_sum(n, m, a, b)
    result = big(0)
    while true
        aq, a = fldmod(a, m)
        bq, b = fldmod(b, m)
        result += aq * n * (n - 1) ÷ 2 + bq * n
        y = a * n + b
        y < m && return result
        n, b = divrem(y, m)
        m, a = a, m
    end
end

function assert_no_grid_hits(period, offset, n)
    multiplier = power2(149)
    denominator = big(1) << 425
    alo = floor(BigInt, period[1] * multiplier * denominator)
    ahi = ceil(BigInt, period[2] * multiplier * denominator)
    # Pad each centre by 2^-349 in the original input units.
    blo = floor(BigInt, (offset[1] - power2(-349)) * multiplier * denominator)
    bhi = ceil(BigInt, (offset[2] + power2(-349)) * multiplier * denominator)
    hits = floor_sum(n, denominator, ahi, bhi) + floor_sum(n, denominator, -alo, -blo) + n
    @assert hits == 0 "a trigonometric class cut touches the lattice"
end

function certify_reduction(pibounds)
    lo, hi = pibounds
    ml, mh = machin_bounds()
    @assert ml <= lo <= hi <= mh
    @assert lattice_separation(ml, mh, big(1) << 276) > power2(-278)
    # The largest argument is below 2^128, so the omitted 2/pi suffix
    # changes quotient units by less than 2^(128-576).
    table_lo = floor(BigInt, (big(1) << 577) / hi)
    table_hi = floor(BigInt, (big(1) << 577) / lo)
    @assert table_lo == table_hi && ndigits(table_lo; base = 2) == 576
    @assert power2(128) * (2 / lo - table_lo * power2(-576)) < power2(-448)

    δ = power2(-149)
    overflow = power2(128) - power2(103)
    last_pair = overflow - power2(79)
    cuts = (
        (directed(() -> asin(BigFloat(δ/2))), false),
        (directed(() -> asin(BigFloat(δ/2))), true),
        (directed(() -> atan(BigFloat(δ/2))), false),
        (directed(() -> atan(BigFloat(inv(overflow)))), true),
        (directed(() -> atan(BigFloat(inv(last_pair)))), true),
    )
    for ((lower, upper), shifted) in cuts
        phase_lo, phase_hi = shifted ? (lo/2, hi/2) : (zero(Q), zero(Q))
        assert_no_grid_hits(pibounds, (phase_lo + lower, phase_hi + upper), big(1) << 127)
        assert_no_grid_hits(pibounds, (phase_lo - upper, phase_hi - lower), big(1) << 127)
    end
    return ntuple(i -> UInt32((table_lo >> (32*(18-i))) & 0xffffffff), 18)
end

function split_down(value::Q, keep)
    f = BigFloat(value, RoundDown)
    iszero(f) && return 0f0
    e = exponent(f) + 1 - keep
    return Float32(ldexp(BigFloat(floor(BigInt, ldexp(f, -e))), e), RoundDown)
end

function cody_waite(pibounds)
    lo, hi = pibounds ./ 2
    grid = power2(-48)
    # Cap the split at six words and keep exact products for the first
    # two. Trailing terms are multiplied using TwoProd in the reducer.
    for bits in 20:-1:1
        limit = 1 << bits
        separation = grid * lattice_separation(lo/(2grid), hi/(2grid), 2limit + 1)
        tail = lo
        fields = Float32[]
        for i in 1:6
            word = split_down(tail, i <= 2 ? 24 - bits : 24)
            push!(fields, word)
            tail -= Q(word)
            if limit * (tail + hi - lo) < separation * power2(-51)
                @assert i >= 3 && all(w -> w >= floatmin(Float32), fields)
                return limit, Tuple(fields), separation
            end
        end
    end
    error("no six-word Cody–Waite band satisfies the reduction budget")
end

function split_nearest(value::Q, n)
    return ntuple(n) do _
        w = Float32(BigFloat(value, RoundNearest), RoundNearest)
        value -= Q(w)
        w
    end
end

function certified_words((lo, hi), n)
    result = split_nearest(lo, n)
    @assert result === split_nearest(hi, n)
    approximation = sum(Q, result)
    @assert max(abs(approximation-lo), abs(approximation-hi)) <= max(abs(lo), abs(hi)) * power2(2 - 24n)
    return result
end

function quotient_interval((a, b), (c, d))
    @assert 0 < c <= d
    return extrema((a/c, a/d, b/c, b/d))
end

function certify_series()
    r = big(1) // 32
    t = big(1) // 15
    z = big(4) // 5
    @assert r^9 / factorial(big(9)) / (1-r/10) < power2(-60)
    @assert (big(1)//2)^17 / factorial(big(17)) / (1 - big(1)//36) < power2(-60)
    @assert 2t^17 / (17*(1-t^2)) < power2(-65)
    @assert r^15 / 15 < power2(-75)
    @assert z^19 / factorial(big(19)) < power2(-60)
    @assert z^20 / factorial(big(20)) < power2(-65)
    t = big(173) // 1000
    @assert t^30 / (31 * (1 - t^2)) < power2(-77)
    r = big(22) // 1000
    @assert r^10 / factorial(big(10)) / (1 - r/11) < power2(-76)
    return nothing
end

literal(x::Float32) = "reinterpret(Float32, $(repr(reinterpret(UInt32, x))))"
literal(x::UInt32) = repr(x)
literal(x::Int) = string(x)
literal(x::Tuple) = "(" * join(literal.(x), ", ") * ",)"

function emit(io, name, value)
    if value isa Tuple && length(value) > 6
        println(io, "const ", name, " = (")
        for item in value
            println(io, "    ", literal(item), ',')
        end
        println(io, ')')
    else
        println(io, "const ", name, " = ", literal(value))
    end
end

function generate(path::AbstractString = OUTPUT)
    return setprecision(BigFloat, 1536) do
        pibounds = directed(() -> BigFloat(pi))
        words = certify_reduction(pibounds)
        limit, cw, separation = cody_waite(pibounds)
        ln2 = directed(() -> log(BigFloat(2)))
        ln10 = directed(() -> log(BigFloat(10)))
        log_overflow = directed(() -> log(BigFloat(power2(128) - power2(103))))
        log_zero = (-150 * ln2[2], -150 * ln2[1])
        log2e = (inv(ln2[2]), inv(ln2[1]))
        log2ten = (ln10[1]/ln2[2], ln10[2]/ln2[1])
        as_pair(n) = certified_words((Q(n), Q(n)), 2)
        certify_series()
        open(path, "w") do io
            println(io, "# Generated by gen/constants32.jl. IEEE Float32 words are stored as bits.")
            println(io, "# Cody–Waite grid 2^-48. Quantization error below 2^-51 times the certified separation.")
            emit(io, :_GPU32_CODY_WAITE_LIMIT, limit)
            emit(io, :_GPU32_CODY_WAITE_PI2, cw)
            println(io, "# 576 bits of 2/pi, most significant limb first.")
            emit(io, :_GPU32_TWO_OVER_PI, words)
            emit(io, :_GPU32_PI, certified_words(pibounds, 3))
            emit(io, :_GPU32_LN2, certified_words(ln2, 3))
            emit(io, :_GPU32_LN10, certified_words(ln10, 3))
            emit(io, :_GPU32_LOG2_E, certified_words(log2e, 3))
            emit(io, :_GPU32_LOG2_TEN, certified_words(log2ten, 3))
            println(io, "# Overflow and zero cuts for exp, exp2, and exp10 respectively.")
            emit(io, :_GPU32_EXP_OVERFLOW, map(limits -> certified_words(limits, 3),
                (log_overflow, quotient_interval(log_overflow, ln2), quotient_interval(log_overflow, ln10))))
            emit(io, :_GPU32_EXP_ZERO, map(limits -> certified_words(limits, 3),
                (log_zero, (Q(-150), Q(-150)), quotient_interval(log_zero, ln10))))
            emit(io, :_GPU32_EXP2_TABLE, ntuple(i -> certified_words(directed(() -> exp2(BigFloat((i-1)//16))), 2), 16))
            emit(io, :_GPU32_POWER_TABLE, ntuple(i -> certified_words(directed(() -> exp2(BigFloat((i-1)//16))), 3), 16))
            emit(io, :_GPU32_POWER_LOG_COEFFS, ntuple(15) do i
                c = Q(2 // (2i-1))
                certified_words((c, c), 3)
            end)
            emit(io, :_GPU32_POWER_EXP_COEFFS, ntuple(10) do i
                k = i - 1
                d = factorial(big(k))
                certified_words((ln2[1]^k / d, ln2[2]^k / d), 3)
            end)
            emit(io, :_GPU32_LOG_TABLE, ntuple(i -> certified_words(directed(() -> log(BigFloat(1+(i-1)//16))), 2), 17))
            emit(io, :_GPU32_ATAN_TABLE, ntuple(i -> certified_words(directed(() -> atan(BigFloat((i-1)//16))), 2), 17))
            emit(io, :_GPU32_EXP_COEFFS, ntuple(i -> as_pair(inv(factorial(big(i)) // big(1))), 8))
            emit(io, :_GPU32_EXPM1_COEFFS, ntuple(i -> as_pair(inv(factorial(big(i)) // big(1))), 16))
            emit(io, :_GPU32_ATANH_COEFFS, ntuple(i -> as_pair(2 // (2i-1)), 8))
            emit(io, :_GPU32_ATAN_COEFFS, ntuple(i -> as_pair((-1)^(i-1) // (2i-1)), 7))
            emit(io, :_GPU32_SIN_COEFFS, ntuple(i -> as_pair((-1)^(i-1) // factorial(big(2i-1))), 9))
            emit(io, :_GPU32_COS_COEFFS, ntuple(i -> as_pair((-1)^(i-1) // factorial(big(2i-2))), 10))
        end
        return (; limit, words = length(cw), limbs = length(words), separation)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    report = generate(isempty(ARGS) ? OUTPUT : only(ARGS))
    println("Cody–Waite limit ", report.limit, "; π/2 words ", report.words, "; Payne–Hanek limbs ", report.limbs)
end

end # module
