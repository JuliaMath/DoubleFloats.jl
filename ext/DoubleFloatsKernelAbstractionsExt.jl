module DoubleFloatsKernelAbstractionsExt

using DoubleFloats: DoubleFloats, two_sum_, two_prod_
using KernelAbstractions: Backend, @kernel, @index, allocate, synchronize
import KernelAbstractions

const PROBE_TABLE = (0.25f0, 0.5f0, 1f0, 2f0)

@kernel function _float_probe!(out, input)
    i = @index(Global, Linear)
    @inbounds begin
        a = input[1, i]
        b = input[2, i]
        c = input[3, i]

        p = a * b
        s, se = two_sum_(a, b)
        t, te = two_prod_(a, b)
        out[1, i] = s
        out[2, i] = se
        out[3, i] = t
        out[4, i] = te
        out[5, i] = fma(a, b, -p)
        out[6, i] = p + c
        out[7, i] = sqrt(abs(a))
        out[8, i] = a / b
        out[9, i] = a
        out[10, i] = a * c
        out[11, i] = PROBE_TABLE[1 + ((i - 1) & 3)]
    end
end

@kernel function _int_probe!(out, input)
    i = @index(Global, Linear)
    @inbounds begin
        x = input[i]
        out[i] = (x * x) ⊻ (x >> 33)
    end
end

function _run_probe(kernel, backend, input, output_dims)
    x = allocate(backend, eltype(input), size(input))
    y = allocate(backend, eltype(input), output_dims)
    out = Array{eltype(input)}(undef, output_dims)
    GC.@preserve input out x y begin
        KernelAbstractions.copyto!(backend, x, input)
        kernel(backend)(y, x; ndrange = last(size(input)))
        KernelAbstractions.copyto!(backend, out, y)
        synchronize(backend)
    end
    return out
end

function _int64_works(backend)
    inputs = UInt64[0x932a765f1234ba80, 0x0000010010000001]
    results = try
        _run_probe(_int_probe!, backend, inputs, size(inputs))
    catch err
        err isa InterruptException && rethrow()
        return false
    end
    return results == [(x * x) ⊻ (x >> 33) for x in inputs]
end

# The first rows exercise even and odd midpoint significands, a
# contraction witness, subnormal operands and results, and transport.
function _float_inputs()
    ulp = eps(Float32)
    tiny = nextfloat(0f0)
    payload = reinterpret(Float32, 0xffc12345)
    input = permutedims(Float32[
        1f0               (ulp / 2f0)       0f0
        (1f0 + ulp)       (ulp / 2f0)       0f0
        -1f0              (-ulp / 2f0)      0f0
        -(1f0 + ulp)      (-ulp / 2f0)      0f0
        -0f0              0f0               0f0
        1.5f0             (1f0 + ulp)       0f0
        1.5f0             (1f0 + 3f0 * ulp) 0f0
        (1f0 + ulp)       (1f0 - ulp)      -1f0
        tiny              1f0               8388608f0
        floatmin(Float32) 1f0               0.5f0
        payload           1f0               1f0
    ])

    # Pairs with full significands and modestly different exponents.
    samples = Matrix{Float32}(undef, 3, 1024)
    for i in axes(samples, 2)
        a = reinterpret(Float32, 0x3f800000 | ((UInt32(i) * 0x0019660d) & 0x007fffff))
        b = reinterpret(Float32, 0x3e800000 | ((UInt32(i) * 0x003c6ef3) & 0x007fffff))
        samples[1, i] = isodd(i) ? a : -a
        samples[2, i] = (i & 2) == 0 ? b : -b
        samples[3, i] = 0f0
    end
    return hcat(input, samples)
end

_underflow_mode(result, expected) = result === expected ? :gradual : iszero(result) ? :flush : :unknown

_probe_exact(x) = Rational{BigInt}(x)
_probe_big(x) = BigFloat(x, RoundNearest; precision = 192)
_probe_round(x) = Float32(_probe_big(x), RoundNearest)

function DoubleFloats.devicecheck(backend::Backend)
    input = _float_inputs()
    out = _run_probe(_float_probe!, backend, input, (11, size(input, 2)))

    rounding = Tuple(out[1, 1:5]) === (1f0, 1f0 + 2eps(Float32), -1f0, -1f0 - 2eps(Float32), 0f0) &&
        Tuple(out[3, 6:7]) === (1.5f0 + 2eps(Float32), 1.5f0 + 4eps(Float32))
    contraction = out[6, 8] === 0f0
    underflow = (
        operand = _underflow_mode(out[10, 9], floatmin(Float32)),
        result = _underflow_mode(out[10, 10], floatmin(Float32) * 0.5f0),
    )
    transport = all(i -> out[9, i] === input[1, i], (5, 9, 11))
    tables = all(i -> out[11, i] === PROBE_TABLE[mod1(i, 4)], axes(out, 2))

    fma_ok = eft = sqrt_ok = div_ok = true
    for i in 12:size(input, 2)
        a, b = _probe_exact(input[1, i]), _probe_exact(input[2, i])
        p = a * b
        fma_ok &= _probe_exact(out[5, i]) == p - _probe_exact(_probe_round(p))
        eft &= _probe_exact(out[1, i]) + _probe_exact(out[2, i]) == a + b &&
            _probe_exact(out[3, i]) + _probe_exact(out[4, i]) == p
        sqrt_ok &= out[7, i] === Float32(sqrt(_probe_big(abs(a))), RoundNearest)
        div_ok &= out[8, i] === _probe_round(a / b)
    end

    return (rounding = rounding, fma = fma_ok, contraction = contraction, eft = eft,
        sqrt = sqrt_ok, div = div_ok, underflow = underflow, transport = transport,
        int64 = _int64_works(backend), tables = tables)
end

end
