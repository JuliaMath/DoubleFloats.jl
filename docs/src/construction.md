# Construct values

## Decimals, integers, and fractions

Use a string literal for a decimal constant, a constructor for text
read at runtime, or a [rational](glossary.md#glossary-rational) for an exact fraction. Each is rounded
directly to the chosen pair type. [Construction and parsing](glossary.md#glossary-construction)

```@example construct
using DoubleFloats

from_literal = df64"0.2"
from_text = Double64("0.2")
from_fraction = Double64(1 // 5)
from_float = Double64(0.2)

@assert from_literal == from_text == from_fraction
@assert from_float != from_literal
nothing
```

Julia rounds an ordinary decimal literal such as `0.2` to `Float64`
before calling `Double64(0.2)`. Use this constructor to widen existing
`Float64` data. To read a decimal constant at a smaller precision, use
`df32"…"` or `df16"…"`. [Widening and narrowing](glossary.md#glossary-widening)

The integer constructor computes the low word from the original
integer. It preserves integers the pair can represent exactly, including
`Double64(2^62 + 1)`. Use `Integer(x)` to convert an integer-valued pair
back to `Int` or `BigInt`. A fractional or nonfinite pair raises
`InexactError`.

Construct a complex value from two values of the same precision, as in
`ComplexDF64(df64"0.2", df64"0.3")`. To round Julia's `pi` directly to
`Double64`, use `Double64(pi)`. Any other `AbstractIrrational` that
converts to `BigFloat` rounds to the nearest pair the same way.

## Working with two words

Use `DoubleFloat(hi, lo)` to normalize the sum of two floats of the same
type, or call the corresponding constructor such as `Double64(hi, lo)`.
Finite, normalized inputs keep both words. A nonfinite high word or sum is
stored with a zero low word. Use `HILO(x)` to retrieve the stored pair.
[Normalized pairs](glossary.md#glossary-normalized-pair)

```@example construct_pair
using DoubleFloats

x = DoubleFloat(1.0, 2.0^-60)
hi, lo = HILO(x)
@assert Double64(hi, lo) === x
@assert HILO(Double64(1.0, 0.75)) == (1.75, 0.0)
@assert Integer(Double64(2^62 + 1)) == 2^62 + 1
nothing
```

`BigFloat(x)` preserves the exact sum of the stored words, including
subnormal words when the host flushes subnormal arithmetic. It raises
the result's precision as needed. Pass `precision = p` to round the
value once at the requested precision.

See [Display and parse values](stringshowparse.md) to work with decimal
text, and [Representation and precision](characteristics.md) for the
meaning of the two words.
