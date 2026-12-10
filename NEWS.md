# DoubleFloats release notes

For the changes from 1.12 to 2.0.0, see [WhatIsNew.md](WhatIsNew.md).

## Unreleased, for 2.0.1

No exported name is removed. The entries under "Results that change"
are the ones to read before upgrading: each is a call that returns
something different from 2.0.0.

### Results that change

- **Infinities and NaN have one stored form.** The low word of a
  non-finite value is `+0.0`. `HILO(Double64(Inf))` is `(Inf, 0.0)`; it
  could be `(Inf, Inf)` or `(Inf, NaN)` depending on how the value was
  produced. Code that reads the low word of a non-finite value changes;
  `isinf`, `isnan`, `==`, and `isequal` do not.
- **Powers at special arguments follow IEEE 754**, as `Float64` does:
  `x^0` is one for every `x`, NaN included, and so on through the table.
  A negative base with a finite non-integer exponent throws `DomainError`.
- **`mod2pi`, `rem2pi`, and the other reductions by multiples of pi**
  reduce by the true value of pi, as Base does, with an error below one
  unit of the pair's last place at every magnitude.
  `mod2pi(2 * Double64(pi))` is `5.99e-33`, not zero: the pair nearest
  2pi exceeds 2pi by that much.
- **`cot` is `1/tan`** everywhere. The band around multiples of pi that
  returned an infinity is gone. `cot(Double64(pi))` is `3.34e32`, the
  reciprocal of `tan` there, as Base's `cot(Float64(pi))` is finite.
- **`clamp` is Base's.** `clamp(Double64(NaN), lo, hi)` is NaN (it was
  `lo`), and a call that mixes pairs and words returns the promoted
  type.
- **Complex functions at infinities, NaN, and signed zeros** return what
  Base returns for `Complex{Float64}`, with multiples of pi/4 carried to
  the full precision of the pair. 115 of 270 special values differed.
  `tan`, `cot`, `tanh`, and `coth` throw `DomainError` for an infinite
  circular part, as Base does.
- **`cis`, `cispi`, `agm`, `agm1`, `ellipk`** return the type of their
  argument. `cis(Double64(NaN))` is a complex NaN (it was a real one);
  `agm` of `Double32` or `Double16` arguments no longer widens to
  `Double64`.
- **`Double16` subtraction** is correctly rounded over the range where
  addition already was.
- **Complex text.** `string(ComplexDF64(1, NaN))` is `"1.0 + NaN*im"`, as
  Base writes it, and `parse` reads that form back.
- **`Double64(ComplexF128(1, 2))`** throws `InexactError`; it returned
  the real part.
- **`A' * B`, `transpose(A) * B`, and products of views** of `Double64`
  and `Complex{Double64}` matrices use the same kernel as `A * B` and
  return the words that `Matrix(A') * B` returns.

### Defects fixed

- `log` of a complex number of very large or very small modulus
  (`log(1e200 * (1 + im))` was infinite).
- Complex `atan` for small arguments (errors of millions of units near
  `1e-6`) and on the unit circle (`atan(1 - 0.0im)` was pi/2); complex
  `acot` and `acoth` likewise.
- A matrix product with an infinite entry returned NaN across a row and
  a column from size 32.
- `A^2.0` for a nilpotent matrix threw `SingularException`; an exponent
  that is an integer now uses repeated squaring. `2.0^A` threw
  `MethodError`.
- `expm1` of a matrix of small norm returned zero.
- `add2` and `sub2` returned NaN for operands next to `floatmax`
  (`Float32` and `Float16` words).

### Faster, with the same results

Measured on Julia 1.12.7; each was checked word for word against 2.0.0.

| Operation | 2.0.0 | Now |
|:--|--:|--:|
| `mod2pi(x)`, `Double64` | 84 ns | 37 ns |
| `cis(x)` | 129 ns | 67 ns |
| complex `sin`, `exp` | 193, 140 ns | 118, 83 ns |
| `sinh`, `cosh`, `tanh` | 49, 45, 48 ns | 32, 29, 31 ns |
| `hash(x)` with a low word | about 300 ns, allocating | 15 ns |
| `rand(Double64)` | 9.6 ns | 2.6 ns |
| `mul2`, `div2`, `add2` in a loop | 4.4, 4.6, 1.7 ns | 0.5, 1.5, 0.7 ns |
| `lu` at n = 512 | 181 ms | 42 ms |
| `Double32 - Float64` | 6.2 ns | 2.3 ns |
| `mod`, `div` of `Double16` | 40 ns | 21, 16 ns |
| first `A \ b`, `inv(A)`, `exp(A)` in a session | 1.35, 0.79, 0.55 s | under 0.01 s |

`mul!(y, A, x)` uses the matrix-vector kernel that `A * x` used.
Precompilation takes about two seconds longer and the cache is 6 MB
larger; that is the price of the last row.

### Removed

Internal names with no caller, among them `DoubleFloats.isainf`,
`two_cbrt`, `negulp`, and the `via_df64` and `dot_df64` functions (the
deprecated macros `@via_df64` and `@via_df32` remain). None was exported
or documented.
