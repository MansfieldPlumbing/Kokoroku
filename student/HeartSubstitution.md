# Heart intermediate substitution

[Invoke-HeartSubstitution.ps1](Invoke-HeartSubstitution.ps1) is an acquisition-side diagnostic. It reads the four Heart natural observations from the accepted [speaker corpus](SpeakerObservations.md), the verified Windows Heart package and the stock CLR renderer. It phonemizes the same normalized text, checks phone-string and acoustic-style identities, and uses the existing Student kernels and stock decoder and generator. No teacher acquisition is needed.

```powershell
./student/Invoke-HeartSubstitution.ps1 -Corpus $speakerCorpus -Destination $newOutput `
    -HeartPackage $heartDll -Renderer $stockRendererDll -InputRepository C:/Dev/Kokoroku
```

The Windows measurement used PowerShell 7.7.1, Direct convolution, four renderer threads and seed 17. The [artifact receipt](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/provenance.csv) identifies the numerical sources and binaries. It hashed the acquisition script at the end, after an added stock-draw assertion. The [reconstructed capture source](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/Invoke-HeartSubstitution.capture.ps1) restores the original assertion block. The stronger guard was exercised on a nine-arm repeat of the cup statement. The current entry pins source bytes before capture and checks them after capture. [Observation rows](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/observations.json) bind the exact text and phone stream, stock record and style identities, duration, decoder F0, signed N, excitation F0, field, draw and PCM hashes. The per-arm binary operands retain little-endian i32 duration at 40 Hz and FP32 controls and channel-major field at 80 Hz. WAVs are mono FP32 at 24 kHz. Seeded draws are shared byte for byte at equal sample extents. Changing duration regenerates draws at the resulting extent.

## Substitutions

| Arm | Change and dependency |
| --- | --- |
| 00 | Retained stock clock, controls and field replayed through the common generator. |
| 01 | Student clock, controls and field through that same generator. |
| 02 | Stock duration with the Student motion and field recomputed on its token clock. |
| 03–05 | Stock F0, signed N and both curves respectively, moved to Student's clock by linear interpolation between the endpoints of each matched token. Student recomputes the field. The F0 arms also drive excitation with the substituted F0. |
| 06 | Regridded stock F0 drives excitation alone. Student field, clock, and decoder controls stay fixed. |
| 07 | Stock decoder computes the acoustic field from the same Student duration, F0 and signed N supplied in arm 01. Pitch excitation and draws remain identical. This substitutes the acoustic realization path including the aligned stock text encoding. |
| 08 | Exact stock duration, F0 and signed N drive the Student field. The generator sees identical style, excitation F0, draws and sample extent to arm 00. |

Clock compatibility requires one duration per padded token, two control ticks per duration frame and 512 field values per tick. The interpolation arms are diagnostics. They preserve token ownership and endpoint values while changing intermediate timing within the token. The stock-clock arms use exact natural stock arrays.

## Listening set

Each playlist plays **stock → Student → stock decoder with Student controls → Student field with stock controls**. The clips have 600 ms of silence between them. Audio samples are preserved without gain, format or precision changes.

| Text | Comparison WAV |
| --- | --- |
| The red cup is here. | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/cup-statement/listen.wav) |
| Did you say ship or sheep? | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/ship-sheep/listen.wav) |
| No, put the red cup here! | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/red-cup/listen.wav) |
| Before the rain reached the harbor, we folded the canvas, tied the ropes, and carried the boxes inside. | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/harbor/listen.wav) |

The separate WAVs retain all nine arms, including timing, pitch, N and excitation comparisons. [Listening index](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/listening.csv) · [Numerical comparisons](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/metrics.csv)

## Interpretation

All four stock replays reproduce the original PCM and draw hashes. The shared generator can therefore realize the retained stock result from its original operands in this CPU path. The comparison holds the phone strings fixed. It cannot assess whether the shared linguistic interpretation is correct when the phonemizer itself makes an error.

The field comparison with exact stock duration, F0 and signed N still leaves a large residual. The reciprocal arm replaces the decoder and aligned text pathway with Student's score held fixed. These two arms isolate a substantial acoustic-realization dependency. Timing and pitch also differ. The current evidence cannot rank their audible contribution relative to the field. The review channel did not provide audio playback, so the listening set is prepared for a listener judgment.

| Case | Stock / Student ticks | Duration MAE, 40 Hz frames/token | Student F0 RMSE on stock clock, Hz | Student signed N RMSE on stock clock | Student field RMSE with exact stock controls |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cup statement | 142 / 144 | 0.458 | 32.87 | 1.593 | 1.692 |
| Ship or sheep | 162 / 164 | 0.407 | 32.28 | 1.520 | 1.584 |
| Cup exclamation | 182 / 180 | 0.344 | 40.77 | 1.630 | 1.581 |
| Harbor list | 516 / 492 | 0.472 | 48.38 | 1.467 | 1.567 |

The duration error includes the two padded tokens. Student context backoff affected 5, 8, 11 and 39 token positions respectively. With Student controls fixed, replacing the decoder field changed it by 1.566–1.678 RMSE across the four cases.

With exact stock controls held fixed, a separate probe replaced the 512 text-state channels, the 512 duration-state channels, and both in the inputs to Student's sparse field projection. The probe reproduced arm 08 before replacing any state. Substituting both stock blocks reduced field RMSE by 5.3%, 1.2% and 2.0% on the cup statement, cup exclamation and harbor list. It increased error by 0.3% on the ship–sheep question. Under these controls, the existing projection still leaves most of the field error even when it receives both stock context blocks. [Context probe](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/context-probe.csv) · [Probe source](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/Probe-Context.ps1)

As a test of scope, the mean stock-minus-Student residual per field channel from the three shorter prompts increased RMSE on the held-apart harbor list from 1.567 to 1.575. A reusable constant per channel failed this transfer test. The next narrow product test is a correction conditioned on token context or phase, with stock controls and generator held fixed. Gate that change on held-apart field measurements and matched listening. [Field offset probe](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/field-offset-probe.csv)

The scope analysis compares full-resolution stock curves with a single utterance mean, token-local means and endpoint ramps. Token means leave 8.7–15.4% of F0 and 11.0–24.0% of signed N centered energy. Endpoint ramps increase the residual for F0 on all four inputs and reduce it for N on three. These are descriptive reconstructions derived from the same curves, with no fit on other utterances and no audio replacement. They test how much can be represented at token scope and leave the remaining trajectories available at full resolution. They give no lower bound on the number of independent tick values needed by a better description. [Scope analysis](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/scope.csv)

The six Student cases passed all 30 comparisons again. [Student regression](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-regression.log) · [Operand and replay checks](C:/Dev/Kokoroku-Heart-release-assets/heart-substitution-final/verification.log)
