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
