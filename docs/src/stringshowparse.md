# Display and parse values

## Inspect a value

Compact display shows up to six significant digits of the value. Use
`print(x)`, `string(x)`, or `showall(x)` for the full round-trip decimal.
`repr(x)` wraps those digits in the appropriate string macro, such as
`df64"…"`. Use `stringtyped(x)` or `showtyped(x)` to inspect the type
and both components.

```@example display_value
using DoubleFloats

x = sqrt(Double64(2))
println(string(x))
showtyped(x)
```

These helpers also accept the complex counterparts. For exact access to
the stored components of a real value, use [`HILO(x)`](glossary.md#glossary-components). For a complex value,
apply `HILO` to its [real and imaginary parts](glossary.md#glossary-complex) separately.

## Read numeric text

Use `Double64(text)` or [`parse(Double64, text)`](glossary.md#glossary-construction) for a decimal number.
Use `ComplexDF64(text)` for complex numeric text. The text passed to
`parse` is a [numeric literal](glossary.md#glossary-construction). `stringtyped` instead returns Julia
constructor syntax for inspection.

```@example parse_value
using DoubleFloats

x = parse(Double64, "0.125")
z = ComplexDF64("0.125 - 0.25im")
@assert real(z) == x
@assert imag(z) == df64"-0.25"
nothing
```

Decimal output reads back to the same normalized value, including the
sign of zero. A low component far below the high component can require
many digits. Decimal output canonicalizes a negative-zero low component
and a NaN payload. Save the underlying words when those stored bits
matter. See [Construct values](construction.md#Working-with-two-components).

`Printf` formats the exact value of the pair, so `@sprintf("%.30f", x)`
uses both components.
