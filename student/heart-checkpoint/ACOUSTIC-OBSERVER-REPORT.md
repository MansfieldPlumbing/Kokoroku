# Heart Acoustic Observer & Causal Fidelity Investigation

- **Branch**: `antigravity/heart-acoustic-observer`
- **Base**: `origin/main` (`fa5aeb1a80d75ad2449b7762f743cd3345da6cff`)
- **Runtime**: PowerShell `7.7.0` / `.NET 11.0.100-preview.7.26381.103` (Windows x64)
- **Deliverables on branch**:
  - [StudentAcousticObserver.psm1](file:///C:/Dev/Kokoroku-observer/student/StudentAcousticObserver.psm1) — compiled `System.Linq.Expressions` 24 kHz+ frame measurement kernel + separate classification layer
  - [Test-StudentAcousticObserver.ps1](file:///C:/Dev/Kokoroku-observer/student/Test-StudentAcousticObserver.ps1) — separated acoustic measurement tests (Part A) and phonetic classification tests (Part B)
  - [HeartContextualN.psm1](file:///C:/Dev/Kokoroku-observer/student/HeartContextualN.psm1) — preserved negative-result contextual `N` module (**not admitted**)
  - [Invoke-HeartDurationConfidence.ps1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/Invoke-HeartDurationConfidence.ps1) + [duration-confidence-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/duration-confidence-receipt.csv)
  - [Invoke-HeartNTrajectoryStudy.ps1](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/Invoke-HeartNTrajectoryStudy.ps1) + [n-trajectory-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/n-trajectory-receipt.csv)
  - [causal-summary-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/causal-summary-receipt.csv) + [unseen-comparison-receipt.csv](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/unseen-comparison-receipt.csv)

## 1. Standalone Observer Benchmark & Parity

- **Numerical & classification parity** (compiled `New-StudentFrameBatchKernel` vs reference PowerShell loop on `baseline.wav`, `133` frames):
  - `maxDbfsDiff = 7.47e-06`, `maxCentDiff = 2.42e-04 Hz`, `classMismatches = 0`.
- **Standalone throughput** (`24 kHz`, `1024`-pt FFT + NAC, `50 x 1.675 s = 83.75 s` audio):
  - Cold: `149.03 ms`; Warm: `14.38 ms/utterance` (`9,248.2 frames/s`, **`116.47x` real-time**, exceeding the `20x` target).
- **Test separation**: Part A validates spectral/energy/periodicity/flux invariants on synthetic signals (a `7000 Hz` sine wave validates `SpectralCentroidHz == 7000` and `BandSibilantRatio > 0.99`, never phonetic `/s/`); Part B validates speech classification on real/synthesized speech waveforms (`Need.` vs `Needs.`, `baseline.wav`).

## 2. Reconciling `N`–`Field` Dependency & `C1` vs `B2`

- **`N`–`Field` causal dependency**: `Invoke-OfflineGenerator` does not accept `N`; `N` enters exclusively via `New-IndexedFieldKernel` (`Operations-q8.bin` `'N0'/'N1'` bin lookups).
  - `C4a_TeachN_FrozenField` (WAV SHA-256 `3B415B49089C49A2615F91D88300AA6F4311E90527C804B531C41BFA16F8EFBE`) is **byte-identical** to `C0_ProcBaseline`.
  - `C4b_TeachN_RegenField` (regenerating `Field` on `N_teach`, WAV SHA-256 `16F73F7F8C93...`) eliminates the `1.438–1.512 s` tail sibilant (`TailSib = 0`).
- **`C1` vs `B2` reconciliation**: `C1_TeachDur_ProcF0N.wav` and `target_time-B2_CorrectedDur.wav` are **byte-identical** (`F33BD93866E3`). The apparent discrepancy (`TailSib = 1` vs `0`) occurred because `C1` was measured before adding `SibilantMinRelativeDb = -18.0` and `SibilantBandRatioThreshold = 0.52`. Re-measured under identical config, both report `SpeechPeak = -21.57 dBFS`, `TailPeak = -42.83 dBFS`, `TailSib = 0`.

## 3. Oracle Substitution Results ("We need more time.")

| Condition | Seconds | Tail Sibilant (`>= T - 0.35 s`) | WaveHash (12) |
|---|---:|---|---|
| `C0_ProcBaseline` | 1.675 | **YES**: `1.438..1.512 (-33.1 dBFS, 6741 Hz)` | `3B415B49089C` |
| `C4a_TeachN_FrozenField` | 1.675 | **YES**: byte-identical to `C0` | `3B415B49089C` |
| `C1_TeachDur_ProcF0N` / `B2` | 1.750 | `TailPeak = -42.83 dBFS` (`0` under `-18 dB` gate) | `F33BD93866E3` |
| `C3_TeachF0_ProcDurN` | 1.675 | **YES**: `1.450..1.500 (-37.1 dBFS, 7817 Hz)` | `50BF9919635F` |
| `C4b_TeachN_RegenField` | 1.675 | **NONE** | `16F73F7F8C93` |
| `C2_TeachProsody_ProcF` | 1.750 | **NONE** | `5554328B8A9C` |
| `C5_TeachField_ProcF0N` | 1.750 | **NONE** | `B2238E8C80E3` |
| `C6_TeachFull_Gen` | 1.750 | **NONE** | `46B0561979C1` |

## 4. Duration Acquisition Confidence (Disjoint `af_heart` Captures, `249` Tokens)

| Policy | RmseUnits | MaeUnits | Outliers (`>=3`) | `Need_d` | `More_r` | `Time_m` |
|---|---:|---:|---:|---:|---:|---:|
| `Baseline_LR2_T5n3_B10` | 2.30 | 1.25 | 33 | 5 | 6 | 3 |
| `Stronger_LR8_T15n8_B10` | 2.23 | 1.22 | 26 | 3 | 4 | 3 |
| `Conservative_LR12_T20n10_B10` | 2.27 | 1.23 | 29 | 3 | 4 | 3 |
| `NoTrigram_LR8_B10` | **2.22** | **1.21** | **26** | 3 | 4 | 3 |
| `UnigramPlusB10` | 2.48 | 1.31 | 36 | 2 | 2 | 3 |
| `UnigramOnly` | 3.08 | 1.62 | 36 | 2 | 3 | 2 |

Low-count `L`/`R` (`den=2`) and trigram `T` (`minN=3, den=5`) overfit rare phrase-final examples (`TOɹ  n=3 -> 8.333`, `Lid n=4 -> 5.75`). Stronger shrinkage (`L/R den=8`, `T minN>=8` or disabled) improves held-out RMSE (`2.30 -> 2.22`) and cuts `>= 3`-unit outliers by `21%` (`33 -> 26`) with zero word-specific rules.

## 5. Nasal `N` Trajectory Study & Negative Acquisition Result

Separating nasal tokens (`m, n, ŋ`) across `10` teacher utterances (`33` nasal tokens):

| Context | Count | TeachDur | ProcDur | Teach `N` (Start -> End) | Proc `N` (Start -> End) | Teach `N < 0` Frac |
|---|---:|---:|---:|---|---|---:|
| `WordMedial` | 4 | 1.75 | 1.50 | `7.59 -> 7.02` | `6.91 -> 6.65` | 0.00 |
| `WordFinal` | 18 | 1.83 | 2.11 | `8.03 -> 6.60` | `7.08 -> 5.28` | 0.00 |
| `ClauseFinal` | 4 | 1.75 | 5.50 | `7.47 -> 5.14` | `6.47 -> 3.34` | 0.25 |
| `UtteranceFinal` | 7 | 13.00 | 6.00 | `4.68 -> -8.74` | `5.83 -> 1.77` | **1.00** |

**Why the pooled `HeartContextualN.psm1` acquisition failed (not admitted)**:
Pooling `WordFinal` (where teacher `N` stays `+6.60`) with `UtteranceFinal` (where `7/7 = 100%` of teacher nasals transition down through quantized bins `+2 > ... > -4`, `-8.74`) diluted the residual to `-1.758`. On `"We need more time."`, `B1_CorrectedN` failed to eliminate the tail sibilant (`-33.2 dBFS`, `7915 Hz`) and introduced 1 false sibilant on unseen `nasal_pan` (`AllSib: 0 -> 1`). A state-transition target conditioned specifically on **`UtteranceFinal` nasals** (bin transition to `< 0` / `-4`) is required rather than a pooled additive offset.

## 6. Held-Out Generalization

- **Held-out `af_heart` 8-utterance contrast set**: `Recall = 1.0` (`TP=3, FN=0`), `Precision = 0.429` (`FP=4` on aspirated stop releases, `/f/`, and teacher `af_heart` breathy tail on `More and more.`).
- **Unseen 8-sentence set** (`nasal_moon`, `nasal_pan`, `nasal_home`, `sib_cats`, `sib_keys`, `sib_bus`, `stop_breath`, `rhotic_cars`): Legitimate sibilants were preserved (`AllSib >= 1`) across `B0..B3` and `T_Teacher`.
- **Human LibriVox (`48 kHz`, 10 s slice)**: `799` frames, `SpeechPeak = -13.9 dBFS`, `87` events (`56 VowelNasal`, `5 FricativeSibilant`, `12 FricativeNonSibilant`, `14 StopRelease`).
