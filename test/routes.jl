module RouteTests

using DoubleFloats, Test
using DoubleFloats: Batch, Route, _BatchKernel, bounded, evaluate, exact, forward,
    guarantee, isnormalized, lattice, route, routes, sampled
using ..Main: SplitMix64, exactbig, relerr, unitfloat!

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
const EXPLOG_OPS = (exp, exp2, exp10, expm1, log, log2, log10, log1p)
const HYPERBOLIC_OPS = (sinh, cosh, tanh, csch, sech, coth)

function fixture(f, ::Type{T}) where {T<:Union{DoubleFloat,GPUDouble32}}
    arity = f === fma ? 3 : f in (+, -, *, /, ^) ? 2 : 1
    F = typeof(HI(zero(T)))
    rng = SplitMix64(0xa821 + sizeof(F))
    function operand()
        h = F(0.5 + 1.5 * unitfloat!(rng))
        f ∉ (sqrt, log, log2, log10, log1p) && unitfloat!(rng) < 0.5 && (h = -h)
        return T(h, F((unitfloat!(rng) - 0.5) * Float64(eps(h)) / 2))
    end
    inputs = if f === ^
        [(T(1.125 + 0.35 * unitfloat!(rng)),
            isodd(i) ? T(3) : T(0.2 + 0.7 * unitfloat!(rng))) for i in 1:20_000]
    else
        [ntuple(_ -> operand(), arity) for _ in 1:10_000]
    end
    if T === Double32 && f in EXPLOG_OPS
        # A sparse tail defeats exact promotion even inside the head band.
        push!(inputs, (T(F(0.75), nextfloat(zero(F))),))
        push!(inputs, (T(F(0.03125)),))
    end
    if T === Double64 && f in EXPLOG_OPS
        edges = if f === exp
            (-675.0, 0.0, 705.0)
        elseif f === exp2
            (-970.0, 0.0, 1023.5)
        elseif f in (log, log2)
            (0x1p-600, 0x1p600)
        elseif f === expm1
            (-0x1p-105, 0x1p-105, 0.75, 1.0)
        elseif f === log1p
            (-0.125, 0.0, 0.125)
        else
            ()
        end
        append!(inputs, [(T(x),) for x in edges])
    end
    if T === Double64 && f in HYPERBOLIC_OPS
        for x in (0.0, 1.0, nextfloat(1.0), 37.5, 708.5, 709.0, 710.25)
            push!(inputs, (T(x),), (T(-x),))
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

# Each concrete declaration must supply a fixture. Reflection keeps the
# property suite in sync with scalar and batch declarations.
function subjects()
    declarations = []
    for method in methods(routes)
        _, callable, input, mode... = Base.unwrap_unionall(method.sig).parameters
        callable === Any && continue # the two empty fallbacks
        declared_input = only(input.parameters)
        types = isconcretetype(declared_input) ? (declared_input,) : (Double16, Double32, Double64, GPUDouble32)
        for op in Base.uniontypes(callable), T in types
            Base.issingletontype(op) || error("route tests need a concrete declaration for $method")
            signature = Tuple{typeof(routes),op,Type{T},mode...}
            typeintersect(method.sig, signature) === Union{} && continue
            push!(declarations, (op.instance, T, map(T -> T(), mode)...))
        end
    end
    return unique!(declarations)
end

head_in((lo, hi), args) = lo <= HI(first(args)) <= hi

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
                    admitted && @test isnormalized(r.kernel(args...))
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
                    admitted && @test isnan(HI(first(args))) || head_in(r.valid, args)
                end
            end
        end
    end
end

allocates(x) = @allocated toy(x)

@testset "route evaluation and queries" begin
    @test routes(sin, Double64) === ()
    @test guarantee(sin, Double64) === nothing
    @test route(sin, Double64(1)) === nothing
    @test route(toy, Double64(-0.0)) === TOY_ROUTES[2]
    @test route(toy, Double64(Inf)) === TOY_ROUTES[1]
    @test route(toy, Double64[0, 1, 2, Inf]) == ("small" => 0.5,)
    @test route(toy, Double64[]) == ("small" => 0.0,)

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
    @test guarantee(sin, Double64, TOY_ROUTES[3]) === nothing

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

end # module
