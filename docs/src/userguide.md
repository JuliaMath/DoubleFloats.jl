# User Guide

Prepare inputs at the precision you want to use in the calculation.
[Construct values](construction.md)

## Scalar calculations

Use Julia's usual arithmetic and function calls. For small `x`,
`log1p(x)` computes `log(1 + x)` and `expm1(x)` computes `exp(x) - 1`
while retaining the small correction. [Scalar operations](capabilities.md) ·
[Special Functions](special.md)

```@example scalar_functions
using DoubleFloats

x = df64"1e-20"
println("log1p(x) = ", string(log1p(x)))
println("expm1(x) = ", string(expm1(x)))
```

Compare small results with a higher-precision reference and use the route
queries to check the scope of a function's accuracy guarantee.
[Choosing and checking precision](appropriate.md) ·
[Inspect a route](technicalguide.md#Inspect-a-route)

## Elementwise operations on vectors

[Broadcasting](glossary.md#glossary-broadcast) applies the scalar function to each element. Use
`y = sin.(x)` to allocate a result or `y .= sin.(x)` to reuse an array.
For vector batches, `DoubleFloats.simdmap!` returns the supplied
[destination](glossary.md#glossary-destination) and can use specialized kernels. `DoubleFloats.simdmap`
allocates its destination. For a unary batch, use
`DoubleFloats.route(f, x)` to inspect kernel eligibility. [API reference](api.md)

### Evaluate a batch of angles

The broadcast version produces one tuple per angle. The batch version
writes those tuples into a reusable vector. The grid uses exactly
representable [binary fractions](glossary.md#glossary-dyadic) at its endpoints.

```@example evaluate_angles
using DoubleFloats

angles = Double64.(range(0.25, 2; length=4096))
reference = sincos.(angles)

pairs = Vector{Tuple{Double64,Double64}}(undef, length(angles))
DoubleFloats.simdmap!(sincos, pairs, angles)

max_error = maximum(zip(pairs, reference)) do (got, want)
    max(abs(got[1] - want[1]), abs(got[2] - want[2]))
end

@assert max_error < df64"1e-29"
println("Processed ", length(angles), " angles")
```

### Inputs, outputs, and execution order

The batch API takes one or two input vectors. Power also accepts one
scalar exponent for the whole batch.

```@example evaluate_angles
values = similar(angles)
other = reverse(angles)

DoubleFloats.simdmap!(^, values, angles, 5)
DoubleFloats.simdmap!(atan, values, angles, other)
DoubleFloats.simdmap!(hypot, values, angles, other)
nothing
```

All input vectors must have the same axes as the destination. An axes
mismatch throws `DimensionMismatch` before any writes. The batch uses
elementwise indexing and the destination's usual conversion rules. For
example, `cis` on a real NaN produces a real NaN, which assignment
converts if the destination holds complex values. [Axes and indices](glossary.md#glossary-axes)

Exact in-place and shifted overlaps both read the input values at entry.
The implementation can allocate snapshots for overlapping inputs or
custom storage where overlap is uncertain. [Aliasing and snapshots](glossary.md#glossary-aliasing)

By default, the operation runs serially. If a scalar call or assignment
throws, earlier elements have been written and later elements keep
their original values. [Dense, disjoint](glossary.md#glossary-dense-storage) `Double64`, `ComplexDF64`, and
`Double32` vectors can use SIMD for supported inputs. For example, the
`Double32` angles below qualify for a native `tan` kernel.

```julia
angles32 = Double32.(range(0.125, 0.5; length=4096))
tangents = DoubleFloats.simdmap!(tan, similar(angles32), angles32)
```

[Views](glossary.md#glossary-aliasing), other precisions, unsupported result types, and out-of-range
blocks use scalar methods. A native kernel can round differently from
the scalar call because it uses a different evaluation formula.

Pass [`threaded=true`](glossary.md#glossary-threading) to allow eligible operations to run on multiple Julia
threads. Run Julia with multiple threads, for example `julia -t 4`. Threading
requires disjoint `Vector`s and an operation that has a threaded kernel;
a call that can never run in parallel, such as one with a custom callable,
throws an `ArgumentError`. A vector too short to be worth dividing, or a
session with one thread, runs serially. If a worker fails, the call can raise a task exception
after other chunks have written to the destination. Keep the default
when the order of writes on failure matters.

See the [Technical Guide](@ref elementary-vector-kernels) for SIMD coverage
and measured performance.

## Work with matrices

Use `A \ b` to solve a system and `A * B` for matrix multiplication.
On a triangular matrix, `exp(A)` preserves triangular structure.
`exp.(A)` applies the scalar exponential to every entry, including
zeros. The linear algebra guide covers package imports, function
domains, and worked examples. [Linear Algebra](linearalgebra.md)
