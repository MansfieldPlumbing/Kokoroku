# Heart decoder reductions

The recovery reference is the original five-block decoder running on Student's 512-channel aligned text, duration, F0, signed N and acoustic style. Shipping Student supplies the field-time and coefficient budget. A second target runs the original decoder with stock text encoding on that same Student clock. This separates changes to the decoder from mismatches in its text input. Every variant returns a 512-channel FP32 field at 80 Hz.

The [original three frozen prompts](HeartFieldQualification.csv) supplied the comparison. Fox and harbor came from the reserved partition of the [accepted observation plan](SpeakerObservationPlan.csv). Their retained encodings were read after choosing the first reduced arm. The only borrowed statistics came from the pre-existing development sentence “The red cup is here.” There was no fitting or additional stock acquisition. [Comparison operands](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/final/reference-inputs.csv) · [Reserved observation identities](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/heldout-inputs.csv)

## What survives

| Intervention | Result |
| --- | --- |
| Live normalization | Reusing another utterance's statistics at all ten sites left 1.15–1.56 RMSE against recovered. Reusing them at the final two sites only left 0.52–0.59. Preserving per-channel means while sharing one variance per site left 3.02–3.13. The finite support of the convolutions alone cannot account for the surviving cross-utterance dependence. |
| Temporal and channel mixing | A center tap retains dense channel mixing while removing neighboring time taps. Using center taps in every block left 2.37–2.41 RMSE. Replacing both convolutions with center taps in the first post-encode block (`decode.0`) left 0.73–0.78 and reduced the error against the clock-matched stock target by 29–39%. The final block's two mixing operators were individually more sensitive, leaving 1.31–1.37 and 1.83–1.84. |
| Nonlinearity and its interaction with normalization | Replacing all leaky activations with identity left 5.63–5.71 RMSE. Combining identity activations with borrowed statistics left roughly 1,164–1,394, far beyond either intervention alone. Linearizing only the first activation of the final block left 0.82–0.87. Linearizing the second alone left 4.59 on garden. |
| Residual paths | Removing shortcuts across the stack left 1.91–2.06 RMSE. Keeping only the shortcut in the final block left 2.46–2.48. Bypassing one of the first three decode blocks entirely left 1.70–2.52. Changing a branch and bypassing a block are distinct interventions with different downstream inputs. |
| Final 40-to-80 Hz expansion | Nearest-neighbor expansion with the original downstream convolutions left 2.60–2.68 RMSE. Combining nearest-neighbor expansion with center taps for both final convolutions forces both ticks of each pair to match. Its within-pair error reached the repeated-pair floor even though it still has learned channel mixing and live normalization. |

The 42.6–45.6% within-pair contribution previously measured on the stock clock splits residual energy into two independent terms, half the squared sum and half the squared difference of the two tick errors. On Student clocks, the best possible field constrained to one repeated value per pair still has 1.10–1.11 RMSE to recovered, even with oracle pair means. The learned expansion and subsequent time mixing affect the pair mean too. In the garden list, replacing the learned expansion with repetition raised pair-mean MSE to 5.82 and within-pair MSE to 1.34. Centering the early block kept those errors to 0.38 and 0.15. [Full comparison and resource table](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/final/metrics.csv)

## Exact reuse and cost

The exact variant retains only live channel means and variances in the original FP64 token-group reduction order. It skips exporting token statistics, uses the projected FP32 style gain and offset for each site, and combines normalization and leaky activation in one output pass with the original rounding points. The style projections cost 75,856 bytes for the ten sites and can be reused for the same exact acoustic style vector. Projecting the final shortcut at 40 Hz and then repeating it gives the same result as repeating before the pointwise projection. The final depthwise expansion uses one ordered tap on the even phase and two on the odd phase, with the last input neighbor padded by zero. The separate exact arm with the original expansion controls for this change. The exact reduced field and generator WAV matched the recovered reference byte for byte on all five prompts.

The Windows i7-1185G7 measurements used PowerShell 7.7.1 and four renderer workers. Times are three-call warm medians after one warmup. Student times cover its projection from its context and curves. Decoder times start at the aligned input and exclude text expansion, the generator and file writes. The independent text-to-PCM runs below include the text expansion, controls and generator. Timings are local measurements.

| Field path | Glass / keys / garden warm ms | Effective field coefficient bytes | Managed allocation per garden call | Nominal convolution products for garden |
| --- | ---: | ---: | ---: | ---: |
| Shipping Student | 57.5 / 55.9 / 93.9 | 546,944 | — | — |
| Recovered | 234.2 / 188.9 / 359.4 | 134,469,088 | 70,085,672 | 6.52B |
| Exact reduction | 261.9 / 209.9 / 389.1 | 134,469,088 | 46,071,576 | 6.42B |
| Center taps in `decode.0` | 179.2 / 221.3 / 349.4 | 117,151,200 | 46,056,960 | 5.59B |

Coefficient bytes represent the effective folded FP32 payload plus norm vectors and biases. The existing direct worker adds a packed copy of its dense convolution weights. That copy is 124,534,784 bytes for the full decoder and 107,216,896 bytes for the `decode.0` reduction. The study process also retains source checkpoint tensors and other arms' caches. A prepared deployment could omit those. The largest direct convolution's padded input and output together occupy 2,487,096 bytes on garden. The managed allocation figure is total allocation over the call, including temporary arrays and orchestration. It bounds fresh managed allocation without claiming the process peak or total resident memory. Exact reuse saves allocation and leaves dense convolution as the major compute and storage cost. [Raw coefficient inventory](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/decoder-storage.csv) · [Resource measurements](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/final/metrics.csv)

## Independent realization

The investigation composes the accepted controls and context function with its single `Predict` call removed. It checks duration, both curves and the selected style against shipping Student before timing. The end-to-end runs start at text, use the same generator and seeded draws, and check the valid sample extent. They retain full-resolution fields and mono 24 kHz FP32 WAVs. The one-shot timings include first-use effects and are reported by stage in the receipt.

The selection required a minimum 20% RMSE reduction against the clock-matched stock target on every comparison utterance, followed by the smallest coefficient payload and the largest minimum gain. Centering `decode.0` or `decode.1` alone reached that threshold at the same size. Centering both reduced the payload to 99,833,312 bytes, with a minimum gain of 14.6%. Pairing either with centered encode gave minimum gains of 10.7% and 17.2%. Centering all three regressed on at least one prompt. Among the measured cuts, the more economical useful graph preserves the five blocks, their residual and nonlinear paths, live normalization, and the learned 80 Hz phase relationship. The selected arm still takes 3.1–4.0 times the Student projection in the main measurement. It stays outside the shipping package. [Early block combinations](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/early-combinations/ranking.csv)

| Reserved prompt | Student → recovered → reduced RMSE to stock text on Student clock | Play Student / recovered / reduced |
| --- | --- | --- |
| Will the quiet fox cross the bridge? | 1.599 → 0.831 → 1.051 | [Student](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/fox-student.wav) · [Recovered](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/fox-recovered.wav) · [Reduced](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/fox-center-decode.0.wav) |
| Before the rain reached the harbor, we folded the canvas, tied the ropes, and carried the boxes inside. | 1.574 → 0.774 → 1.070 | [Student](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/harbor-student.wav) · [Recovered](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/harbor-recovered.wav) · [Reduced](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/heldout/harbor-center-decode.0.wav) |

The final qualification repeated all 16 reserved field and WAV hashes across two processes. [Comparison renders and timings](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/final/render.csv) · [Reserved renders](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/qualification/render.csv) · [Reserved numeric results](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/qualification/heldout-metrics.csv) · [Repeat hashes](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/repeat.csv)

All 30 reference tensor comparisons passed against the accepted shipping package. The canonical source, Windows launcher and generator remained the same identities. [Shipping regression](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/student-regression.log) · [Shipping artifacts](C:/Dev/Kokoroku-Heart-release-assets/heart-decoder-reductions/shipping-identities.csv)

## Reproduce

```powershell
$assets = 'C:/Dev/Kokoroku-Heart-release-assets'
$output = "$assets/heart-decoder-reductions"
& "$assets/PSC.ps1" -SourcePath ./student/HeartDecoderReduction.ps1 -ClassName HeartDecoderReduction `
    -DeclarationsOnly -Deterministic -OutputPath "$output/PrivateReduction.dll"
$inputs = @{
    KernelAssembly = "$output/PrivateReduction.dll"
    PriorEvidence = "$assets/heart-field-investigation/final"
    HeartPackage = "$assets/native-voices/windows/Kokoroku.dll"
    Renderer = "$assets/renderer-provenance/Kokoro.OfflineRender.dll"
    InputRepository = 'C:/Dev/Kokoroku'
}
./student/Invoke-HeartDecoderReduction.ps1 @inputs -Root "$output/repeat-study"
./student/Invoke-HeartDecoderReduction.ps1 @inputs -Root "$output/repeat-heldout" `
    -HeldoutCorpus "$assets/speaker-observations/corpus" -MeasuredRanking "$output/repeat-study/ranking.csv"
```
