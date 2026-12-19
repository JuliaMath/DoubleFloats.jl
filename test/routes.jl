module RouteTests

using DoubleFloats, Test
using DoubleFloats: Batch, Route, _BatchKernel, bounded, evaluate, exact, forward,
    guarantee, isnormalized, lattice, route, routes, sampled
using ..Main: SplitMix64, exactbig, relerr, unitfloat!, workingunit

# A scalar chain with a special-value route, a side of a seam, and a fallback.
# The batch predicate describes a partial domain, as in the production kernels.
const TOY_ROUTES = (
    Route("special", x -> !isfinite(HI(x)), abs, (-Inf, Inf), (-Inf, Inf),
        exact, forward, 0.0, false, "", "absolute value"),
    Route("negative", x -> signbit(HI(x)), -, (-Inf, 0.0), (-8.0, 0.0),
        bounded, forward, 0.0, false, "", "exact negation"),
    Route("nonnegative", Returns(true), identity, (0.0, Inf), (0.0, 8.0),
        sampled, forward, 1.0, false, "", "toy fixture"; samples = 17),
)
const TOY_BATCH = (Route("small", _BatchKernel(x -> abs(HI(x)) <= 1, abs),
    (-1.0, 1.0), (-1.0, 1.0), exact, forward, 0.0, true, "", "absolute value"),)

@testset "Available Double64 batch power routes" begin
    names = map(r -> r.name, routes(^, Double64, Batch()))
    @test names == (VERSION < v"1.11" ? ("fifth power",) : ("positive real power", "fifth power"))
end

toy(x::Double64) = evaluate(routes(toy, Double64), x)
DoubleFloats.routes(::typeof(toy), ::Type{Double64}) = TOY_ROUTES
DoubleFloats.routes(::typeof(toy), ::Type{Double64}, ::Batch) = TOY_BATCH

function fixture(::typeof(toy), ::Type{Double64}, mode...)
    inputs = Double64[-Inf, -8, -2, -1, -0.5, -0.0, 0.0, 0.5, 1, 2, 8, Inf, NaN]
    append!(inputs, (Double64(0.5, -eps(0.5) / 4), Double64(-0.5, eps(0.5) / 4)))
    seams = isempty(mode) ? ((2, 3, (Double64(0),)),) : ()
    function error(metric, x, computed)
        @assert metric === forward
        expected = abs(exactbig(x))
        return isequal(exactbig(computed), expected) ? 0.0 : relerr(computed, expected)
    end
    function distance(metric, x, a, b)
        @assert metric === forward
        return isequal(exactbig(a), exactbig(b)) ? 0.0 : relerr(a, exactbig(b))
    end
    within_bound(metric, bound, args...) = error(metric, args...) <= bound
    return (; inputs = map(x -> (x,), inputs), seams, error, distance, within_bound)
end

const ARITHMETIC_OPS = (+, -, *, /, inv, sqrt, fma)
const HYPERBOLIC_OPS = (sinh, cosh, tanh, csch, sech, coth)

const TRIG_OPS = (sin, cos, tan, cot, sincos, sinpi, cospi)
const TrigFunction = Union{typeof(cis),map(typeof, TRIG_OPS)...}
const INVERSE_TRIG_OPS = (asin, acos, atan, acsc, asec, acot)
const INVERSE_HYP_OPS = (asinh, acosh, atanh, acsch, asech, acoth)
const InverseElementaryFunction = Union{map(typeof, (INVERSE_TRIG_OPS..., INVERSE_HYP_OPS...))...}
const ENDPOINT_INSIDE = (asin, acos, atanh, asech)
const ENDPOINT_OUTSIDE = (acsc, asec, acosh, acoth)

normalized_result(x) = isnormalized(x)
normalized_result(x::Tuple) = all(normalized_result, x)
normalized_result(x::Complex) = isnormalized(real(x)) && isnormalized(imag(x))

function fixture(f::TrigFunction, ::Type{T}, mode...) where {T<:DoubleFloat}
    F = typeof(HI(one(T)))
    rng = SplitMix64(0x7619 + sizeof(F))
    inputs = Tuple{T}[]
    for (lo, hi) in ((0.0, 0.5), (0.5, 6.28125), (6.28125, 64.0)), _ in 1:10_000
        h = F(lo + (hi - lo) * unitfloat!(rng))
        h = unitfloat!(rng) < 0.5 ? -h : h
        push!(inputs, (T(h, F((unitfloat!(rng) - 0.5) * Float64(eps(h)))),))
    end
    for x in (-0.0, 0.0, -1.0, 1.0, -0.5, 0.5, -1.5, 1.5, NaN)
        push!(inputs, (T(F(x)),))
    end
    for edge in F.((DoubleFloats._trig_taylor_cutoff, 0.5, DoubleFloats._TRIG_CIRCULAR_LIMIT))
        for h in (prevfloat(edge), edge, nextfloat(edge)), sign in (-one(F), one(F))
            push!(inputs, (T(sign * h),), (T(sign * h, eps(h) / F(4)),))
        end
    end
    if T === Double64
        for n in 1:4
            h, l = HILO(T(n * BigFloat(pi) / 2))
            for tail in (prevfloat(l), l, nextfloat(l)), sign in (-1.0, 1.0)
                push!(inputs, (T(sign * h, sign * tail),))
            end
        end
        for h in (7.0, -7.0, 1.0e30, -1.0e100), l in (0x1p-120, -0x1p-120, 0.25)
            push!(inputs, (T(h, l),))
        end
    end
    if f in (sinpi, cospi)
        for h in F.((-2, -1.5, -1, -0.5, 0.5, 1, 1.5, 2, ldexp(1.0, precision(F) - 1)))
            for k in (precision(F) + 1):min(120, -exponent(floatmin(F))), sign in (-1, 1)
                push!(inputs, (T(h, F(ldexp(sign * 1.0, -k))),))
            end
        end
    end
    flush = Base.get_zero_subnormals()
    floor = exactbig(DoubleFloats.floatmin_full(T, flush ? :flush : :gradual))
    delta = BigFloat(flush ? floatmin(F) : nextfloat(zero(F)))
    unit = BigFloat(ldexp(1.0, 2 - 2 * precision(F)))
    function part_within_bound(bound, actual, expected)
        got = exactbig(actual)
        isequal(got, expected) && return true
        0 < abs(expected) < floor && return abs(got - expected) <= 4 * (delta + unit * abs(expected))
        abs(expected) > BigFloat(floatmax(F)) && return isinf(got) && signbit(got) == signbit(expected)
        return relerr(actual, expected) <= bound
    end
    function within_bound(metric, bound, x, actual)
        @assert metric === forward
        if f === cot && (bound == 0 || (T !== Double64 && actual == T(Inf) && iszero(x)))
            # The pole route retains the positive infinity convention.
            return actual == T(Inf) && abs(tan(exactbig(x))) <= BigFloat(eps(one(T)))
        end
        expected = f(exactbig(x))
        if actual isa Complex
            return part_within_bound(bound, real(actual), real(expected)) &&
                   part_within_bound(bound, imag(actual), imag(expected))
        end
        return all(part_within_bound(bound, a, b) for (a, b) in zip(Tuple(actual), Tuple(expected)))
    end
    return (; inputs, seams = (), distance = nothing, within_bound)
end

const GPU_ELEMENTARY_OPS = (sin, cos, sincos, tan, sinpi, cospi, sincospi, tanpi,
    asin, acos, atan, asec, acsc, acot, csc, sec, cot, sinh, cosh, tanh, asinh,
    acosh, atanh, asech, acsch, acoth, sech, csch, coth)
const GPUElementaryOp = Union{map(typeof, GPU_ELEMENTARY_OPS)...}

function fixture(f::GPUElementaryOp, ::Type{GPUDouble32})
    rng = SplitMix64(0xc134)
    inputs = Tuple{GPUDouble32}[]
    low, high = f in (asin, acos, atanh, asech) ? (0.01, 0.99) :
        f in (asec, acsc, acosh, acoth) ? (1.001, 17.0) :
        f in (sin, cos, sincos, tan) ? (0.001, 2048.0) : (0.001, 17.0)
    for _ in 1:10_000
        h = Float32(low + (high - low) * unitfloat!(rng))
        f ∉ (acosh, asech) && unitfloat!(rng) < 0.5 && (h = -h)
        l = Float32((unitfloat!(rng) - 0.5) * Float64(eps(h)))
        push!(inputs, (GPUDouble32(h, l),))
    end
    function within_bound(metric, bound, x, y)
        want = f(exactbig(x))
        return all(_forward_within_bound(GPUDouble32, bound, q, r) for (q, r) in zip(Tuple(y), Tuple(want)))
    end
    return (; inputs, seams = (), distance = nothing, within_bound)
end

function fixture(f::InverseElementaryFunction, ::Type{T}, mode...) where {T<:DoubleFloat}
    F = typeof(HI(one(T)))
    rng = SplitMix64(0x64a9 + sizeof(F))
    inputs = Tuple{T}[]
    interior = f in ENDPOINT_INSIDE
    exterior = f in ENDPOINT_OUTSIDE
    even_domain = f in (acosh, asech)
    bands = interior ? ((0.005, 0.5), (0.51, 0.93), (0.97, 0.9998)) :
            exterior ? ((1.0005, 1.03), (1.04, 2.0), (2.0, 64.0)) :
            ((0.005, 0.49), (0.5, 1.0), (1.0, 64.0))
    for (a, b) in bands, _ in 1:2_000
        h = F(a + (b - a) * unitfloat!(rng))
        h = !even_domain && unitfloat!(rng) < 0.5 ? -h : h
        x = T(h, F((unitfloat!(rng) - 0.5) * Float64(eps(h))))
        interior && abs(x) > one(T) && continue
        exterior && abs(x) < one(T) && continue
        push!(inputs, (x,))
    end
    push!(inputs, (T(F(NaN)),), (one(T),))
    even_domain || push!(inputs, (-one(T),))
    if !interior
        push!(inputs, (T(F(Inf)),))
        even_domain || push!(inputs, (T(F(-Inf)),))
    end
    exterior || push!(inputs, (zero(T),))
    if f === atan && T === Double64
        for h in (prevfloat(0x1p-53), 0x1p-53, nextfloat(0x1p-53))
            push!(inputs, (T(h),), (T(-h),))
        end
    end
    if f in (asinh, acosh) && T === Double64
        for h in (prevfloat(0x1p54), 0x1p54, nextfloat(0x1p54), floatmax(Float64))
            push!(inputs, (T(h),))
            even_domain || push!(inputs, (T(-h),))
        end
    end
    if interior || exterior
        boundary = F(1 + (interior ? -1 : 1) * DoubleFloats._ARCTRIG_ENDPOINT_LIMIT)
        for h in (prevfloat(boundary), boundary, nextfloat(boundary))
            push!(inputs, (T(h),))
            even_domain || push!(inputs, (T(-h),))
        end
        for k in (precision(F) + 1):min(120, -exponent(floatmin(F)))
            d = F(ldexp(interior ? -1.0 : 1.0, -k))
            push!(inputs, (T(one(F), d),))
            even_domain || push!(inputs, (T(-one(F), -d),))
        end
    end
    if T === Double64 && f in (asin, acos, acsc, asec, acosh, atanh, acsch, asech, acoth)
        for bits in (UInt64(1), UInt64(1) << 51, (UInt64(1) << 52) - 1)
            d = reinterpret(Float64, bits)
            if f !== acsch
                l = copysign(d, interior ? -1.0 : 1.0)
                push!(inputs, (DoubleFloats.unsafe_double(Float64, 1.0, l),))
                even_domain || push!(inputs, (DoubleFloats.unsafe_double(Float64, -1.0, -l),))
            end
            if f in (acsch, asech)
                push!(inputs, (DoubleFloats.unsafe_double(Float64, d, 0.0),))
                even_domain || push!(inputs, (DoubleFloats.unsafe_double(Float64, -d, 0.0),))
            end
        end
    end

    if !isempty(mode) && T === Double64 && f in INVERSE_HYP_OPS
        batch = only(routes(f, T, Batch()))
        a, b = batch.measured
        for h in range(a, b; length = 256)
            push!(inputs, (T(h, eps(h) / 4),))
        end
    end

    function reference(x)
        h, l = HILO(x)
        if T === Double64 && (issubnormal(h) || issubnormal(l))
            return setprecision(BigFloat, 1536) do
                decode(v) = issubnormal(v) ?
                    copysign(ldexp(BigFloat(reinterpret(UInt64, abs(v))), -1074), signbit(v) ? -1 : 1) : BigFloat(v)
                return f(decode(h) + decode(l))
            end
        end
        return f(exactbig(x))
    end
    within_bound(metric, bound, x, y) = _forward_within_bound(T, bound, y, reference(x))
    return (; inputs, seams = (), distance = nothing, within_bound)
end

function _forward_within_bound(::Type{T}, bound, actual, expected) where {T<:Union{DoubleFloat,GPUDouble32}}
    got = exactbig(actual)
    isequal(got, expected) && return true
    F = typeof(HI(one(T)))
    flush = Base.get_zero_subnormals()
    floor = exactbig(DoubleFloats.floatmin_full(T, flush ? :flush : :gradual))
    delta = BigFloat(flush ? floatmin(F) : nextfloat(zero(F)))
    unit = BigFloat(ldexp(1.0, 2 - 2 * precision(F)))
    0 < abs(expected) < floor && return abs(got - expected) <= 4 * (delta + unit * abs(expected))
    abs(expected) > BigFloat(floatmax(F)) && return isinf(got) && signbit(got) == signbit(expected)
    return relerr(actual, expected) <= bound
end

const WIDENED_ONLY_OPS = (exp, exp2, exp10, expm1, log, log2, log10, log1p, csc, sec)
const WidenedOnlyOp = Union{map(typeof, WIDENED_ONLY_OPS)...}

function fixture(f::WidenedOnlyOp, ::Type{T}, mode...) where {T<:Union{Double16,Double32}}
    F = typeof(HI(one(T)))
    rng = SplitMix64(0x613c + sizeof(F))
    bands = f in (log, log2, log10) ? ((0.125, 0.875), (0.9, 1.1), (1.125, 8.0)) :
            f === log1p ? ((-0.75, -0.07), (-0.06, 0.06), (0.07, 8.0)) :
            f === exp10 && T === Double16 ? ((-4.0, -3.25), (-2.0, 2.0), (3.25, 4.0)) :
            ((-2.0, -0.5), (-0.49, 0.49), (0.5, 2.0))
    inputs = Tuple{T}[]
    for (a, b) in bands, _ in 1:2_000
        h = F(a + (b - a) * unitfloat!(rng))
        push!(inputs, (T(h, F((unitfloat!(rng) - 0.5) * Float64(eps(h)))),))
    end
    if f in (exp, exp2)
        push!(inputs, (T(one(F), F(ldexp(1.0, -60))),))
    end
    for x in (zero(T), one(T), T(F(NaN)))
        push!(inputs, (x,))
    end
    within_bound(metric, bound, x, y) = _forward_within_bound(T, bound, y, f(exactbig(x)))
    return (; inputs, seams = (), distance = nothing, within_bound)
end

function fixture(f, ::Type{T}, mode...) where {T<:Union{DoubleFloat,GPUDouble32}}
    arity = f === fma ? 3 : f in (+, -, *, /) ? 2 : 1
    F = typeof(HI(zero(T)))
    rng = SplitMix64(0xa821 + sizeof(F))
    function operand()
        h = F(0.5 + 1.5 * unitfloat!(rng))
        f ∉ (sqrt, log, log2, log10, log1p) && unitfloat!(rng) < 0.5 && (h = -h)
        return T(h, F((unitfloat!(rng) - 0.5) * Float64(eps(h)) / 2))
    end
    inputs = [ntuple(_ -> operand(), arity) for _ in 1:10_000]
    if T === Double64 && f in HYPERBOLIC_OPS
        for x in (0.0, 1.0, nextfloat(1.0), 37.5, 708.5, 709.0, 710.25)
            push!(inputs, (T(x),), (T(-x),))
        end
    end
    if !isempty(mode) && T === Double64
        if f === log1p
            append!(inputs, [(T(x),) for x in range(0.005, 0.05; length = 256)])
        elseif f === expm1
            append!(inputs, [(T(x),) for x in range(0.03125, 0.0625; length = 256)])
        end
    end
    push!(inputs, ntuple(_ -> T(F(Inf)), arity))
    push!(inputs, ntuple(i -> T(i == 1 ? 1 : 0), arity))
    reference(args) = f(map(exactbig, Base.front(args))...)
    function error(metric, args...)
        @assert metric === forward
        computed = last(args)
        expected = reference(args)
        return isequal(exactbig(computed), expected) ? 0.0 : relerr(computed, expected)
    end
    mode = Base.get_zero_subnormals() ? :flush : :gradual
    floor = exactbig(DoubleFloats.floatmin_full(T, mode))
    delta = BigFloat(mode === :flush ? floatmin(F) : nextfloat(zero(F)))
    unit = BigFloat(ldexp(1.0, 2 - 2 * precision(F)))
    function within_bound(metric, bound, args...)
        expected = reference(args)
        computed = last(args)
        isequal(exactbig(computed), expected) && return true
        if metric === forward && 0 < abs(expected) < floor
            return abs(exactbig(computed) - expected) <= 4 * (delta + unit * abs(expected))
        end
        return relerr(computed, expected) <= bound
    end
    return (; inputs, seams = (), error, distance = nothing, within_bound)
end

function fixture(f, ::Type{Complex{T}}, mode...) where {T<:DoubleFloat}
    F = typeof(HI(one(T)))
    rng = SplitMix64(0x6ba3 + sizeof(F))
    function component()
        h = F(1.5 * unitfloat!(rng) - 0.75)
        return T(h, F((unitfloat!(rng) - 0.5) * Float64(eps(h))))
    end
    inputs = [(complex(component(), component()),) for _ in 1:2_000]
    if T === Double64 && (!isempty(mode) || f in (csc, cot, csch, coth))
        for (a, b) in zip(range(0.005, 0.045; length = 96), range(1.1, 5.0; length = 96))
            isempty(mode) || push!(inputs, (complex(T(a), T(b)),), (complex(T(b), T(a)),))
            if isempty(mode)
                z = f in (csc, cot) ? complex(T(a), T(b)) : complex(T(b), T(a))
                push!(inputs, (z,))
            end
        end
    end
    push!(inputs, (complex(zero(T), zero(T)),))
    bigcomplex(z) = complex(exactbig(real(z)), exactbig(imag(z)))
    flush = Base.get_zero_subnormals()
    floor = exactbig(DoubleFloats.floatmin_full(T, flush ? :flush : :gradual))
    delta = BigFloat(flush ? floatmin(F) : nextfloat(zero(F)))
    unit = BigFloat(workingunit(T))
    function within_bound(metric, bound, x, y)
        z = bigcomplex(x)
        want = f === square ? z * z : f(z)
        got = bigcomplex(y)
        isequal(got, want) && return true
        # At an exact pole, the scalar special-value policy may choose
        # signed infinities or NaNs for the undefined components.
        iszero(x) && !isfinite(want) && return !isfinite(got)
        scale = abs(want)
        err = abs(got - want)
        scale < floor && return err <= 4 * (delta + unit * scale)
        return err <= bound * unit * scale
    end
    return (; inputs, seams = (), distance = nothing, within_bound)
end

function fixture(f::Union{typeof(hypot),typeof(DoubleFloats._unit_pair)}, ::Type{Double64}, ::Batch)
    rng = SplitMix64(0x1128)
    inputs = Tuple{Double64,Double64}[]
    for _ in 1:2_000
        function operand()
            h = 0.25 + 7.7 * unitfloat!(rng)
            h = unitfloat!(rng) < 0.5 ? -h : h
            return Double64(h, (unitfloat!(rng) - 0.5) * eps(h))
        end
        push!(inputs, (operand(), operand()))
    end
    function within_bound(metric, bound, x, y, actual)
        a, b = exactbig(x), exactbig(y)
        h = hypot(a, b)
        if f === hypot
            return _forward_within_bound(Double64, bound, actual, h)
        end
        return _forward_within_bound(Double64, bound, first(actual), a / h) &&
               _forward_within_bound(Double64, bound, last(actual), b / h)
    end
    return (; inputs, seams = (), distance = nothing, within_bound)
end

function fixture(::typeof(^), ::Type{Double64}, ::Batch)
    inputs = Tuple{Double64,Union{Int,Double64}}[]
    for (x, y) in zip(range(1.1, 1.5; length = 512), range(0.2, 0.9; length = 512))
        push!(inputs, (Double64(x, eps(x) / 4), Double64(y)), (Double64(x, eps(x) / 4), 5))
    end
    exponent_value(x::Double64) = exactbig(x)
    exponent_value(x::Int) = x
    function within_bound(metric, bound, x, y, actual)
        return _forward_within_bound(Double64, bound, actual, exactbig(x)^exponent_value(y))
    end
    return (; inputs, seams = (), distance = nothing, within_bound)
end

function fixture(::typeof(^), ::Type{GPUDouble32})
    rng = SplitMix64(0x35f32)
    T = GPUDouble32
    inputs = [(T(Float32(0.25 + 4.0 * unitfloat!(rng))), T(Float32(16 * unitfloat!(rng) - 8)))
              for _ in 1:10_000]
    within_bound(metric, bound, x, y, actual) =
        _forward_within_bound(T, bound, actual, exactbig(x)^exactbig(y))
    return (; inputs, seams = (), distance = nothing, within_bound)
end

# Each concrete declaration must supply a fixture. Reflection keeps the
# property suite in sync with scalar and batch declarations.
function subjects()
    declarations = []
    for method in methods(routes)
        _, callable, input, mode... = Base.unwrap_unionall(method.sig).parameters
        callable === Any && continue
        !isempty(mode) && first(mode) !== Batch && continue
        declared_input = only(input.parameters)
        types = isconcretetype(declared_input) ? (declared_input,) : (Double16, Double32, Double64, GPUDouble32, ComplexDF16, ComplexDF32, ComplexDF64)
        for op in Base.uniontypes(callable), T in types
            Base.issingletontype(op) || error("route tests need a concrete declaration for $method")
            signature = Tuple{typeof(routes),op,Type{T},mode...}
            typeintersect(method.sig, signature) === Union{} && continue
            push!(declarations, (op.instance, T, map(T -> T(), mode)...))
        end
    end
    return unique!(declarations)
end

route_head(x) = HI(x)
route_head(x::Complex) = HI(real(x))
head_in((lo, hi), args) = lo <= route_head(first(args)) <= hi

@testset "route properties" begin
    declared = subjects()
    @test (toy, Double64) in declared
    @test (toy, Double64, Batch()) in declared
    for f in ARITHMETIC_OPS, T in (Double16, Double32, Double64, GPUDouble32)
        @test (f, T) in declared
        @test guarantee(f, T).metric === forward
    end
    for (f, T, mode...) in declared
        @testset "$f/$T/$mode" begin
            chain = routes(f, T, mode...)
            data = fixture(f, T, mode...)
            @testset "P-TOTAL" begin
                if isempty(mode)
                    @test last(chain).admits === Returns(true)
                    @test all(args -> route(f, args...) isa Route, data.inputs)
                end
            end
            @testset "P-NORM" begin
                for args in data.inputs, r in chain
                    admitted = isempty(mode) ? r === route(f, args...) : r.admits(args...)
                    admitted && @test normalized_result(r.kernel(args...))
                end
            end
            @testset "P-BOUND" begin
                for r in chain
                    @test r.valid[1] <= r.measured[1] <= r.measured[2] <= r.valid[2]
                    @test isfinite(r.bound) && r.bound >= 0
                    r.tier === exact && @test iszero(r.bound)
                    measured = filter(data.inputs) do args
                        admitted = isempty(mode) ? r === route(f, args...) : r.admits(args...)
                        return admitted && head_in(r.measured, args)
                    end
                    @test !isempty(measured)
                    @test all(args -> data.within_bound(r.metric, r.bound, args..., r.kernel(args...)), measured)
                    if f in (TRIG_OPS..., INVERSE_TRIG_OPS..., INVERSE_HYP_OPS...) && isempty(mode)
                        outside = filter(args -> r === route(f, args...) && !head_in(r.measured, args), data.inputs)
                        @test all(args -> data.within_bound(r.metric, r.bound, args..., r.kernel(args...)), outside)
                    end
                end
            end
            @testset "P-SEAM" begin
                for (left, right, args) in data.seams
                    a, b = chain[left], chain[right]
                    @test a.metric === b.metric
                    @test head_in(a.valid, args) && head_in(b.valid, args)
                    @test data.distance(a.metric, args..., a.kernel(args...), b.kernel(args...)) <= a.bound + b.bound
                end
            end
            @testset "P-IDENT" begin
                for r in filter(r -> r.identical, chain), args in filter(args -> r.admits(args...), data.inputs)
                    @test HILO(r.kernel(args...)) === HILO(f(args...))
                end
            end
            @testset "P-ADMIT" begin
                for args in data.inputs, r in chain
                    admitted = isempty(mode) ? r === route(f, args...) : r.admits(args...)
                    admitted && @test isnan(route_head(first(args))) || head_in(r.valid, args)
                end
            end
        end
    end
end

allocates(x) = @allocated toy(x)

@testset "route evaluation and queries" begin
    @test routes(identity, Double64) === ()
    @test guarantee(identity, Double64) === nothing
    @test route(identity, Double64(1)) === nothing
    @test route(toy, Double64(-0.0)) === TOY_ROUTES[2]
    @test route(toy, Double64(Inf)) === TOY_ROUTES[1]
    @test route(toy, Double64[0, 1, 2, Inf]) == ("small" => 0.5,)
    @test route(toy, Double64[]) == ("small" => 0.0,)
    @test route(acoth, Double64[1.0, 50.0]) == ("bounded Double64 acoth" => 0.5,)
    @test isempty(route(hypot, Double64[1, 2]))
    @test route(atan, Double64(0.5), Double64(1)) === nothing
    # Two arguments select the declaration for two, where there is one,
    # and otherwise the declaration by the one type.
    g = GPUDouble32(0.5f0)
    @test route(atan, g, g).kernel === DoubleFloats._gpu32_atan2
    @test route(atan, g).kernel !== DoubleFloats._gpu32_atan2
    @test route(^, g, g).kernel === DoubleFloats._gpu32_power
    @test guarantee(atan, GPUDouble32, GPUDouble32) isa DoubleFloats.Guarantee
    @test guarantee(atan, GPUDouble32, route(atan, g, g)) isa DoubleFloats.Guarantee
    @test guarantee(^, GPUDouble32, GPUDouble32) == guarantee(^, GPUDouble32)
    @test guarantee(identity, Double64, Double64) === nothing
    @test route(atan, g) isa DoubleFloats.Route
    @static if isdefined(Base, :ispublic)
        @test Base.ispublic(DoubleFloats, :Route) && Base.ispublic(DoubleFloats, :Guarantee)
    end
    @test_throws MethodError DoubleFloats.simdmap(hypot, Double64[3], 4.0)
    @test_throws MethodError DoubleFloats.simdmap!(hypot, Double64[0], Double64[3], 4.0)
    @test DoubleFloats.simdmap(abs, [-2, 0, 3]) == [2, 0, 3]
    xs = Double64.([0.5, 1.0, 1.5])
    @test DoubleFloats.simdmap(^, xs, 5) == xs .^ 5
    @test DoubleFloats.simdmap(sincos, xs) == sincos.(xs)

    report = guarantee(toy, Double64)
    @test report.tier === sampled
    @test report.metric === forward
    @test report.bound == 1.0
    @test report.measured == map(r -> r.measured, TOY_ROUTES)
    @test report.samples == 17
    @test report.source == ("absolute value", "exact negation", "toy fixture")
    @test isempty(report.preconditions)
    @test !occursin('\n', repr(report))
    @test guarantee(toy, Double64, TOY_ROUTES[3]).samples == 17
    @test guarantee(toy, Double64, only(TOY_BATCH)).tier === exact
    @test guarantee(identity, Double64, TOY_ROUTES[3]) === nothing

    lattice_route = Route("lattice", Returns(true), identity, (0.0, Inf), (0.0, 8.0),
        sampled, lattice, 2.0, false, "positive head", "toy fixture")
    mixed_report = DoubleFloats._route_guarantee((TOY_ROUTES[2], lattice_route))
    @test mixed_report.metric === nothing && mixed_report.bound === nothing
    @test mixed_report.preconditions == ("positive head",)
    @test mixed_report.samples === nothing
    lattice_report = DoubleFloats._route_guarantee((TOY_ROUTES[1], lattice_route))
    @test lattice_report.metric === lattice && lattice_report.bound == 2.0

    x = Double64(-0.5, eps(0.5) / 4)
    @test toy(x) === -x
    @test toy(Double64(-0.0)) === Double64(0)
    @test toy(Double64(-Inf)) === Double64(Inf)
    allocates(x)
    @test allocates(x) == 0
    ir, _ = only(Base.code_typed(toy, Tuple{Double64}))
    @test all(ir.code) do stmt
        !(stmt isa Expr && stmt.head in (:call, :invoke) && occursin("evaluate", sprint(show, stmt)))
    end

    binary = (
        Route("equal heads", (x, y) -> HI(x) == HI(y), +, (-Inf, Inf), (-1.0, 1.0),
            exact, forward, 0.0, false, "", "toy fixture"),
        Route("other heads", Returns(true), -, (-Inf, Inf), (-1.0, 1.0),
            exact, forward, 0.0, false, "", "toy fixture"),
    )
    @test evaluate(binary, Double64(1), Double64(1)) === Double64(2)
    @test evaluate(binary, Double64(1), Double64(0)) === Double64(1)
end

@testset "host trigonometric entry points" begin
    for f in TRIG_OPS
        @test guarantee(f, Double64).bound == DoubleFloats._ELEMENTARY_FORWARD_LIMIT
        for x in (Double64(Inf), Double64(-Inf))
            @test_throws DomainError f(x)
        end
        for (x,) in fixture(f, Double64).inputs
            @test isequal(f(x), route(f, x).kernel(x))
        end
    end
    for T in (Double16, Double32, Double64)
        @test isequal(sinpi(T(-1)), T(-0.0))
        @test isequal(sinpi(T(1)), T(0.0))
        @test isequal(cospi(T(-0.5)), T(0.0))
        @test cospi(T(1)) == -one(T)
        @test sinpi(T(0.5)) == one(T)
        @test isequal(acos(one(T)), zero(T))
        @test isequal(asec(one(T)), zero(T))
    end
end

end # module

@testset "route sources are published reports" begin
    root = pkgdir(DoubleFloats)
    sources = Set{String}()
    for (dir, _, files) in walkdir(joinpath(root, "src")), file in files
        endswith(file, ".jl") || continue
        for m in eachmatch(r"\"((?:docs|planning|test)/[^\"]+\.(?:md|txt|toml))\"", read(joinpath(dir, file), String))
            push!(sources, m.captures[1])
        end
    end
    @test !isempty(sources)
    @test all(s -> startswith(s, "docs/") && isfile(joinpath(root, s)), sources)
    @test DoubleFloats.route(sin, Double64(0.5)).source == "docs/reports/routes.md"
end
