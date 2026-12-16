# Heart Acoustic Observer & Causal Fidelity Investigation

- **Branch**: `antigravity/heart-acoustic-observer`
- **Base**: `origin/main` (`fa5aeb1a80d75ad2449b7762f743cd3345da6cff`)
- **Runtime**: PowerShell `7.7.0` / `.NET 11.0.100-preview.7.26381.103` (Windows x64)
- **New files**:
  - `student/StudentAcousticObserver.psm1`
  - `student/Test-StudentAcousticObserver.ps1`
  - `student/heart-checkpoint/ACOUSTIC-OBSERVER-REPORT.md`

## 1. Baseline & Archive Verification

All three archives in `C:\Users\Scott\Downloads\` matched their pinned SHA-256 hashes and passed inner `SHA256SUMS` verification (`0` failures across `50 + 24 + 105 = 179` files):
- `Kokoroku-Heart-Indexed-20261216.zip`: `4e9f8fb23a2fa0c5eb2b13f9ef7306ca419c9c9a7899d9b3288864d470af9caa`
- `Kokoroku-Heart-SpeechPilot-20261216.zip`: `bd29ab75d459f5c38b2e487f004e495fa4d918c4c8866a05f253ba5f964092f9`
- `Kokoroku-Heart-Bridge-20261216.zip`: `15349b16af87d2cea6cd49cf877dbdab50acc5ad4533d464675fcf12d171bb4d`

All four baseline verification gates passed before any edits:
- `Test-HotPath.ps1`: 40/40 parity, `Loaded=True; Trained=False; exact phones`, Indexed `581.53x` vs Reference `27.73x`.
- `Test-DirectCroutons.ps1`: `PASS 40/40, 5/5 negative controls; 6814592 identical activation bytes`.
- `Test-SpeechPilot.ps1`: `PASS` across all 7 rendered WAVs (`baseline.wav` hash `3B415B49089C49A2615F91D88300AA6F4311E90527C804B531C41BFA16F8EFBE`).
- `Measure-MatchedPitch.ps1`: `TransferMedianAbsHzError` `3.15–4.15 Hz`, `TransferCorrelation` `0.74–0.88`.

## 2. Phonetic Contract & Defect Verification ("We need more time.")

- **Phonemizer contract**: Both the pinned teacher phonemizer (`D7B06FD5...`) and Heart's `Phonemizer.dll` emit the identical 21-token sequence (with `^`/`$` pads): `wi nˈid mˈOɹ tˈIm .`. There is no final `/s/` or `/z/`, and `I` is Kokoro's standard `/aɪ/` token (`vocab['I'] = 25`).
- **Duration & prosody comparison** (pinned teacher `af_heart`, seed `17`, `PcmSHA256: 9A4CA095EA1244D5CD1AC0A4FFA72C6AECAF98F4570E238A84EF2D11288F9323` vs procedural Heart `baseline.wav`):
  - Teacher durations (`140` ticks = `1.750 s`): `15,2,2,2,1,2,2,2,1,1,1,1,2,2,3,6,4,12,6,2,1`
  - Procedural durations (`134` ticks = `1.675 s`): `14,2,2,2,1,3,3,5,2,1,3,2,6,2,1,5,3,3,4,2,1`
  - Procedural Heart elongates `"need"` (`nˈid`: `12` units / `300 ms` vs teacher `7` units / `175 ms`, with `'d'` = `5` units / `125 ms`) and `"more"` (`mˈOɹ`: `12` units / `300 ms` vs teacher `5` units / `125 ms`, with `'ɹ'` = `6` units / `150 ms` decaying into a `-65..-72 dBFS` gap before `'t'`).
  - On final `'m'` in `"time"`: Teacher `'m'` (`1.225–1.525 s`) drops `F0` to unvoiced (`-9.9..-0.3`) and `N` smoothly from `+4.85` to `-8.78`, decaying smoothly to `-92.6 dBFS` with **no** sibilant burst. Procedural `'m'` (`1.425–1.500 s`) keeps `F0 = 155.5..122.1 Hz` and `N = +5.75..+3.06`, then drops abruptly on `' '` (`F0 = 36..32 Hz`, `N = -5.31..-6.13`), producing an audible `-33.1 dBFS` (`peak = 0.0740`) high-frequency burst at `1.438–1.512 s` (`mean centroid = 6741 Hz`, `sibilant ratio = 0.786`).

## 3. Typed 24 kHz Acoustic Observer (`StudentAcousticObserver.psm1`)

- **Design**: Pure PowerShell 7.7 module with compiled `System.Linq.Expressions` radix-2 FFT (`New-StudentRadix2FftKernel`) and normalized autocorrelation (`New-StudentNacKernel`) kernels. Rejects sample rates `< 16000 Hz` (retains native `24 kHz` / `48 kHz` high-frequency evidence; auto-scales FFT size `>= winSamples`).
- **Window/Hop**: `25 ms` Hann window (`600` samples @ `24 kHz`, `1024`-point FFT, `23.4375 Hz/bin`) and `12.5 ms` hop (`300` samples @ `24 kHz`, aligned to the `80 Hz` generator clock).
- **Features**: Blind to intended phones. Computes `Rms`, `Dbfs`, `Peak`, `CrestFactor`, `ZeroCrossings`, `ZcrHz`, `DiffRatio`, `EstimatedF0Hz`, `Periodicity`, `BandLowRatio` (`0–1 kHz`), `BandMidRatio` (`1–4 kHz`), `BandHighRatio` (`4–12 kHz`), `BandSibilantRatio` (`5–10.5 kHz`), `BandMidHighRatio` (`2–4.5 kHz`), `SpectralCentroidHz`, `SpectralSpreadHz`, `SpectralFlatness`, `LogEnergyFluxDb`, `HighBandFluxDb`.
- **Level discipline**: Absolute silence floor (`-56 dBFS`) combined with utterance-relative floor (`SpeechPeakDbfs - 36 dB`) prevents low-level noise (`-75..-179 dBFS`) from being normalized into frication.

### Calibration & Held-Out Evaluation

- **Calibration split**: 5 `am_michael` teacher utterances (`cal_sibilants`, `cal_nonsib`, `cal_stops`, `cal_nasals`, `cal_need_more_time`). Adjusted `StopRelease` check to precede `FricativeSibilant` and tightened `SibilantHighBandThreshold = 0.50`, `SibilantCentroidMinHz = 4500 Hz`.
- **Held-out split** (frozen thresholds, 8 `af_heart` teacher utterances, excluding `"We need more time."`):
  - Utterance-level sibilant detection: `TP = 3` (`Times.`, `Needs.`, `See the ship.`), `FN = 0` (`Recall = 1.0`), `TN = 1` (`Need.`), `FP = 4` (`Time.`, `Fee for four.`, `Keep it up.`, `More and more.`, `Precision = 0.429`).
  - **Counterexamples / failure modes**:
    1. Aspirated voiceless stops (`/t/` in `Time.`, `/k/, /p/` in `Keep it up.`) have `25–50 ms` high-frequency aspiration (`5250–6919 Hz`) after the initial `StopRelease` frame.
    2. Labiodental `/f/` in `Fee for four.` (`af_heart`) has centroid `6844–8799 Hz` at `-33..-39 dBFS`, overlapping weak sibilants.
    3. Teacher `af_heart` itself exhibits a `-33.9 dBFS`, `5881 Hz` breathy tail on `More and more.` (`1.038–1.113 s`).
  - **Human LibriVox (`48 kHz`, 10 s slice of `alices_adventures_01_carroll_64kb.wav`)**: `799` frames, `SpeechPeak = -13.9 dBFS`, `87` events (`56 VowelNasal`, `5 FricativeSibilant`, `12 FricativeNonSibilant`, `14 StopRelease`).

## 4. Causal Substitutions on "We need more time."

All 7 conditions rendered with pinned `Kokoro.OfflineRender.dll`, `HeartStyle.bin` (`Phones.Length = 19`), and `Seed = 17` on clock-consistent inputs:

| Condition | Seconds | Tail Sibilant (`>= T - 0.35 s`) | FieldHash (12) | WaveHash (12) |
|---|---:|---|---|---|
| `C0_ProcBaseline` | 1.675 | **YES**: `1.438..1.512 (-33.1 dBFS, 6741 Hz)` | `8EC839D88EBD` | `3B415B49089C` |
| `C1_TeachDur_ProcF0N` | 1.750 | **YES**: `1.462..1.525 (-42.8 dBFS, 6337 Hz)` | `8963E71A039C` | `F33BD93866E3` |
| `C3_TeachF0_ProcDurN` | 1.675 | **YES**: `1.450..1.500 (-37.1 dBFS, 7817 Hz)` | `A44F9AD2EC9C` | `50BF9919635F` |
| `C4_TeachN_ProcDurF0` | 1.675 | **NONE** | `AC8649B42066` | `16F73F7F8C93` |
| `C2_TeachProsody_ProcF` | 1.750 | **NONE** | `2B85DEF5662D` | `5554328B8A9C` |
| `C5_TeachField_ProcF0N` | 1.750 | **NONE** | `9EE49B8F1BB2` | `B2238E8C80E3` |
| `C6_TeachFull_Gen` | 1.750 | **NONE** | `9EE49B8F1BB2` | `46B0561979C1` |

**Conclusion**:
1. Prolonged `"need"` and elongated `"more"` are caused by **procedural duration prediction**.
2. The spurious final `"S"` at `1.438–1.512 s` is **not** a phonemization error; it is caused by the **interaction of procedural `N` (staying positive `+5.75..+3.06` through `'m'` and dropping abruptly at `' '`) with the procedural Q8 Field**. Replacing *only* `N` (`C4`) or *only* `Field` (`C5`) eliminates the artifact (`NONE`), whereas replacing only durations (`C1`) or only `F0` (`C3`) does not.

## 5. Smallest Justified Acquisition Proposal

Do **not** modify phonemization or grow the articulation bank indiscriminately. Instead:
1. Acquire a **targeted contextual `N`-decay residual** for utterance-final / pre-pause sonorants & nasals (specifically `m`, `n`, `ŋ`, `ɹ`, `d` before `' '` / `'.'`) so `N` decays smoothly below `0` prior to the space/silence boundary rather than holding `+3..+6` into the boundary.
2. Pair with a **held-out acoustic-observer gate** (`TailSibCount == 0` on non-sibilant-final utterances) and retain the original Q8/packed parity path under an explicit versioned bank/score if `N` or field residuals are updated.

## 6. Listening Order (Level-Matched A/B WAVs, `-22 dBFS`)

Local private reel: `build/causal-we-need-more-time/ab/comparison-ab-reel.wav` (`16.23 s`, `0.6 s` gaps):
1. `C0_ProcBaseline-matched.wav` (baseline with prolonged need/more + spurious final S)
2. `C1_TeachDur_ProcF0N-matched.wav` (natural timing, faint tail S remains)
3. `C3_TeachF0_ProcDurN-matched.wav` (teacher pitch only, tail S remains)
4. `C4_TeachN_ProcDurF0-matched.wav` (teacher `N` only — tail S disappears)
5. `C2_TeachProsody_ProcF-matched.wav` (teacher prosody + procedural Q8 field — clean)
6. `C5_TeachField_ProcF0N-matched.wav` (teacher field + procedural F0/N — clean)
7. `C6_TeachFull_Gen-matched.wav` (full teacher conditioning — reference)

## 7. Unresolved Work

- Separating aspirated voiceless stop releases (`/t/`, `/k/`, `/p/`) and weak non-sibilant `/f/` from true sibilants (`/s/`, `/z/`, `/ʃ/`) in `StudentAcousticObserver` without relying on phone labels.
- PSC (`c:\dev\psc`) compilation admission of `StudentAcousticObserver.psm1` and native SM8550 device qualification remain out of scope for this investigation.
