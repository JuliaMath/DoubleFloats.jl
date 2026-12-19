# Representation and precision

## Choose a type

Each real type stores two words of the same [floating-point](glossary.md#glossary-floating-point) type.
`precision(T)` reports the nominal number of significand bits. The
word type sets the exponent scale. [Significand](glossary.md#glossary-significand) ·
[Exponent range](glossary.md#glossary-exponent)

| Real type | Underlying pair | Nominal significand | Approximate decimal digits | Complex type |
|:----------|:----------------|--------------------:|---------------------------:|:-------------|
| [`Double64`](glossary.md#glossary-doublefloat) | two [`Float64`](glossary.md#glossary-binary-formats) | 106 bits | 32 | [`ComplexDF64`](glossary.md#glossary-complex) |
| [`Double32`](glossary.md#glossary-doublefloat) | two [`Float32`](glossary.md#glossary-binary-formats) | 48 bits | 14 | [`ComplexDF32`](glossary.md#glossary-complex) |
| [`Double16`](glossary.md#glossary-doublefloat) | two [`Float16`](glossary.md#glossary-binary-formats) | 22 bits | 6 | [`ComplexDF16`](glossary.md#glossary-complex) |

Start with `Double64` for more precision than `Float64`. A
`ComplexDF64` stores two `Double64` values, one for each component.
Use [`BigFloat`](glossary.md#glossary-bigfloat) when you need adjustable precision or a wider exponent
range. See [Choosing and checking precision](appropriate.md) for a
reference calculation.

## High and low words

For ordinary [normalized numbers](glossary.md#glossary-normalized-pair), the [high word](glossary.md#glossary-components) carries the leading
digits and the low word carries a correction. Arithmetic uses both
words. Adding them in the underlying type ordinarily rounds away
the correction.

At small [magnitudes](glossary.md#glossary-magnitude) the low word can become subnormal or round to zero,
reducing the effective precision. [Technical Guide](technicalguide.md)

The [Accuracy Report](accuracy_report.md) uses a [relative working-precision
unit](glossary.md#glossary-working-unit) of `2^-104` for `Double64`. This is a scale for comparing measured
errors. The [spacing](glossary.md#glossary-eps) of a particular stored pair depends on its words.

## Precision near underflow

`DoubleFloats.floatmin_full(T, mode)` returns the smallest positive
power of two with full pair precision for that [underflow](glossary.md#glossary-underflow) mode.
`:gradual` allows subnormal words. `:flush` uses normal words for
the precision floor. Omitting the mode selects `:gradual`.

| Type | Gradual floor | Flush floor |
|:--|--:|--:|
| `Double64` | `2^-969` | `2^-916` |
| `Double32`, `GPUDouble32` | `2^-102` | `2^-78` |
| `Double16` | `2^-3` | `2^8` |

These floors describe the available representation. Use the
[route guarantee](technicalguide.md#Inspect-a-route) to check the
accuracy contract of a particular operation. The
[device guide](device.md) explains how to check a backend's underflow mode.
