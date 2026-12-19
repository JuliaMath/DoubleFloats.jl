# N-35 real powers on Float32 words

The finite real route evaluates `x^y = 2^z`, where
`z = y * log2(abs(x))`. In this report `u = 2^-24` is the Float32
unit roundoff and `U = 4u² = 2^-46` is one working unit.

The prior bounded-class ruling admits either adjacent result class
within 8U of a threshold. The finite plateau ends at the largest
normalized pair M, which is `2^128 - 2^103 - 2^79`.
[Device design and class ruling](../../planning/gpu32_meld.md#12-disagreements-and-their-resolution)

## Arithmetic bound

The logarithm and product use three Float32 words. The scale of a
remote offset from one is held separately, so the algorithm can
multiply the logarithm by a large exponent even if forming its
unscaled words would underflow. Inputs with subnormal heads or
tails are decoded by their integer significands before scaling.

- A three-word addition carries the errors of its TwoSum operations.
  The uncarried rounding is the addition of the old third word and
  the error of the second word. For an accumulation with scale S,
  the second word is at most `2uS` and the carried third word at
  most `8u²S`. Applying the scalar RN error bound at each addition
  gives a discarded error below `16u³S` per incoming word.
  During cancellation S is the sum of the input magnitudes.
- A product forms the six terms through order u² with TwoProd.
  Ten word additions accumulate the five products after the
  leading one. Their errors and the three omitted terms cost at
  most `512u³` times the product of the operand scales. The
  Horner accumulators have scales at most twice their magnitudes.
- The log reduction uses `t = (m - 1) / (m + 1)`, where the
  normalized mantissa head m lies between approximately
  `sqrt(1/2)` and `sqrt(2)`. The head subtraction is exact
  by Sterbenz's lemma. The division uses three scalar quotients.
  Each correction contracts its leading residual by at most 4u
  plus the error of the product and sum against their input
  scales. This bounds the final quotient error by `2^12 u³`
  times the numerator scale. The first cancelling residual is
  evaluated against the original numerator's scale.
- The two series are evaluated by Horner's rule with the precision
  each coefficient needs. The term of index i is multiplied by
  `x^(i-1)` in the sum, so its own relative error is scaled by that
  power. For the logarithm, `x = t² < 0.03`: indices 12 to 15 use
  one word, where a relative error of 4u on a part below
  `x^11 / 23 < 2^-60` adds less than `2^-82`; indices 7 to 11 use
  two words, where five steps of relative error below `2^-45` on a
  part below `x^6 / 13 < 2^-34` add less than `2^-76`; indices 1
  to 6 use three words. For the exponential, `x = r ln 2` with
  `abs(x) < 0.022`: index 10 uses one word (below `2^-49` times
  its coefficient `1/9!`, adding less than `2^-88`), indices 6 to 9
  two words (a part below `x^5 / 5! < 2^-34`, adding less than
  `2^-76`), and indices 1 to 5 three words. Both additions are
  below the series tails the generator certifies and are inside
  the budgets L and R below.
- The log series evaluates `2t * sum((t²)^j / (2j + 1), j=0:14)`.
  The generator checks its relative tail on `abs(t) < 0.173`
  against `2^-77`. The quotient sensitivity and Horner geometric
  sum are each below 1.04. Addition of an integral log exponent
  amplifies relative errors by at most three, since the mantissa
  logarithm has magnitude below 0.501. For a head of one the
  offset d instead multiplies `1 - d/2 + d²/3`. Its relative
  remainder is below `2^-73`. For offsets no larger than
  `2^-66`, keeping just the linear term costs below `2^-66`.
  Including the constant for `log2(e)` and the final scaled
  multiplication gives the conservative combined relative budget
  `L = 2^-53`.
- An arithmetic operation that flushes a word loses less than
  `2^-126` in absolute value. In the ordinary log reduction
  the exact numerator has magnitude at least `2^-25` when the
  head differs from one, so even allowing 1,024 such losses adds
  at most `2^-91` relative. The offset branch factors out d
  first. The squared correction may flush when it is already
  smaller than the omitted-term allowance.
- Exponential reduction subtracts the exact grid point `k/16`
  with `k = round(16 * z_hi)`. Over the reduced interval
  `abs(r * ln(2)) < 0.022`. The generator certifies the
  degree-nine Taylor tail below `2^-76`. A triple-word table
  reconstructs the fraction separately from the integral
  scale. The Taylor, Horner, table, product and grid-subtraction
  errors are covered by the relative budget `R = 2^-56`.

For `abs(z) <= 151` the resulting error before packing is at most
`(1 + R) * exp(151 * L * ln(2)) - 1`, below `1.17e-14` or
0.824U. The pair conversion costs at most 2u², or 0.5U. When a
word falls on the subnormal lattice, a final integer rounding adds
at most half a lattice spacing. The packing code retains the
gradual lattice in either mode and normalizes a rounded tail at an
even-head tie. The combined error is below 2.225U plus the lattice
allowance. The class error at the overflow and zero cuts fits
within the earlier 8U ruling. An exponent scale below −64 returns
one within budget. An exponent scale above ten certifies saturation,
since both normalized mantissas have magnitude at least one half
up to a relative perturbation below 4u.

## Verification

On Julia 1.13.3, one million samples in each of seven input classes
passed in each underflow mode. The largest errors were 0.125 working
units across the two runs. There were 241 directed and aggregate
checks per mode, including raw subnormal values, finite saturation,
zero-rounding seams, negative-base parity and integer powers. The POCL
control matched host words for the directed power cases. The CUDA
compilation profile includes this method. CUDA execution is listed
in the Gate 4 closure checks.

A warmed preallocated CPU sweep took 3.2–3.4 μs per input and allocated
zero bytes. The two-word comparison took about 90–93 ns per input
and exceeded the error limit near the range cuts. This comparison
measures the cost of the three-word route against a rejected baseline.

## Change of 2026-12-09: tapered series

The two series were evaluated with three words at every index. They
are now tapered as the arithmetic bound describes. On the host, with
Julia 1.12.7, the words of `x^y` are identical before and after on
562,944 results in each underflow mode: 40,000 arguments in each of
the seven input classes of `test/gpu32/power.jl`, the same bases
negated with integer exponents, a grid of 27 special values with and
without low words, and `test/gpu32/power_specials.toml`. The sweep of
`test/gpu32/power.jl` at 100,000 samples per class passes its 241
checks in each mode with the same largest errors, 0.120 to 0.125 unit.
A warmed sweep takes 1.94 μs per input, from 3.17. The device run is
the maintainer's and is not part of this record.

## Measured and not adopted: a shorter product

A three-word product that sums the five terms of order u² in one word,
in place of ten three-word additions, satisfies the same `512u³` bound
(its roundings come to at most 98u³ and its omitted terms to 33u³ of
the operand scales) and takes the sweep to 0.55 μs per input. It
passes the 241 checks in each mode with the same largest errors. It
is not bit-identical: on the 562,944 results above, 30 differ with
gradual underflow, 3 of them among the 280,000 with random positive
bases, each in the last place of the low word, and 27 among the
special values, where a low word of order `2^-75` of the result
changes. A step that changes device words is a change of results, not
a refactoring, so it waits for a decision and for a device run. The
kernel is:

    p, e = two_prod_(a[1], b[1])
    q1, f1 = two_prod_(a[1], b[2])
    q2, f2 = two_prod_(a[2], b[1])
    t = fma(a[1], b[3], fma(a[2], b[2], fma(a[3], b[1], f1 + f2)))
    s, g = two_sum_(q1, q2)
    m, v = two_sum_(e, s)
    h, w = two_sum_(p, m)
    w, z = two_sum_(w, (g + v) + t)
    h, w = two_sum_(h, w)
    return h, w, z
