# DoubleFloats release notes

## 2.0.0 (in development)

Requires Julia 1.12.

### Changed behaviour

Each entry is one line of the upgrade guide: what changed, and what to do.

- `Double64(hi, lo)`, `Double32(hi, lo)`, and `Double16(hi, lo)` return a
  normalized pair: the high word is `hi + lo` rounded to nearest. Before,
  the two words were stored as given, and a pair that was not normalized
  compared and printed wrongly. A pair that is already normalized is
  returned unchanged, signed zeros included, so code that passes the words
  of an existing value sees no difference.
- A pair constructor given a high word that is not finite returns that
  value with a zero low word: `Double64(Inf, NaN)` is `Inf`.
- `parse(Double16, s)` returns a normalized pair. A few values had a low
  word larger than half a unit of the high word; their sum is unchanged.
- `modf(x)` follows `Base.modf`: both parts carry the sign of `x`, and the
  fraction is always less than one in magnitude. Before, a value just below
  an integer, such as `Double64(1.0, -1.0e-17)`, gave the integer `1` and a
  negative fraction, and the integer part of a negative fraction was `0.0`
  where `Base` gives `-0.0`.
- `NaN == NaN` is `false` for the pair types, as for `Float64`. `isless`
  orders `-0.0` before `0.0` and NaN last, and `isequal` distinguishes the
  two zeros, so `sort`, `unique`, and `Dict` treat these values as they
  treat machine floats. Comparison of infinities and of NaN no longer
  depends on what the low word holds.
- A pair is no longer comparable with a tuple of words: `x == HILO(x)` is
  `false` and `x < (hi, lo)` is a `MethodError`. Compare with
  `Double64(hi, lo)`.
- Integers, rationals, `BigFloat` values, irrationals, and machine floats
  of another width convert to the nearest pair. `Double64(2^62 + 1)` and
  `Double64(typemax(Int64))` are exact; before, an integer was rounded to
  one `Float64` first.
- Converting a `Double32` or `Double16` to a wider pair keeps the sign of
  zero. Functions of those types that compute in `Double64` now return
  `-0.0` where `Base` does (`sin(Double32(-0.0))`), and `cot(Double32(-0.0))`
  is `-Inf`; it was `Inf`.
- `Double32` and `Double16` results that are computed in a wider type are
  normalized pairs. Some had a low word of exactly half a unit of the
  high word, or (for `Double16`) larger; their value is unchanged.
- A value converted from another type has a low word of `+0.0` when its
  low word is zero. It could be `-0.0`.
- Constructing from an integer costs about one nanosecond where it cost a
  third of one, and constructing a `Double32` from a `Float64` likewise:
  the price of the exact low word.
- A value that is not finite has a zero low word however it was made:
  `Double64(Inf)` stores `(Inf, 0.0)`, where it stored `(Inf, Inf)`.
  Nothing that reads only the value can tell.
- The two words of a pair are passed as two arguments. `Double64((hi, lo))`,
  `DoubleFloat((hi, lo))`, and `convert(Double64, (hi, lo))` are removed;
  write `Double64(hi, lo)`, which normalizes.
- `DoubleFloat(m, n)` with two integers is removed: it returned a
  `Double64` whatever the integers were. Write `Double64(m) + n`.
- `DoubleFloat{T}` requires `T` to be a machine float. A pair of pairs,
  such as `DoubleFloat{Double32}`, was never constructible and can no
  longer be named; naming it throws `TypeError`.

### Added

- `DoubleFloats.isnormalized(x)`.
