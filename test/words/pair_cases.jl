using DoubleFloats
using DoubleFloats: add_w, add_g, mul_w, mul_g, div_w, div_g,
    floor_w, floor_g, ceil_w, ceil_g, trunc_w, trunc_g, round_w, round_g, round_away_w, round_up_w

if FLUSHED
    include("fixtures.jl")
    include("../support/arithgrid.jl")
end

exactpair(x) = exactword(x[1]) + exactword(x[2])

function check_word_result(op, z, x, y, full, lattice, overflow, unit)
    h, l = z
    word = op(x[1], y[1])
    if !isfinite(x[1]) || !isfinite(y[1]) || (op === (/) && iszero(y[1]))
        return (isnan(word) ? isnan(h) : h === word) && l === zero(l)
    end
    r = op(exactpair(x), exactpair(y))
    isnan(h) && return false
    if abs(r) >= overflow * (1 + 8unit)
        return isinf(h) && signbit(h) == (r < 0) && l === zero(l)
    elseif isinf(h)
        return abs(r) > overflow * (1 - 8unit) && signbit(h) == (r < 0) && l === zero(l)
    elseif iszero(r)
        return iszero(h) && signbit(h) == signbit(word) && iszero(l)
    end
    normalized = h + l == h
    tolerance = 4unit * abs(r) + (abs(r) < full ? 4lattice : zero(lattice))
    return normalized && abs(exactpair(z) - r) <= tolerance
end

function pair_operands(::Type{F}) where {F}
    p = precision(F)
    emin, emax = exponent(floatmin(F)), exponent(floatmax(F))
    rng = SplitMix64(0xe472 + sizeof(F))
    min_high = emin + p + 2
    random_pair(e) = HILO(DoubleFloat{F}(randword(rng, F, e), randword(rng, F, e - p - 2)))
    grid = HILO.(arithgrid(DoubleFloat{F}))
    samples = map(1:3000) do i
        a = i <= 1000 ? min_high + Int(next!(rng) % p) : min_high + Int(next!(rng) % (emax - min_high))
        b = min_high + Int(next!(rng) % (emax - min_high))
        random_pair(a), random_pair(b)
    end
    return Iterators.flatten((Iterators.product(grid, grid), samples))
end

function check_pair_arithmetic(::Type{F}, cases) where {F}
    p = precision(F)
    unit = (big(2) // 1)^(2 - 2p)
    lattice = exactword(FLUSHED ? floatmin(F) : nextfloat(zero(F)))
    full = exactword(HI(DoubleFloats.floatmin_full(DoubleFloat{F}, FLUSHED ? :flush : :gradual)))
    overflow = exactword(floatmax(F)) + exactword(eps(floatmax(F))) / 2
    flushes_half = FLUSHED && F === Float16 && iszero(Base.inferencebarrier(floatmin(F)) * F(0.25))
    for (op, select, guard) in ((+, add_w, add_g), (*, mul_w, mul_g), (/, div_w, div_g))
        @testset "$op on $F" begin
            different = 0
            inaccurate = 0
            low_division_errors = 0
            for (x, y) in cases
                z = select(x..., y...)
                guarded = guard(x..., y...)
                if z !== guarded
                    iszero(different) && @info "word schedules differ" op F x y z guarded
                    different += 1
                end
                check_word_result(op, z, x, y, full, lattice, overflow, unit) && continue
                # Native half-precision flushing loses a subnormal
                # divisor tail as an operand or after scaling both pairs.
                tail_floor = abs(x[1]) >= DoubleFloats._big(F) ? 4lattice : lattice
                known_tail_loss = flushes_half && all(isfinite, y) && 0 < abs(exactword(y[2])) < tail_floor
                known_lift_loss = (F !== Float16 || flushes_half) && abs(x[1]) < F(full)
                if FLUSHED && op === (/) && (known_lift_loss || known_tail_loss) &&
                    isfinite(z[1]) && !iszero(z[1]) && z[1] + z[2] == z[1] &&
                    signbit(z[1]) == (signbit(x[1]) != signbit(y[1]))
                    low_division_errors += 1
                else
                    iszero(inaccurate) && @info "word result differs from the exact oracle" op F x y z
                    inaccurate += 1
                end
            end
            @test different == 0
            @test inaccurate == 0
            if FLUSHED && op === (/) && (F !== Float16 || flushes_half)
                @testset "flushed_division_accuracy" begin
                    if F === Float32
                        @test low_division_errors == 0
                    else
                        # These widths still use gradual-underflow scaling.
                        @test_broken low_division_errors == 0
                    end
                end
            end
        end
    end
end

function check_pair_rounding(::Type{F}, cases) where {F}
    rounding = ((floor_w, floor_g, r -> floor(BigInt, r)),
        (ceil_w, ceil_g, r -> ceil(BigInt, r)), (trunc_w, trunc_g, r -> trunc(BigInt, r)),
        (round_w, round_g, r -> round(BigInt, r)),
        (round_away_w, round_away_w, r -> round(BigInt, r, RoundNearestTiesAway)),
        (round_up_w, round_up_w, r -> round(BigInt, r, RoundNearestTiesUp)))
    p = precision(F)
    extra = [HILO(DoubleFloat{F}(h, l)) for h in F[-2.5, -1.5, -0.5, 0.5, 1.5, 2.5, -2^p, 2^p, -2^(p+2), 2^(p+2)]
        for l in F[-0.5, -eps(F)/8, 0, eps(F)/8, 0.5]]
    append!(extra, [HILO(DoubleFloat{F}(h, l)) for h in F[-2^(p+2), 2^(p+2)] for l in F[-1.5, 1.5]])
    inputs = unique!(append!(first.(collect(cases)), extra))
    for (select, guard, reference) in rounding
        @testset "$select on $F" begin
            bad = 0
            for x in inputs
                z = select(x...)
                right = if isfinite(x[1])
                    want = reference(exactpair(x))
                    if isinf(F(want))
                        z === (F(want), zero(F))
                    else
                        isfinite(z[1]) && exactpair(z) == want &&
                            (!iszero(z[1]) || signbit(z[1]) == signbit(x[1]))
                    end
                else
                    z === (x[1], zero(F))
                end
                guarded = guard(x...)
                if !(z === guarded && (!isfinite(x[1]) || z[1] + z[2] == z[1]) && right)
                    iszero(bad) && @info "word rounding differs from the exact oracle" select F x z guarded
                    bad += 1
                end
            end
            @test bad == 0
        end
    end
end

@testset "total word operations, $(FLUSHED ? "subnormals flushed" : "gradual underflow")" begin
    for F in (Float32, Float64, Float16)
        cases = pair_operands(F)
        check_pair_arithmetic(F, cases)
        check_pair_rounding(F, cases)
    end
end
