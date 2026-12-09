# Choosing and checking precision

## Decide where to widen

Convert existing inputs before a numerically sensitive calculation.
Read decimal text directly into the chosen type to avoid rounding it
first to a narrower type. Converting existing floating-point data
preserves the rounding already present in that data. [Construct values](construction.md)

Keep values at the working precision through subsequent sensitive steps.
Convert back to `Float64` at an interface that needs it. For a large
workload, measure accuracy and cost where widening affects the result.
[Widening and narrowing](glossary.md#glossary-widening)

## Measure the error you care about

Absolute error is the distance from a reference result. Relative error
divides that distance by the magnitude of a nonzero reference. In
`isapprox`, supply `atol` near an expected zero and `rtol` when the scale
of a nonzero answer matters. With a positive `atol`, Julia defaults
`rtol` to zero. [Tolerance and approximate equality](glossary.md#glossary-tolerance)

A small residual `A * x - b` shows that the computed solution nearly
satisfies a linear system. The solution's accuracy also depends on how
sensitive the system is to changes in the data. [Conditioning](glossary.md#glossary-conditioning)

## Keep a small correction

Here the quantity of interest is [`log(1 + δ)`](glossary.md#glossary-delta). At this scale `Float64`
rounds `1 + δ` to one. [`log1p`](glossary.md#glossary-offset-functions) computes the quantity directly, and a
higher-precision reference lets us check the resulting error. The
reference starts from the same decimal text as the working value.
Comparing the two input representations at high precision isolates
[input rounding](glossary.md#glossary-rounding-error). The relative error of the final result includes both
input rounding and arithmetic error.

```@example check_precision
using DoubleFloats

text = "1e-20"
δ = Double64(text)
result = log1p(δ)

input_errors, relative_error = setprecision(BigFloat, 256) do
    reference_input = parse(BigFloat, text)
    reference = log1p(reference_input)
    input_errors = abs.((BigFloat(parse(Float64, text)) - reference_input,
                         BigFloat(δ) - reference_input))
    input_errors, abs(BigFloat(result) - reference) / abs(reference)
end

@assert log(1 + parse(Float64, text)) == 0.0
@assert input_errors[2] < input_errors[1]
@assert relative_error < big"1e-29"
println("Relative error: ", Float64(relative_error))
```

The [Accuracy Report](accuracy_report.md) gives sampled errors and matrix
residuals for a range of functions. The input ranges and metrics matter
when comparing those results with your computation.
