# Host power routes

A pair exponent that is an exact integer of magnitude at most `2^20`
uses integer exponentiation. All remaining pair exponents use the
exponential of the exponent times the logarithm of the base. The
logarithm retains its real-domain checks, and the integer route retains
support for negative bases.

The forward error tests use 10,000 inputs per route and width. The
fixture uses bases near one, an integer exponent of three, and
fractional exponents from 0.2 to 0.9. The sampled ceiling of 2.2
working units applies to this fixture. Larger exponents can amplify
the errors of the logarithm and product. The focused corpus retained
all 12 power subject digests. On Julia 1.13.3, six 256-input sweeps took
0.79 to 1.06 times their previous median times, with zero allocations.
