# Random numbers

Use `rand(T)` for a [uniform sample](glossary.md#glossary-random) on the unit interval and
`rand(T, n)` for a vector of samples. The complex sampler draws
the real and imaginary parts separately.

For a real pair with `p` bits per word, the uniform sampler uses multiples
of `2^-2p` in `[0, 1)`. A sample can have a high word of one and a
negative low word. Compare the pair itself when checking that it is
less than one.

For real DoubleFloats, `randn(T)` draws a [standard normal sample](glossary.md#glossary-random).
`randn(Double16)` evaluates the polar transform in `Double32` so small
sampled radii stay in range, then rounds the result to `Double16`.
`randpm(T)` applies a random sign to a uniform sample. For complex
values, `randpm` applies signs to the two components independently.

```@example random_samples
using DoubleFloats, Random

rng = MersenneTwister(42)
uniform = rand(rng, Double64, 4)
normal = randn(rng, Double64)
signed = randpm(rng, ComplexDF64, 4)

@assert length(uniform) == length(signed) == 4
@assert normal isa Double64
nothing
```

An [explicit RNG](glossary.md#glossary-random) makes the example
independent of the session's default generator. The explicit `randpm`
methods accept any `AbstractRNG`.
