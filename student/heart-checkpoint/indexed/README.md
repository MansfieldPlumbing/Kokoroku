# Kokoroku Heart indexed frontend / direct croutons — private integration checkpoint

2026-12-16 UTC. PowerShell 7.7 / .NET 11, Linux x64. Derived from the verified `Kokoroku-Heart-CompactFrontend-20261216.zip` checkpoint, with its original oracle intact. No generator weights, CPU renderer, training corpus, ONNX, Python inference, or QNN runtime. No repository changes. This is NOT a native or public release.

## Entry points

```powershell
. ./faculty/Open-FastHeartFrontend.ps1
$input = Get-FastHeartGeneratorInput 'Measure the vision carefully.'
$input | Select-Object Phones,Precision,@{n='Ticks';e={$_.F0.Length}}
```

`HeartGeneratorInput` is unchanged: channel-major FP32 Field, 512×D; F0 and N, D float32 values; padded token Durations, int32; Style, 128 float32. D is generator/decoder-output ticks at 80 Hz, not duration units. The expected 24 kHz PCM sample count is 300D. Keep signed F0. The original `Get-HeartGeneratorInput` is retained as reference, and the loader selects compact Q8 for both banks.

The fast kernel converts bank keys once to integer identities, including the distinct signed-zero pitch/energy bins, uses contiguous row accumulation, and retains the original order of float32 addition. The prosody kernel evaluates the base vector once per token and selects the original duration and F0/N residual views. Both are PowerShell-authored expression kernels. The original score-key creation is retained; there is no utterance-level output cache. Existing bank data are unchanged.

## Direct packing (no full FP32 field)

```powershell
# Import actual repository capture kernels; the archived November module is verification-only.
Import-Module /path/to/Kokoroku/tools/Kokoro.CaptureKernels.psm1
. ./faculty/Open-FastHeartPacked.ps1
$score = Get-FastHeartScoreInput 'Measure the vision carefully.'
# Build an exact-length seeded generator-only job using the existing repository layout.
# $scales must belong to that job's calibrated generator; do not use test-only values.
$packed = Convert-FastHeartPackedInput -Prepared $score -DecoderScales $scales -Layout $job.Layout
```

The typed `HeartScoreInput` has D/F0/N/style but no Field. `HeartPackedInput` has Activation, Style, Ticks, Samples, offsets, Precision, missing primary bearings, PackMs and CoefficientAdmission=false. Each row is accumulated, range-checked, quantized to biased u16, and emitted in the repository's 32×32 crouton order. A separate full FP32 field is not allocated. The existing repository `ConvertTo-KokoroGeneratorInput` appends signed Q16 pitch and seeded excitation metadata; the packed crouton buffer is still copied into the final activation buffer. Preserve existing native transport. No new coefficient generator, transport, or device schedule is created here.

Actual current decoder scales, dependent quantization tables, per-style AdaIN/Snake coefficients, real variable-length layout and on-device execution remain unqualified. Do not send synthetic activation fixtures to hardware. The older recovered October fixture is for a diagnostic only; 11/40 cases exceed its range.

## Phonics cold path

The original pinned Phonemizer.dll has empty CorePhonics.EmbeddedStatistics(). On first OOV the original runtime trains the full phonics model; a 42.7 s cold outlier was observed. Export-PhonicsStatistics.ps1 invokes that same assembly's existing ExportStatistics offline (40.89 s in this environment), yielding 1,497,395 bytes of native-format text statistics. The fast loader pins and loads it through the existing LoadStatistics method. It does not replace the learned pronunciation policy. Fresh-process gate confirmed Loaded=True, Trained=False, and exact stored phonemes for the OOV sentence. First lexical initialization is still approximately 1.3 s in this environment; after that the first OOV probe was 8.77 ms in a separate test. No claim of same startup timing on mobile.

Four acoustic banks total 3,433,695 bytes (3.27 MiB); the extra phonics statistics add 1,497,395 bytes (1.43 MiB). Phonemizer.dll is the unchanged existing managed binary. Exact binary build provenance and redistribution notices still need review.

## Verified results

| Test | Result |
|---|---|
| Original compact oracle vs indexed, 40 text cases | 40/40 exact Phones, precision, missing primary, durations, F0, N, Field, Style; stored reference hashes also verified |
| Warmed text-to-FP32 field, 3×40 cases, 222.45 audio seconds | First run 188.44× reference, 969.25× indexed; final preloaded run 116.42× reference, 771.82× indexed |
| Direct vs staged activation, 40 cases | 6,814,592 exact bytes, 6 boundary cases, 5/5 negative controls |
| Warmed complete text-to-packed activation, 3×40 cases | 77.93× staged, 409.53× direct; 222.45 audio seconds, 543.1782 ms direct |
| Historical October calibration scales, 40 cases | 29 exact packed, 11 range rejected by both paths, maximum abs code 50,219.52 (limit 32,767.5) |
| New diagnostic release coverage, 20 cases | 18 exact, 1 unsupported emoji rejected, 1 oversized phoneme sequence requires segmentation |

These are aggregate speech seconds divided by elapsed host seconds, not median speed or full TTS. Timing runs are from this Linux Xeon container, alternating paths and excluding initialization, comparison, and device execution. Synthetic scale/layout in the direct parity and timing tests. Historical test uses real recovered October scales with synthetic exact-length layouts; it does not establish compatibility with the current November resident generator. The fixture's weights and tables match their historical manifest, but are not included in this frontend package.

## Reproduce

```powershell
pwsh -NoProfile -File ./verification/Test-HotPath.ps1
pwsh -NoProfile -File ./verification/Test-DirectCroutons.ps1
pwsh -NoProfile -File ./verification/Test-PackedThroughput.ps1
pwsh -NoProfile -File ./verification/Test-HistoricalCalibration.ps1
pwsh -NoProfile -File ./verification/Test-ReleaseCoverage.ps1
```

`verification/` includes original receipts, all new raw CSV measurements, logs and the historical fixture metadata. The historical JSON is verification evidence, not a runtime dependency. The original compact test remains usable separately; the preloaded fast profile runs independent of any generator.

## Next gates

1. Recover the exact current resident generator calibration/fixture and reconcile its decoder input range with procedural fields; rebuild dependent scales and tables together if needed. Do not arbitrarily enlarge scales while retaining dependent quantization constants.
2. Qualify all necessary style/normalization coefficients and real variable-length job emission, including the multiple-of-16 regression, then execute on SM8550.
3. Implement bounded document segmentation, unsupported-symbol policy, cross-segment prosody/pause policy and a real streaming writer. The current 510-phoneme cap is deliberate and remains in place.
4. Measure sustained mobile text-to-PCM throughput, including host preparation, RPC, output and startup; confirm voice quality. Compile the stable typed implementation through PSC; expression kernels here are currently JIT compiled, not yet PSC/NativeAOT admitted.
