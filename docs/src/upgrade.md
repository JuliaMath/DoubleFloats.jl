# Upgrading from DoubleFloats 1.12 to 2.0

This guide compares DoubleFloats 2.0 with 1.12, the previous registered
release. [Install and try it](@ref) ·
[Julia compatibility](@ref "Compatibility with Julia 1.10 and 1.11")

Each section gives the change to make in your code. The
[release notes](https://github.com/JuliaMath/DoubleFloats.jl/blob/main/NEWS.md#200)
list every change by topic.

## A pair with another number gives the pair

**In 1.12**, `0.5 * x` could keep a `Double32` result by narrowing the
`Float64` operand.

**In 2.0**, it promoted to `Double64`.

**In 2.1**, a pair combined with any other real number gives the pair's
own type. The other operand is converted to the pair first, so `0.5 * x`
is `Double32(0.5) * x`. This holds on either side, and for a `Float64`, a
`Float128`, or a `BigFloat` operand as for an integer. Two pairs of
different widths give the wider pair.

```jldoctest
julia> using DoubleFloats

julia> x = Double32(4);

julia> (typeof(0.5 * x), typeof(0.5f0 * x), typeof(x / 2))
(Double32, Double32, Double32)

julia> (typeof(x + big"0.1"), typeof(x + Double64(1)))
(Double32, Double64)

julia> atan(x, 2) isa Double32
true
```

Convert the pair when the wider result is wanted: `0.5 * Double64(x)`,
or `big(x) - reference` for an error measured against a `BigFloat`
reference. Comparison does not convert: `x == 0.1`, `x < 0.1`, and
`x <= 0.1` compare the exact values, so `Double32(0.1) == 0.1` is false.
[Computing on devices](@ref)

## Construct pairs with two floating-point arguments

**In 1.12**, pair construction accepted `Double64((hi, lo))`, and
`DoubleFloat(m, n)` accepted two integers. Pairs could also be compared
directly with tuples of words.

**In 2.0**, use `Double64(hi, lo)` for floating-point words or
`Double64(m) + n` for integers. Use `HILO(x)` for a word comparison, or
construct a number from the words for a numeric comparison.

```jldoctest
julia> using DoubleFloats

julia> words = (1.0, 0.75);

julia> HILO(Double64(words...))
(1.75, 0.0)

julia> HILO(Double64(Inf, NaN))
(Inf, 0.0)

julia> Double64(1) + 2 == Double64(3)
true

julia> Rational(Double64(2^62 + 1)) == 2^62 + 1
true
```

Constructors normalize the pair. A constructor with a nonfinite high word
canonicalizes the low word to zero.

## Request integer rounding explicitly

**In 1.12**, `Int(Double64(2.5))` returned `2`.

**In 2.0**, integer conversion requires an exact integer in range. Use
`round(Int, x)`, `trunc(Int, x)`, `floor(Int, x)`, or `ceil(Int, x)` to
choose the rounding rule. Converting to a narrower floating-point type
also accounts for both input words.

```jldoctest
julia> using DoubleFloats

julia> x = Double64(2.5);

julia> try Int(x) catch err; err isa InexactError end
true

julia> (round(Int, x), round(Int, x, RoundNearestTiesAway))
(2, 3)

julia> Float32(Double64(1 + 2^-24, 2^-80)) == nextfloat(1f0)
true
```

`Integer(x)` returns an `Int` when the exact integer fits, or a
`BigInt` for a larger integer. Floating-point colon ranges use this
conversion. `nextfloat` and `prevfloat` return normalized pairs and
accept integer counts. They preserve the sign when stepping from
the smallest subnormal toward zero. Widening a signed zero to a
machine float also preserves its sign.

```jldoctest
julia> using DoubleFloats

julia> x = nextfloat(zero(Double64));

julia> BigFloat(x) == BigFloat(nextfloat(0.0))
true

julia> collect(Double64(0):Double64(2)) == Double64[0, 1, 2]
true
```

## Use Base comparisons and explicit tolerances

**In 1.12**, the package supplied an implicit absolute tolerance for
`isapprox`, and mixed-type comparisons could round an operand or fail.

**In 2.0**, use an explicit tolerance for comparisons with zero. Exact
comparison uses the values of both operands, and `isequal` and `hash`
follow Julia's numeric key rules.

```jldoctest
julia> using DoubleFloats

julia> isapprox(df64"1e-40", zero(Double64))
false

julia> isapprox(df64"1e-40", zero(Double64); atol = 1e-32)
true

julia> Dict(Double64(1) => :found)[1.0]
:found

julia> (isless(Double64(-0.0), Double64(0.0)), Double64(NaN) == Double64(NaN))
(true, false)
```

When you supply a nonzero `atol` to `isapprox`, Base defaults `rtol` to
zero. Supply both if your application needs both tolerances.

## Use the value-level arithmetic methods

**In 1.12**, `fma` had overloads that accepted the individual
words of its operands.

**In 2.0**, call `fma(x, y, z)` on the values. Keep using Base's
`divrem`, `fldmod`, and `modf` interfaces. They now derive their results
from the represented pair, including a low word close to an integer.

```jldoctest
julia> using DoubleFloats

julia> x = Double32(floatmax(Float32));

julia> fma(x, Double32(2), -x) == x
true

julia> (q, r) = fldmod(Double64(-5), Double64(3)); (q == -2, r == 1)
(true, true)

julia> f, i = modf(Double64(1.0, -1.0e-17)); (0 < f < 1, iszero(i))
(true, true)

julia> sinpi(Double64(1.0, 2.0^-80)) < 0
true

julia> (isfinite(acoth(Double64(1.0, nextfloat(0.0)))), acoth(Double64(1)) == Inf)
(true, true)
```

Corrections can change low words in existing calculations. They include
the remainder and rounding rules, signed zeros, roots and scaling, and
small offsets in functions such as `sinpi` and `acoth`. Use a value
comparison or an error bound when a previous low word was approximate.

## Update legacy names

**In 1.12**, `⊕`, `⊖`, `⊗`, and `⊘` were exported, and the
`@via_df32` and `@via_df64` macros provided shorthand for conversion
and broadcasting.

**In 2.0**, qualify the Unicode operators or use `add2`, `sub2`, `mul2`,
and `div2`. Write the conversion and broadcast directly in new code.
The macros and the old special-value helpers are deprecated in 2.0.

```jldoctest
julia> using DoubleFloats

julia> DoubleFloats.:(⊕)(1.0, 2.0) == add2(1.0, 2.0)
true

julia> Float32.(square.(Double32.([2, 3]))) == Float32[4, 9]
true

julia> HILO(Double64(-Inf))
(-Inf, 0.0)
```

**In 2.1**, two undocumented forms of arithmetic are deprecated. Each
still returns what it did and warns under `--depwarn=yes`.

| Deprecated | Write |
|:--|:--|
| `x + (hi, lo)`, and `-`, `*`, `/`, with the words of the other operand as a tuple, in either order | `x + DoubleFloat{T}(hi, lo)` |
| `v + s` and `v - s` for a `Vector` or `Matrix` of `DoubleFloat{T}` and a scalar `s::T` | `v .+ s`, `v .- s` |

For the former `normalize(x, y)` helper, use `hypot(x, y)` and divide
both arguments by the result. Choose how to handle a zero hypotenuse in
your application. Use a two-word constructor to normalize a stored pair.

| Former interface | Replacement |
|:--|:--|
| `nan(T)`, `inf(T)`, `posinf(T)`, `neginf(T)` | `T(NaN)`, `T(Inf)`, `T(Inf)`, `T(-Inf)` |
| `isposinf(x)`, `isneginf(x)` | `isinf(x) && !signbit(x)`, `isinf(x) && signbit(x)` |
| `showall(x)` | `print(x)` |
| `fmod(modf(x))` | `sum(modf(x))` |
| `tld(x, y)`, `sld(x, y)`, `spread(x)` | `trunc(x / y)`, `round(x / y, RoundFromZero)`, `round(x, RoundFromZero)` |
| `signs(x)` | `map(sign, HILO(x))` |
| `isnonzero(x)`, `isnonnegative(x)`, `isnonpositive(x)` | `!iszero(x)`, `!signbit(x)`, `signbit(x) \|\| iszero(x)` |
| `isfractional(x)` for a finite pair | `!isinteger(x)` |
| `isnormal(x)` for a pair of `F` words | `isfinite(x) && abs(x) >= floatmin(F)` |
| `issquare(A)` | `size(A, 1) == size(A, 2)` |
| `matrixfunction(f, A)` | Call the supported matrix method directly, such as `exp(A)` |
| `loggamma` and `lgamma` exports | Import the function you need from its defining package, such as `SpecialFunctions.loggamma` |

```jldoctest
julia> using DoubleFloats

julia> x, y = Double64(3), Double64(4);

julia> h = hypot(x, y); hypot(x / h, y / h) ≈ one(h)
true

julia> (sum(modf(Double64(-1.25))) == -1.25, round(x / y, RoundFromZero) == 1)
(true, true)

julia> map(sign, HILO(Double64(1.0, -2.0^-60))) == (1.0, -1.0)
true
```

## Load optional integrations

**In 1.12**, DoubleFloats loaded GenericLinearAlgebra, GenericSchur,
and SpecialFunctions as dependencies.

**In 2.0**, add and load `GenericLinearAlgebra` and `GenericSchur` for
Schur-based matrix operations. Add and load SpecialFunctions 2 for its
methods on pairs.

```jldoctest
julia> using DoubleFloats, LinearAlgebra, GenericLinearAlgebra, GenericSchur, SpecialFunctions

julia> A = Double64[2 0; 0 3];

julia> sort(Float64.(eigen(A).values)) ≈ [2.0, 3.0]
true

julia> erf(zero(Double64)) == zero(Double64)
true
```

## Exchange values as round-trip text

**In 1.12**, the default display could omit digits needed to recover the
low word.

**In 2.0**, use `string(x)` for decimal exchange and `repr(x)` for a Julia
expression with the pair's string macro. Compact display shows up to six
significant digits. Use `Printf` to specify the format and precision.
Use `tryparse` to check input without catching an exception. Invalid text
returns `nothing`. [Display and parse values](stringshowparse.md)

```jldoctest
julia> using DoubleFloats, Printf

julia> x = df64"0.1";

julia> HILO(parse(Double64, string(x))) == HILO(x)
true

julia> HILO(eval(Meta.parse(repr(x)))) == HILO(x)
true

julia> @sprintf("%.3f", x)
"0.100"

julia> tryparse(Double64, "invalid") === nothing
true
```

## Choose scalar or batch evaluation

Ordinary broadcast uses scalar dispatch. Call
`DoubleFloats.simdmap!` to use admitted batch kernels, or
`DoubleFloats.simdmap` to allocate a destination.
[Elementwise operations on vectors](userguide.md#Elementwise-operations-on-vectors)

```jldoctest
julia> using DoubleFloats

julia> xs = Double32[1, 4, 9];

julia> DoubleFloats.simdmap(sqrt, xs) == Double32[1, 2, 3]
true
```

### Update stored random samples

For random-number tests, reseed and update expected samples. Pair
sampling now draws fixed-point values from integer bits. `Double16`
normal sampling evaluates the polar calculation in `Double32`, which
can change the generated samples for existing seeds.
[Random numbers](random.md)

```jldoctest
julia> using DoubleFloats, Random

julia> rng = MersenneTwister(17);

julia> x = rand(rng, Double64); 0 <= x < 1
true
```
