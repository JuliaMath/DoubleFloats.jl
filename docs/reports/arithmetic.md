# Arithmetic audit

These assignments apply to normalized finite operands and round-to-nearest
arithmetic. Proved bounds assume correctly rounded FMA where used and no
intermediate overflow or underflow. The public word totals also handle
range edges and IEEE special values.

| Kernel | Tier | Schedule and error bound |
|:--|:--|:--|
| `two_sum`, `two_diff`, `two_prod` | Exact | Error-free transforms recover the rounding error where it is representable. Their range conditions are in `src/eft/errorfree.jl`. |
| `add_pair_core`, `add_core` | Bounded | Algorithm 6 forms exact sums of the heads and tails, then adds their two corrections in sequence with Fast2Sum. Ordering the high sum in `add_core` preserves its exact value. Bound `3u² + 13u³`. |
| `sub_pair_core` | Bounded | The error-free differences supply the same head and tail sums as Algorithm 6 with an exactly negated second operand. Bound `3u² + 13u³`. |
| `mul_pair_core` | Bounded | Algorithm 11 takes `TwoProd(xh,yh)`, rounds `xh*yl`, fuses `xl*yh` into it, adds the high-product error, then applies Fast2Sum. Theorem 2.7 gives `5u²` for `p ≥ 5`. Algorithm 12 includes the low-low product. |
| `mul_ddfp_dd`, `mul_pair_word_core` | Bounded | Algorithm 9 recovers the high-product error, fuses the low product into it, and normalizes. Bound `2u²`. |
| `div_pair_core` | Sampled | The head quotient is divided once more to correct its residual. The low divisor term is fused into the residual after recovering the high-product error. Algorithm 17 first forms a pair product with the entire divisor. |
| `dvi_ddfp_dd` | Sampled | Recovers the high-product error, then adds the numerator tail in a different order from Algorithm 14. |
| `unsafe_inv_core` | Sampled | Uses the reciprocal correction of Algorithm 18 with a three-word sum in the final addition. |
| `sqrt`, `fma` | Sampled | Root residual correction and fused-product expansion are documented beside the word implementations. |

`u = 2^-p`, and the forward metric is relative error in units of
`ε_D = 4u²`. The following maxima use 10,000 samples per operation and
word width on Julia 1.13.3, x86-64. The fixture uses a SplitMix64 seed of
`0xa821 + sizeof(F)`, operand heads uniform in magnitude on `[0.5, 2]`,
random signs except for `sqrt`, and uniform low words within a quarter
of the head's spacing before normalization. The oracle computes with
BigFloat at its default 256-bit precision.

| Operation | Double16 | Double32 | Double64 |
|:--|--:|--:|--:|
| `+` | 0.299 | 0.310 | 0.308 |
| `-` | 0.311 | 0.300 | 0.296 |
| `*` | 0.523 | 0.354 | 0.411 |
| `/` | 0.594 | 0.608 | 0.653 |
| `inv` | 0.587 | 0.469 | 0.458 |
| `sqrt` | 0.580 | 0.609 | 0.583 |
| `fma` | 38.321 | 5.224 | 7.110 |

The sampled route ceilings are 4 units for division, reciprocal, and
square root. Fused multiply-add uses 64 units for Double16 and 8 units
for the wider pairs. These are ceilings for the stated samples.

References

- [Joldeş, Muller, and Popescu, ACM TOMS 44(2), 2017](https://doi.org/10.1145/3121432)
- [Muller and Rideau, ACM TOMS 48(1), 2022](https://doi.org/10.1145/3484514)
