# Gate 4 closure checks

The candidate includes N-35's real-power route at the existing
2.225-unit ceiling. N-37 remains inapplicable under R3 because the
retained host routes still use Float128. D8 keeps broadcast on the
explicit `simdmap!` API. All-platform bit identity and an
invalidation comparison are prerequisites only for enabling the
optional transparent method.

| Check | Evidence or required result |
|:--|:--|
| Criterion 5, package quality | The full local Julia 1.13.3 suite passed, including Aqua, the golden corpus and 4,325,928 route checks. All nine hosted Julia test jobs and the documentation build passed. |
| Criterion 6, core dependencies | Only Quadmath remains as the R3 exception. Core-only load and route tests cover the extension boundary and retained preconditions. |
| Criterion 7, host performance | All 179 shared subjects met their limits against 1.13.3 locally and in hosted CI. |
| Criterion 9(a), compiled carrier | `test/gpu32/survey.jl --carrier` passed all 77 checked signatures offline. This uses the scope of the device-carrier ruling. The full informational survey historically includes legacy `Double32` and complex methods. |
| Criterion 9(b), host accuracy | The carrier sweeps cover gradual and flushed underflow. N-35 used seven million cases per mode, including the overflow and zero cuts. |
| Criterion 9(c), device identity | The hosted-CI candidate had nine reciprocal low-word mismatches. The local follow-up passed CUDA word identity and all 195 CUDA checks. |
| CUDA floors | Require 4× release throughput, 90% of ordinary throughput with one zero lane per 32, and 90% of word-kernel throughput. The local follow-up cleared every floor twice. |

## Qualification results

The tested candidate was `00bb1776e80c1f9f110deba452a58e0b93695228`.
Hosted CI passed before CUDA execution on the same commit.
[Test matrix](https://github.com/JuliaMath/DoubleFloats.jl/actions/runs/46874880731) ·
[Documentation](https://github.com/JuliaMath/DoubleFloats.jl/actions/runs/46874880739) ·
[Host benchmark](https://github.com/JuliaMath/DoubleFloats.jl/actions/runs/46874880749)

The control was an NVIDIA GeForce RTX 5090 (SM 120), driver 615.78.08,
CUDA.jl 6.5.1, CUDA runtime 13.4.0, and Julia 1.13.3. The 77 compiled
carrier signatures and 12 device probe and IR checks passed. The
arithmetic, transport, exponential and logarithmic, and remainder
groups passed all 54 checks. The circular and hyperbolic group passed
28 of 37 comparisons. A separate run passed the real-power word
comparison that followed the failing group.

| Functions | Input range | Low-word mismatches out of 256 per function |
|:--|:--|:--|
| `csch`, `sech`, `coth` | 0.01 to 16 | 90, 96, 30 |
| `csc`, `sec`, `cot` | 0.01 to 2,048 | 85, 70, 92 |
| `csc`, `sec`, `cot` | 2⁷⁰ to 2⁸⁰ | 93, 70, 100 |

All sampled high words matched. Feeding the same sine results to
the reciprocal kernel reproduced 85 low-word differences. All 256
Float32 seeds matched on host and device with either `inv(h)` or
`1f0 / h`. The division seed gave the same mismatch count.

| Chain | Candidate / 1.13.3 (≥4×) | Zero-lane / ordinary (≥90%) | Candidate / word (≥90%) |
|:--|--:|--:|--:|
| Add | 4.45×, 6.97× | 155.4%, 105.7% | **64.4%**, 93.9% |
| Multiply | 8.13×, 8.03× | 99.6%, 100.2% | 100.3%, 103.5% |
| Fused multiply-add | **0.97×, 0.97×** | 92.5%, 92.2% | 99.7%, 99.7% |

The table gives the first run and repeat in that order. Each used
4,194,304 lanes and 64 operations per chain.

## Local follow-up

Commit `21be816c` corrected the six reciprocal functions with explicit
Float32 FMAs. All six matched both words on 73,243 inputs per function.

The FMA follow-up checks the range and cancellation once and uses the
same compensated rounding sequence as `Double32` inside that range.
The product uses a signed-zero FMA addend to preserve separate
rounding. The checked path still handles cancellation, extreme
exponents and nonfinite operands. Exact zero products with a zero
addend share the ordinary branch and preserve the zero sign.

On the same RTX 5090, the full suite passed all 195 CUDA checks.
FMA matched host words for 75,000 inputs spanning mixed exponents,
dominant addends and cancellation. The MPFR sweep used 750,000 inputs
per underflow mode and matched the existing checked kernel word for
word. The maximum error was 7.9866 working units in both modes,
within the FMA route's 8-unit limit.

| Chain | Candidate / 1.13.3 (≥4×) | Zero-lane / ordinary (≥90%) | Candidate / word (≥90%) |
|:--|--:|--:|--:|
| Add | 6.87×, 6.94× | 100.5%, 98.0% | 102.9%, 100.4% |
| Multiply | 8.22×, 8.20× | 98.3%, 100.0% | 100.0%, 102.7% |
| Fused multiply-add | 5.65×, 5.72× | 101.4%, 100.4% | 99.6%, 101.0% |

The table gives two runs of the same 4,194,304-lane, 64-operation
benchmark. A diagnostic launch with a trivial exceptional branch reached
11.71 billion lanes/s versus 6.33 billion with the checked fallback.
The compiled kernel reserved 488 bytes of local memory per thread with
the fallback linked. The production schedule keeps the checked path
for exceptional inputs.

## Final Gate 4 qualification

Candidate `d0c287ca52f8424b497af19582df2c7373591440` passed hosted CI,
then the CUDA control checks on the same commit. All 179 hosted
benchmark subjects met their limits.
Batch `Double32` square root took 0.60 μs versus 2.17 μs for 1.13.3.
The batch implementation checks the ordinary range by block and
retains scalar evaluation for exceptional inputs. Both words matched
scalar results in gradual and flushed underflow modes.

[Hosted test matrix](https://github.com/JuliaMath/DoubleFloats.jl/actions/runs/46893085172) ·
[Documentation build](https://github.com/JuliaMath/DoubleFloats.jl/actions/runs/46893085163) ·
[Hosted benchmark](https://github.com/JuliaMath/DoubleFloats.jl/actions/runs/46893085164)

The CUDA suite passed all 195 checks on the RTX 5090, including 77
compiled carrier signatures and host/device identity checks. The
throughput comparison used 4,194,304 lanes, 64 operations per chain,
and DoubleFloats 1.13.3 as the baseline.

| Chain | Candidate / 1.13.3 (≥4×) | Zero-lane / ordinary (≥90%) | Candidate / word (≥90%) |
|:--|--:|--:|--:|
| Add | 6.86× | 99.9% | 100.4% |
| Multiply | 8.00× | 100.0% | 100.4% |
| Fused multiply-add | 5.57× | 100.1% | 99.9% |

The `2.0.0-beta.2` tag identifies the qualified candidate.

## Reproducing the CUDA checks

Use a Julia environment containing CUDA and a local checkout of
DoubleFloats `release-1.13` at version 1.13.3 for `RELEASE_ENV`.
The `test/gpu32` environment points at the candidate checkout.
Run both commands from that candidate revision.

```sh
julia --project=test/gpu32 test/gpu32/runtests.jl
julia benchmark/studies/gpu32/gate4.jl RELEASE_ENV test/gpu32
```

The 2.0 release candidate requires full device qualification without
using `Float64` in device code. The RTX 5090 is eligible when that
code meets P-F32.

[Gate 4 measurements](gate4-replacements.md) · [Release criteria](../../planning/apothecary.md#13-release-criteria)
