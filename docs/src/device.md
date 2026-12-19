# Computing on devices

`Double32` and `GPUDouble32` both store two `Float32` words in eight bytes.
Use the [carrier](glossary.md#glossary-carrier) `GPUDouble32` for the device operations listed under [Support](#Support)
when one `Float32` word is insufficient. Its methods use `Float32`
arithmetic and fixed-width integers, and also run on the CPU for
comparison with `HILO`.

An explicit `CuArray{Double32}` upload keeps the element type. Each call
then uses the applicable CUDA method. Some `Double32` methods widen to
`Float64` or call host libraries, so device support depends on the
operation.

## Existing Double32 calls on CUDA

Loading DoubleFloats with CUDA.jl 5 or 6 enables CUDA kernel methods for
`acosh(::Double32)`, `asech(::Double32)`, `atan(::Complex{Double32})`,
`inv(::Double32)`, and `hypot(::Double32, ::Double32)`, and for the exact
quotient and remainder functions described below. Existing calls keep
their argument and result types. The kernels compute with `GPUDouble32`
internally. Complex `abs` uses the `hypot` method.

```julia
using CUDA, DoubleFloats

x = CuArray(Double32[1, 2, 3])
y = acosh.(x)  # CuArray{Double32}
```

The exact quotient and remainder functions of `Double32` (`div`, `fld`,
`cld`, `rem`, `mod`, `divrem`, `fldmod`) also compute with `GPUDouble32`
on CUDA, in `Float32` words and fixed-width integers. They return the
same words as on the CPU.

On CUDA, real `acosh` returns NaN below 1, and real `asech` returns NaN
outside `[0, 1]`. On the CPU, these inputs raise `DomainError` even when
CUDA is loaded.

## Typed upload and download

Convert existing host pairs to `GPUDouble32` before uploading with
`CuArray{GPUDouble32}`. For finite `Double32` values, the conversion and
typed transfer preserve both words.

```julia
using CUDA, DoubleFloats

host = GPUDouble32.([df32"0.1", df32"0.25"])
device = CuArray{GPUDouble32}(host)
@assert HILO.(Array(device)) == HILO.(host)

result = Array(sinpi.(2f0 .* device))
```

## Processing Float32 inputs

For a single pass over a `CuArray{Float32}`, fuse the conversion with
the calculation.

```julia
using CUDA, DoubleFloats

x = CuArray(Float32[0.1, 0.2, 0.3])
y = sin.(GPUDouble32.(x))
```

Broadcast fusion runs both operations in one CUDA kernel. Each thread
loads a four-byte `Float32`, pairs it with a zero low word, and computes
`sin` in `GPUDouble32`. The output is a `CuArray{GPUDouble32}` and the
conversion needs no intermediate array.
[Julia broadcast fusion](https://docs.julialang.org/en/v1/manual/functions/#man-vectorized) ·
[CUDA array programming](https://cuda.juliagpu.org/stable/usage/array/)

Convert before the operation to get two-word arithmetic.
`GPUDouble32.(sin.(x))` computes `sin` in `Float32` first and then
converts the rounded result.

For values that stay in two-word arithmetic across kernels, use a
`CuArray{GPUDouble32}` to preserve both words between calls. Arithmetic
with a `GPUDouble32` already promotes `Float32` operands such as `2f0`.

## Mixing with other types

| Operand | With a `GPUDouble32` |
|:--|:--|
| `Float32`, `Float16`, `Bool`, fixed-width integer | Promoted exactly to `GPUDouble32` |
| `Float64`, `Float128`, `BigFloat` | Rounded to `GPUDouble32` |
| `Double32`, `Double16` | `GPUDouble32` |
| `Double64` | `Double64` |

An operand of another type, on either side, is converted as
`GPUDouble32(x)` converts it: to the nearest `Double32`, then to the
carrier. `GPUDouble32(x)` accepts a `Float16`, `Float64`, `Float128`,
`BigFloat`, `Double16`, or `Double64`, and each of those types constructs
from a `GPUDouble32` as it does from the `Double32` of equal value.
`convert` follows the constructors. Comparison with a `Float64`, a
`Float128`, or a `BigFloat` uses the exact values and converts nothing.

Conversion from a `Float64` uses `Float64` arithmetic. In a device kernel
it needs a device that has it; where `Float64` is unavailable, write the
constant as `0.5f0` or `gpu32"0.1"`, or convert on the host.

Conversion to a fixed-width integer has two forms.

| Call | Non-integer, NaN, or out of range | Where |
|:--|:--|:--|
| `Int32(x)`, `trunc(Int32, x)`, `floor`, `ceil`, `round` | Rounds as named, saturates, NaN gives zero | Host and device |
| `convert(Int32, x)` | `InexactError`, as for `Double32` | Host only |

`convert` is what storing into an integer array calls, so on the host a
value that is not an integer is not stored silently truncated. A device
kernel uses the first form, which does not throw.

## Literals and angles

Use `0.5f0` for a single-word constant. Use `gpu32"0.1"` when the decimal
should be represented as a pair. The macro parses the decimal at
expansion time, so kernel execution does no string parsing. A bare
floating literal such as `0.1` has type `Float64`.

For an angle in turns, use `sinpi(2f0 * turns)` to reduce the angle
directly without first rounding it in radians.

```jldoctest
julia> using DoubleFloats

julia> turns = gpu32"0.25";

julia> HILO(sinpi(2f0 * turns))
(1.0f0, 0.0f0)
```

## Precision floors

The nominal precision is 48 bits. Forward-error bounds use a working
unit of `2^-46`. `GPUDouble32` has the full-precision floors of
`Double32` in each underflow mode.
[Precision near underflow](characteristics.md#Precision-near-underflow)

Load `KernelAbstractions` and call `DoubleFloats.devicecheck(backend)` to
test for flushing of subnormal operands or results. Use the flush floor
if either is flushed. Below the applicable floor, fewer low-word bits
are available.

```jldoctest
julia> using DoubleFloats

julia> Float32(DoubleFloats.floatmin_full(GPUDouble32, :gradual)) == Float32(0x1p-102)
true

julia> Float32(DoubleFloats.floatmin_full(GPUDouble32, :flush)) == Float32(0x1p-78)
true
```

## Support

For operations with several routes, the table shows the weakest
guarantee [tier](glossary.md#glossary-tier) and the largest bound in the shared metric.
Use `DoubleFloats.guarantee(f, GPUDouble32)` to see measured ranges and
preconditions.

The device square root returns NaN for a negative argument.

```jldoctest
julia> using DoubleFloats

julia> isnan(sqrt(GPUDouble32(-1)))
true
```

```@eval
Main.DeviceSupport.support_table()
```

The device contract covers the declared real operations and
`atan(::Complex{GPUDouble32})`. The qualification records also include
arithmetic, conversions, and comparisons beyond the route table. Each
record identifies the backend, underflow mode, tested revision, and scope.

```@eval
Main.DeviceSupport.qualification_table()
```
