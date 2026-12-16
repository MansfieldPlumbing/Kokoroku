# Heart Acoustic Observer & Terminal Nasal Release Admission

- **Branch**: `antigravity/heart-acoustic-observer`
- **Base**: `origin/main` (`fa5aeb1a80d75ad2449b7762f743cd3345da6cff`)
- **Admission Status**: **`ExperimentalAdmitted`** (`HeartTerminalNasalRelease-20261216`, opt-in; baseline defaults unchanged)
- **Runtime**: PowerShell `7.7.0` / `.NET 11.0.100-preview.7.26381.103` (Windows x64)
- **Deliverables on branch**:
  - [StudentAcousticObserver.psm1](file:///C:/Dev/Kokoroku-observer/student/StudentAcousticObserver.psm1) — compiled `System.Linq.Expressions` frame measurement kernel (`116.47x` real-time) + preserved `Measure-StudentAcousticWaveReference`
  - [Test-StudentAcousticObserver.ps1](file:///C:/Dev/Kokoroku-observer/student/Test-StudentAcousticObserver.ps1) — separated acoustic measurement tests (`48 kHz`/`24 kHz`/`22.05 kHz` parity) and phonetic classification tests
  - [HeartContextualN.psm1](file:///C:/Dev/Kokoroku-observer/student/HeartContextualN.psm1) — preserved negative-result pooled `N` module (**rejected / not admitted**)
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

- `A8_AppendSilenceControl` proves appending silence after `'m'` does not remove the defect (`-32.51 dBFS`, `SibRatio 0.94`).
- `A6_NPlusF0` without duration extension attenuates and degrades the voiced nasal (`-36.53 dBFS`, `Per 0.55`).
- `A7_CombinedAll3` preserves the audible voiced nasal (`-31.07 dBFS`, `Per 0.98`) while eliminating the release frication (`-52.43 dBFS`, `SibRatio 0.18`).

## 2. Fresh Passages Evaluation (10 Unseen Passages, Frozen Policy)

- **Utterance-final nasals & consecutive sentences**:
  - `The train arrived on time.`: `1_Baseline` `rel=-37.71 dB, sib=0.952, allSib=4` → `4_CombinedLearned` **`rel=-54.21 dB, sib=0.091, allSib=3, DurRMSE 2.18 -> 0.92`**.
  - `We stayed calm. They went home.`: `1_Baseline` `rel=-46.21 dB, sib=0.832, allSib=3` → `4_CombinedLearned` **`rel=-51.77 dB, sib=0.084, allSib=2`**.
  - `Open the window again.`, `Did you hear the bell ring?`, `Turn off the alarm!`: voiced nasal preserved (`-31.25, -26.91, -30.31 dB`), `DurRMSE` reduced (`1.82 -> 0.91`, `1.34 -> 1.26`, `2.27 -> 1.18`), `sib <= 0.04`.
- **Legitimate final fricatives** (`She likes fresh fish.`, `The glass was full of ice.`) & **final stops** (`Set the cup on the mat.`, `He took a quick nap.`): preserved identically.
- **Per-tick bin & coverage verification**: All affected ticks map to supported `N0`/`N1` bins in `Operations-q8.bin` (`[2,1,-2,-3,-4]`), `MissingPrimary = 0` across all renders.

## 3. Integration Benchmark & Parity

- **Disabled parity**: `DisableAll` produces **byte-identical** `Field` output to `Get-FastHeartGeneratorInput`.
- **Opt-in integration benchmark (`50` runs, `'We need more time.'`)**: `Baseline = 2.325 ms`, `CombinedLearned = 10.646 ms` (`Overhead = 8.322 ms`, `~164.4x` real-time frontend).
- **Private listening reel**: `build/admission-20261216/ab/ablation-ab-reel.wav` (`A0..A9`, `-22 dBFS` level-matched).
