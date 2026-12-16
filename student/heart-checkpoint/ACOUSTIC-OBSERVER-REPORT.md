# Heart Acoustic Observer & Coupled Terminal Release Investigation

- **Branch**: `antigravity/heart-acoustic-observer`
- **Base**: `origin/main` (`fa5aeb1a80d75ad2449b7762f743cd3345da6cff`)
- **Runtime**: PowerShell `7.7.0` / `.NET 11.0.100-preview.7.26381.103` (Windows x64)
- **Deliverables on branch**:
  - [StudentAcousticObserver.psm1](file:///C:/Dev/Kokoroku-observer/student/StudentAcousticObserver.psm1) — compiled `System.Linq.Expressions` frame measurement kernel (`New-StudentFrameBatchKernel`) + preserved scalar reference (`Measure-StudentAcousticWaveReference`) + separate classification layer
  - [Test-StudentAcousticObserver.ps1](file:///C:/Dev/Kokoroku-observer/student/Test-StudentAcousticObserver.ps1) — separated acoustic measurement tests (Part A, including `48 kHz` / `24 kHz` / `22.05 kHz` full-feature parity) and phonetic classification tests (Part B)
  - [HeartContextualN.psm1](file:///C:/Dev/Kokoroku-observer/student/HeartContextualN.psm1) — preserved negative-result pooled `N` module (**not admitted**)
  - [HeartTerminalRelease.psm1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/HeartTerminalRelease.psm1) — `SpeechPerformanceScore`-backed coupled terminal nasal release gesture & duration shrinkage helpers (**experimental, not admitted to release defaults**)
  - [Invoke-HeartDurationConfidence.ps1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/Invoke-HeartDurationConfidence.ps1) + [duration-confidence-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/duration-confidence-receipt.csv)
  - [Invoke-HeartNTrajectoryStudy.ps1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/Invoke-HeartNTrajectoryStudy.ps1) + [n-trajectory-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/n-trajectory-receipt.csv)
  - [Invoke-HeartTerminalReleasePipeline.ps1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/Invoke-HeartTerminalReleasePipeline.ps1) + [split-a-acquisition-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/split-a-acquisition-receipt.csv), [split-b-policy-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/split-b-policy-receipt.csv), [split-c-fresh-evaluation-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/split-c-fresh-evaluation-receipt.csv), [split-c-duration-tokens-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/split-c-duration-tokens-receipt.csv)

## 1. Observer Parity & Standalone Benchmark

- **Full-feature compiled-vs-reference parity** (`19` numeric features + `ZeroCrossings` + `PredictedClass`, tolerance `max(1e-4, 1e-4*|ref|)`): verified across `48 kHz` synthetic mix, `24 kHz` procedural `baseline.wav`, and `22.05 kHz` eSpeak `plain.wav`.
- **Standalone throughput** (`24 kHz`, `1024`-pt FFT + NAC, `50 × 1.675 s = 83.75 s`): `14.38 ms/utterance` warm (**`9,248.2 frames/s`**, **`116.47x` real-time** vs `0.78x` uncompiled).
- **Test separation**: Part A validates spectral/energy/periodicity/flux invariants on synthetic signals (`7000 Hz` sine validates `SpectralCentroidHz == 7000` and `BandSibilantRatio > 0.99`, never phonetic `/s/`); Part B validates speech classification on real/synthesized speech (`Need.` vs `Needs.`, `baseline.wav`).

## 2. Terminal Nasal Waveform Anatomy & `Operations-q8.bin` Bin Support

Inspecting the `7` `UtteranceFinal` nasal tokens in pinned `af_heart` teacher captures (`12–14` duration units = `300–350 ms`):
- **Voiced nasal articulation** (`Dbfs > -40`, `Periodicity >= 0.60`): `25.0–62.5 ms` (`F0` voiced for `50.0–112.5 ms`).
- **Acoustic decay** (`-40..-60 dBFS`): `37.5–62.5 ms`.
- **Silence allocation** (`Dbfs <= -60 dBFS`): `225.0–250.0 ms` (`~73%` of the token), with `F0 <= 0 Hz` (`-0.8..-9.9 Hz`) and `N` decaying from `+4.50..+5.03` down to `-8.7..-9.0`.
- **`Operations-q8.bin` bin support**: `N0` supports `11` bins (`-5..-0,0..4`) and `N1` supports `12` bins (`-5..-0,0..5`). The acquired trajectory traverses `[2, 1, -2, -3, -4]`, all verified present in `Operations-q8.bin`.

## 3. Strict 3-Way Split Results (Frozen Policies)

- **Split A (Acquisition, `8` utterances)**: `TargetDur = 13` units, `VoicedHoldFraction = 0.2293`, `NKnots = [4.5791, 1.5984, -3.0351, -4.5992, -5.4968, -7.0272, -8.2753, -8.5832]`. Represented via `SpeechPerformanceScore` (`[SpeechGestureKind]::Silence`).
- **Split B (Policy Selection, `6` disjoint utterances)**: Selected `NoTrigram_LR8` (`L/R den=8`, trigram disabled, `B den=10`; `RMSE = 1.9566` vs `Baseline_LR2_T5n3`).
- **Split C (Fresh Held-Out Evaluation, `10` unseen passages + separate `"We need more time."`)**:

| Group | Utterance | `1_Baseline` TailPeak / SibRatio | `2_LearnedDurOnly` | `3_LearnedReleaseOnly` | `4_CombinedLearned` | `5_TeacherOracle` |
|---|---|---:|---:|---:|---:|---:|
| TargetCase | `We need more time.` | `-29.18 dB` / `0.95` | `-31.48 dB` / `0.95` | **`-57.38 dB` / `0.00`** | **`-56.40 dB` / `0.00`** | `-79.66 dB` / `0.00` |
| UtteranceNasal | `I can see the moon.` | `-23.21 dB` / `0.00` | `-24.73 dB` / `0.00` | `-64.83 dB` / `0.00` | `-65.05 dB` / `0.00` | `-78.68 dB` / `0.00` |
| UtteranceNasal | `Bring the warm pan.` | `-28.11 dB` / `0.76` | `-29.24 dB` / `0.61` | **`-61.22 dB` / `0.00`** | **`-61.71 dB` / `0.00`** | `-78.84 dB` / `0.00` |
| UtteranceNasal | `She came home.` | `-25.81 dB` / `0.86` | `-26.35 dB` / `0.81` | **`-57.19 dB` / `0.00`** | **`-57.17 dB` / `0.00`** | `-80.84 dB` / `0.00` |
| UtteranceNasal | `They will win.` | `-23.34 dB` / `0.01` | `-24.65 dB` / `0.01` | `-63.32 dB` / `0.00` | `-62.86 dB` / `0.00` | `-79.08 dB` / `0.00` |
| PunctContrast | `Did he come home?` | `-24.33 dB` / `0.90` | `-22.19 dB` / `0.87` | **`-56.75 dB` / `0.00`** | **`-52.50 dB` / `0.00`** | `-77.74 dB` / `0.00` |
| PunctContrast | `Run home!` | `-22.92 dB` / `0.00` | `-22.92 dB` / `0.00` | `-49.69 dB` / `0.01` | `-49.69 dB` / `0.01` | `-81.65 dB` / `0.00` |
| ClauseContrast | `In the green room, wait.` | `-32.13 dB` / `0.89` | `-31.69 dB` / `0.79` | `-32.13 dB` / `0.89` | `-31.69 dB` / `0.79` | `-75.64 dB` / `0.00` |

- **Legitimate sibilants (`Please pass the keys.`, `The bus stops soon.`, `Four dark cars.`)**: Preserved across all conditions; `AllSibCount` improved from `2 -> 3` (`Please pass the keys.`) and `1 -> 2` (`The bus stops soon.`) under `2_LearnedDurOnly` and `4_CombinedLearned`, matching `5_TeacherOracle`.
- **Counterexample (`In the green room, wait.`)**: Ends in stop `/t/` (`room,` is `ClauseFinal`), so `TailPeak = -31.69 dBFS`, `TailMaxSibRatio = 0.79` remains unaddressed by a nasal-only release gesture.
- **Reconciliation (`C1` vs `B2` & `N`–`Field`)**: `C1_TeachDur_ProcF0N.wav` and `target_time-B2_CorrectedDur.wav` are byte-identical (`F33BD93866E3`, `TailPeak = -42.83 dBFS`, `TailSib = 0` under identical config). `C4a_TeachN_FrozenField` (`3B415B49089C`) is byte-identical to `C0_ProcBaseline`.
