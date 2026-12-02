# Computing on devices

`GPUDouble32` is an eight-byte scalar made of two `Float32` words. Use it
for kernels that need more precision than a single `Float32` word. The
same type also runs on the host, where you can compare results using
`HILO`.

## Typed upload and download

Convert host values to `GPUDouble32` before uploading. For finite
`Double32` values, the conversion preserves both words. Specify the
element type in the backend's array constructor so the transfer keeps
the pair layout. This example uses CUDA.jl.

```julia
using CUDA, DoubleFloats

host = GPUDouble32.([df32"0.1", df32"0.25"])
device = CuArray{GPUDouble32}(host)
@assert HILO.(Array(device)) == HILO.(host)

result = Array(sinpi.(2f0 .* device))
```

## Literals and angles

Use `0.5f0` for a single-word constant. Use `gpu32"0.1"` when the decimal
should be represented as a pair. The macro parses the decimal at
expansion time, so kernel execution does no string parsing. A bare
floating literal such as `0.1` has type `Float64`.

`sinpi(x)` computes `sin(π*x)`. For an angle in turns, pass twice the
number of turns. This lets the kernel reduce the angle without first
forming a rounded radian value.

```jldoctest
julia> using DoubleFloats

julia> turns = gpu32"0.25";

julia> HILO(sinpi(2f0 * turns))
(1.0f0, 0.0f0)
```

## Precision floors

The nominal precision is 48 bits and the working unit is `2^-46`.
`DoubleFloats.floatmin_full` gives the smallest positive power of two
at which the pair retains its full precision in each mode.

| Underflow mode | Full-precision floor | Query |
|:--|:--|:--|
| Gradual underflow | `2^-102` | `DoubleFloats.floatmin_full(GPUDouble32, :gradual)` |
| Flush subnormals to zero | `2^-78` | `DoubleFloats.floatmin_full(GPUDouble32, :flush)` |

Below the floor, fewer low-word bits are available. The floor measures
where full pair precision begins. The backend's `devicecheck` result
identifies which mode to use.

```jldoctest
julia> using DoubleFloats

julia> Float32(DoubleFloats.floatmin_full(GPUDouble32, :gradual)) == Float32(0x1p-102)
true

julia> Float32(DoubleFloats.floatmin_full(GPUDouble32, :flush)) == Float32(0x1p-78)
true
```

## Support

The route table shows the scalar guarantees declared for `GPUDouble32`.
For an operation with several routes, it shows the weakest tier and the
largest bound in the shared metric. Forward error bounds use working
units. Query `DoubleFloats.guarantee(f, GPUDouble32)` for measured ranges
and preconditions.

```@eval
Main.DeviceSupport.support_table()
```

The device records below list the backend, underflow mode and scope
verified on the tested revision. Complex and special functions have no
declared device routes. Full release-candidate qualification is pending.

```@eval
Main.DeviceSupport.qualification_table()
```
