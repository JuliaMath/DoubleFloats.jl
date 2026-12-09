# Display and parse values

## Inspect a value

Compact display shows up to six significant digits of the value. Use
`print(x)` or `string(x)` for the full round-trip decimal.
`repr(x)` wraps those digits in the appropriate string macro, such as
`df64"…"`. Use `stringtyped(x)` or `showtyped(x)` to inspect the type
and both components.

```@example display_value
using DoubleFloats

x = sqrt(Double64(2))
println(string(x))
showtyped(x)
```

These helpers also accept complex values. To retrieve the stored words,
use `HILO(x)` on a real value or apply it separately to the real and
imaginary parts of a complex value. [High and low components](glossary.md#glossary-components)

## Read numeric text

Use `Double64(text)` or `parse(Double64, text)` for a decimal number and
`ComplexDF64(text)` for complex numeric text. For exchange, feed the
numeric text from `string(x)` to the parser. `stringtyped(x)` returns
constructor syntax for inspection.

The real pair parsers, including `GPUDouble32`, default to base 10.
Use `base = 0` to recognize prefixes such as `0x` or `0b`, or supply
an explicit base from 2 through 62. An unsupported base raises
`ArgumentError`. For a supported base, `tryparse` returns `nothing`
for malformed numeric text.

```@example parse_value
using DoubleFloats

x = parse(Double64, "0.125")
@assert parse(Double64, "0x10"; base = 0) == 16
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
