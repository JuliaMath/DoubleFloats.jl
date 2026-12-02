# Gate 4 closure checks

The candidate includes N-35's real-power route at the existing
2.225-unit ceiling. N-37 remains inapplicable under R3 because the
retained host routes still use Float128. D8 keeps broadcast on the
explicit `simdmap!` API. All-platform bit identity and an
invalidation comparison are prerequisites only for enabling the
optional transparent method.

| Check | Evidence or required result |
|:--|:--|
| Criterion 5, package quality | The full local Julia 1.13.3 suite passed, including Aqua, the golden corpus and 4,325,928 route checks. The standard candidate CI jobs still need to run. |
| Criterion 6, core dependencies | Only Quadmath remains as the R3 exception. Core-only load and route tests cover the extension boundary and retained preconditions. |
| Criterion 7, host performance | All 179 shared subjects met the limits in the local two-round comparison with 1.13.3. Keep the standard CI comparison on the candidate revision. |
| Criterion 9(a), compiled carrier | `test/gpu32/survey.jl --carrier` passed all 77 checked signatures offline. This uses the scope of the device-carrier ruling. The full informational survey historically includes legacy `Double32` and complex methods. |
| Criterion 9(b), host accuracy | The carrier sweeps cover gradual and flushed underflow. N-35 used seven million cases per mode, including the overflow and zero cuts. |
| Criterion 9(c), device identity | Run `test/gpu32/runtests.jl` on the CUDA control and save the `devicecheck` report and host/device comparison. |
| CUDA floors | On the same control, compare add, multiply and fused multiply-add chains against 1.13.3. Require at least 4× release throughput, 90% of ordinary throughput with one zero lane per 32, and 90% of word-kernel throughput. |

## Evidence to collect on the CUDA control

Use a Julia environment containing CUDA and a local checkout of
DoubleFloats `release-1.13` at version 1.13.3 for `RELEASE_ENV`.
The `test/gpu32` environment points at the candidate checkout.
Run both commands from that candidate revision.

```sh
julia --project=test/gpu32 test/gpu32/runtests.jl
julia benchmark/studies/gpu32/gate4.jl RELEASE_ENV test/gpu32
```

Save the candidate commit, driver and device, package versions, probe
results, identity counts and throughput ratios together. The CUDA
worker stops if it cannot communicate with the driver. The local run
reached that condition. Publish `2.0.0-beta.2` once the candidate
passes the standard CI and the CUDA control checks. The no-Float64
device qualification remains a release-candidate requirement.

[Gate 4 measurements](gate4-replacements.md) · [Release criteria](../apothecary.md#13-release-criteria)
