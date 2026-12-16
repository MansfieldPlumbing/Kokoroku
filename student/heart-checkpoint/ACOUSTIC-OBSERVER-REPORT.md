# Heart Acoustic Observer & Terminal Nasal Release Admission

- **Branch**: `antigravity/heart-acoustic-observer`
- **Base**: `origin/main` (`fa5aeb1a80d75ad2449b7762f743cd3345da6cff`)
- **Admission Status**: **`ExperimentalAdmitted`** (`HeartTerminalNasalRelease-20261216`, opt-in; baseline defaults unchanged)
- **Preserved Negative Result**: [HeartContextualN.psm1](file:///C:/Dev/Kokoroku-observer/student/HeartContextualN.psm1) (**rejected / not admitted**; pooled `WordFinal` + `UtteranceFinal` residual failed on `"We need more time."` and regressed `nasal_pan`)
- **Runtime**: PowerShell `7.7.0` / `.NET 11.0.100-preview.7.26381.103` (Windows x64)
- **Deliverables on branch**:
  - [StudentAcousticObserver.psm1](file:///C:/Dev/Kokoroku-observer/student/StudentAcousticObserver.psm1) — compiled `System.Linq.Expressions` frame measurement kernel (`116.47x` real-time) + preserved `Measure-StudentAcousticWaveReference`
  - [Test-StudentAcousticObserver.ps1](file:///C:/Dev/Kokoroku-observer/student/Test-StudentAcousticObserver.ps1) — separated acoustic measurement tests (`48 kHz`/`24 kHz`/`22.05 kHz` parity) and phonetic classification tests
  - [HeartTerminalRelease.psm1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/HeartTerminalRelease.psm1) — `SpeechPerformanceScore`-driven terminal nasal release (`Silence` gesture with `Magnitude = 0.0`, `RiseRatio = VoicedHoldFraction`)
  - [HeartAcquisitionAdmission.psm1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/HeartAcquisitionAdmission.psm1) + [admission-record.json](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/admission-record.json)
  - [Invoke-HeartAdmissionEvaluation.ps1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/Invoke-HeartAdmissionEvaluation.ps1) + [admission-ablation-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/admission-ablation-receipt.csv) + [admission-fresh-passages-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/admission-fresh-passages-receipt.csv)

## 1. Token-Aligned Ablation & Append-Silence Negative Control ("We need more time.")

Measured directly on the terminal `'m'` token clock (`NasalVoiced` in `[t0, t0+75 ms)`, `Release` in `[t0+75 ms, tEnd)`):

| Condition | NasalDur | MissingPrimary | NasalVoiced (dB / Per) | Release (dB / SibRatio) |
|---|---:|---:|---|---|
| `A0_Baseline` | 3 | 0 | `-33.15` / `0.81` | `-33.15` / `0.95` |
| `A8_AppendSilenceControl` | 3 | 0 | `-32.26` / `0.86` | **`-32.51` / `0.94`** |
| `A1_DurationOnly` | 13 | 0 | `-30.75` / `0.99` | `-39.71` / `0.92` |
| `A2_NTrajectoryOnly` | 3 | 0 | `-36.44` / `0.74` | `-49.55` / `0.88` |
| `A3_F0ReleaseOnly` | 3 | 0 | `-34.82` / `0.70` | `-38.33` / `0.91` |
| `A4_DurPlusN` | 13 | 0 | `-31.12` / `0.98` | `-50.32` / `0.38` |
| `A5_DurPlusF0` | 13 | 0 | `-31.24` / `0.99` | `-45.71` / `0.75` |
| `A6_NPlusF0` | 3 | 0 | `-36.53` / `0.55` | `-56.62` / `0.54` |
| **`A7_CombinedAll3`** | 13 | 0 | **`-31.07` / `0.98`** | **`-52.43` / `0.18`** |
| `A9_TeacherOracle` | 12 | 0 | `-32.22` / `0.96` | `-60.91` / `0.31` |

## 2. Fresh Passages Evaluation & Primary vs Coverage-Fallback Reconciliation

- **Utterance-final nasals & consecutive sentences**:
  - `The train arrived on time.`: `1_Baseline` `rel=-37.71 dB, sib=0.952, allSib=4` → `4_CombinedLearned` **`rel=-54.21 dB, sib=0.091, allSib=3, DurRMSE 2.18 -> 0.92`**.
  - `We stayed calm. They went home.`: `1_Baseline` `rel=-46.21 dB, sib=0.832, allSib=3` → `4_CombinedLearned` **`rel=-51.77 dB, sib=0.084, allSib=2`**.
  - `Open the window again.`, `Did you hear the bell ring?`, `Turn off the alarm!`: voiced nasal preserved (`-31.25, -26.91, -30.31 dBFS`), `DurRMSE` reduced (`1.82 -> 0.91`, `1.34 -> 1.26`, `2.27 -> 1.18`), `sib <= 0.04`.
- **Legitimate final fricatives** (`She likes fresh fish.`, `The glass was full of ice.`) & **final stops** (`Set the cup on the mat.`, `He took a quick nap.`): preserved cleanly.
- **Primary coverage vs fallback**: `Turn off the alarm!` triggered `Operations-coverage-q8.bin` fallback (`MissingPrimary = 2` for `'!'`, i.e., `P0!`, `P1!`) identically in `2_LearnedDurOnly`, `3_LearnedReleaseOnly`, `4_CombinedLearned`, and `Get-FastHeartGeneratorInput` baseline. **`GestureInducedMissingPrimary = false`** (`0` new missing primary keys introduced by the terminal release gesture; all affected `N` ticks use supported `N0`/`N1` bins `[2,1,-2,-3,-4]`).

## 3. Exact Integration Point (Indexed Frontend & Direct Croutons)

The acquired gesture operates purely on `[HeartScoreInput]` **between** `Get-FastHeartScoreInput` and field/crouton materialization, requiring zero changes to `Operations-q8.bin`, `HeartScore.bin`, `heartFieldKernel`, or `Convert-FastHeartPackedInput`:

```powershell
# 1. Existing indexed score preparation (Phones, Durations, F0, N, Style)
$score = Get-FastHeartScoreInput $Sentence

# 2. Optional experimental projection (no-op when disabled; preserves Style and Phones)
$dLearn = Get-HeartDurationShrinkage -Model $heartScoreBank.Model -Phones $score.Phones -LrDen 8.0 -TDen 1.0 -TMinN 999
$resamp = Resample-HeartScoreF0N -Durations $score.Durations -TargetDurations $dLearn -F0 $score.F0 -N $score.N
$proj   = Invoke-HeartTerminalReleaseProjection -Phones $score.Phones -BaseDurations $dLearn `
            -BaseF0 $resamp.F0 -BaseN $resamp.N -Policy $frozenPolicy -ExtendDuration -ApplyF0Release -ApplyNTrajectory
$score  = [HeartScoreInput]@{ Text=$score.Text; Phones=$score.Phones; Durations=$proj.Durations; F0=$proj.F0; N=$proj.N; Style=$score.Style }

# 3a. Direct crouton packed path (unchanged):
$packed = Convert-FastHeartPackedInput -Prepared $score -DecoderScales $scales -Layout $job.Layout
# 3b. Or full FP32 field path (unchanged):
$field  = $heartFieldKernel.Invoke(('^' + $score.Phones + '$').ToCharArray(), $score.Durations, $score.F0, $score.N, $heartIndexedPrimary, $heartIndexedCoverage, $missing)
```

## 4. Integration Overhead & Identified Interpreted Hot Loops (Deferred)

- **Opt-in benchmark (`50` runs, `'We need more time.'`)**: `Baseline = 2.325 ms`, `CombinedLearned = 10.646 ms` (`Overhead = 8.322 ms`, `~164.4x` real-time frontend; `DisableAll` preserves byte-identical `Field`).
- **Identified interpreted PowerShell loops causing the `8.322 ms` overhead** (deferred; not compiled in this checkpoint):
  1. `Get-HeartDurationShrinkage`: `[ScoreRow]::new(...)` key-string construction + per-token PowerShell `for` loop (`Dictionary.TryGetValue` lookups in SMA).
  2. Per-token `F0`/`N` linear resampling (`Resample-PerTokenClean` / `Invoke-HeartTerminalReleaseProjection`): nested PowerShell `for` loops over tokens and 80 Hz ticks.
  3. `New-HeartTerminalReleaseScore` + `SpeechScoreEvent` `NKnots` interpolation loop in PowerShell.
  Moving (1)–(3) into `New-HeartScoreKernel` / expression-tree delegates will eliminate the interpreted overhead when promoted.
