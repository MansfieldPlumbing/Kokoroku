# Heart Acoustic Observer & Causal Fidelity Investigation

- **Branch**: `antigravity/heart-acoustic-observer`
- **Base**: `origin/main` (`fa5aeb1a80d75ad2449b7762f743cd3345da6cff`)
- **Runtime**: PowerShell `7.7.0` / `.NET 11.0.100-preview.7.26381.103` (Windows x64)
- **Deliverables on branch**:
  - [StudentAcousticObserver.psm1](file:///C:/Dev/Kokoroku-observer/student/StudentAcousticObserver.psm1)
  - [HeartContextualN.psm1](file:///C:/Dev/Kokoroku-observer/student/HeartContextualN.psm1)
  - [Test-StudentAcousticObserver.ps1](file:///C:/Dev/Kokoroku-observer/student/Test-StudentAcousticObserver.ps1)
  - [ACOUSTIC-OBSERVER-REPORT.md](file:///C:/Dev/Kokoroku-observer/student/heart-checkpoint/ACOUSTIC-OBSERVER-REPORT.md)

## 1. Baseline & Archive Verification

All three archives matched their pinned SHA-256 hashes and passed inner `SHA256SUMS` verification (`0` failures across `50 + 24 + 105 = 179` files):
- `Kokoroku-Heart-Indexed-20261216.zip`: `4e9f8fb23a2fa0c5eb2b13f9ef7306ca419c9c9a7899d9b3288864d470af9caa`
- `Kokoroku-Heart-SpeechPilot-20261216.zip`: `bd29ab75d459f5c38b2e487f004e495fa4d918c4c8866a05f253ba5f964092f9`
- `Kokoroku-Heart-Bridge-20261216.zip`: `15349b16af87d2cea6cd49cf877dbdab50acc5ad4533d464675fcf12d171bb4d`

All four baseline verification gates passed before any edits (`Test-HotPath.ps1` 40/40, `Test-DirectCroutons.ps1` 40/40 + 5/5 negative controls / `6814592` bytes, `Test-SpeechPilot.ps1` 7/7 WAVs, `Measure-MatchedPitch.ps1` `3.15–4.15 Hz` median error).

## 2. Phonetic Contract & Duration Overestimation Root Cause

- **Phonemization**: Both the pinned teacher phonemizer (`D7B06FD5...`) and Heart's `Phonemizer.dll` emit `wi nˈid mˈOɹ tˈIm .` (`I` = `/aɪ/`, `vocab['I'] = 25`; no final `/s/` or `/z/`).
- **Duration overestimation in `HeartScore.bin`** (traced directly through `Prosody.ps1` / `FastScore.ps1`):
  - `'d'` in `"need"` (`dur=5` vs teacher `2`): unigram `'d'` (`n=233`, `2.442`) is pulled up by low-count left/trigram contexts **`Lid`** (`n=4, rawD=5.75, delta=+1.985`) and **`Tid `** (`n=4, rawD=5.75`), plus `Rd ` (`n=118, rawD=3.093, delta=+0.576`), yielding `4.685 -> 5`.
  - `'ɹ'` in `"more"` (`dur=6` vs teacher `2`): unigram `'ɹ'` (`n=473`, `2.619`) is pulled up by **`LOɹ`** (`n=7, rawD=5.571, delta=+2.066`), `Rɹ ` (`n=151, rawD=3.695, delta=+0.956`), and **`TOɹ `** (`n=3, rawD=8.333, w=0.375`), yielding `6.162 -> 6`.
  - `'m'` in `"time."` (`dur=3` vs teacher `12`): unigram `'m'` (`n=175`, `2.177`), `LIm` (`n=8, rawD=1.375`), `TIm ` (`n=7, rawD=1.286`), `Bm/2` (`n=8, rawRes=+2.59, delta=+1.151`) -> `2.775 -> 3`.

## 3. Reconciling `N` and `Field` Causal Dependency

- `Invoke-OfflineGenerator` takes `($field, $style, $f0, $uniform, $harmonic, $extra)` — **`N` is not an input to the generator**.
- `N` enters exclusively through `New-IndexedFieldKernel` (`FastOperations.ps1` lines 73–74), which quantizes `N[t]` into signed bins (`round(N[t]/2)`) and adds the corresponding `'N0'/'N1'` 512-channel operations from `Operations-q8.bin` into `Field[:, t]`.
- **Verification**:
  - `C4a_TeachN_FrozenField` (substituting `N_teach` while freezing `Field_proc`) produces WAV SHA-256 `3B415B49089C49A2615F91D88300AA6F4311E90527C804B531C41BFA16F8EFBE` — **byte-identical** to `C0_ProcBaseline`.
  - `C4b_TeachN_RegenField` (substituting `N_teach` and regenerating `Field` via `heartFieldKernel`) changes the `'N0'/'N1'` bin lookups at `'m'` (`+3,+2` -> `+1,0,-1,-2`) and **eliminates** the `1.438–1.512 s` (`-33.1 dBFS, 6741 Hz`) tail sibilant (`TailSibCount = 0`).

| Condition | Seconds | Tail Sibilant (`>= T - 0.35 s`) | FieldHash (12) | WaveHash (12) |
|---|---:|---|---|---|
| `C0_ProcBaseline` | 1.675 | **YES**: `1.438..1.512 (-33.1 dBFS, 6741 Hz)` | `8EC839D88EBD` | `3B415B49089C` |
| `C4a_TeachN_FrozenField` | 1.675 | **YES**: identical to `C0_ProcBaseline` | `8EC839D88EBD` | `3B415B49089C` |
| `C1_TeachDur_ProcF0N` | 1.750 | **YES**: `1.462..1.525 (-42.8 dBFS, 6337 Hz)` | `8963E71A039C` | `F33BD93866E3` |
| `C3_TeachF0_ProcDurN` | 1.675 | **YES**: `1.450..1.500 (-37.1 dBFS, 7817 Hz)` | `A44F9AD2EC9C` | `50BF9919635F` |
| `C4b_TeachN_RegenField` | 1.675 | **NONE** | `AC8649B42066` | `16F73F7F8C93` |
| `C2_TeachProsody_ProcF` | 1.750 | **NONE** | `2B85DEF5662D` | `5554328B8A9C` |
| `C5_TeachField_ProcF0N` | 1.750 | **NONE** | `9EE49B8F1BB2` | `B2238E8C80E3` |
| `C6_TeachFull_Gen` | 1.750 | **NONE** | `9EE49B8F1BB2` | `46B0561979C1` |

## 4. Teacher-Acquired Contextual `N` Correction (Falsifiable Result)

From a **disjoint 12-utterance `af_heart` teacher corpus** (`n=12 Nasal|PrePause`, `n=10 Rhotic|PrePause`, `n=12 Stop|PrePause`), mean `(N_teach - N_proc)` at 8 normalized token knots:
- `Nasal|PrePause` (`n=12`): `+0.708, +0.406, -1.268, -1.676, -1.694, -1.876, -2.199, -2.344`
- `Rhotic|PrePause` (`n=10`): `+1.624, +2.016, +1.115, +0.181, -0.018, -0.025, +0.170, +0.193`
- `Stop|PrePause` (`n=12`): `+2.496, +2.766, +1.518, +0.106, -0.261, -0.404, -0.513, -0.654`

Applying the shrunk (`n/(n+4) = 0.75`) `Nasal|PrePause` + `Stop|PrePause` residual in [HeartContextualN.psm1](file:///C:/Dev/Kokoroku-observer/student/HeartContextualN.psm1) across `"We need more time."` and 8 unseen sentences (`B0_Baseline`, `B1_CorrectedN`, `B2_CorrectedDur`, `B3_Combined`, `T_Teacher`):
- **Falsification on `B1_CorrectedN`**: On `"We need more time."`, `B1_CorrectedN` **did not eliminate** the spurious tail sibilant (`tailPeak = -29.2 dBFS`, `1.450..1.500 (-33.2 dBFS, 7915 Hz)` vs `B0_Baseline -33.1 dBFS, 7125 Hz`), because `N_proc` on `'m'` starts at `+5.75..+3.06` and `-1.758` still leaves `N > 0` (bin `+1`), whereas teacher `N` drops to `-8.78` (bin `-4`). On unseen `nasal_pan` (`"Bring the warm pan."`), `B1_CorrectedN` introduced 1 false sibilant (`AllSib: 0 -> 1`).
- **Duration correction (`B2_CorrectedDur`)**: Reduced `target_time` tail energy by `13.6 dB` (`tailPeak = -42.8 dBFS`, `TailSib = 0`), while preserving legitimate sibilants on `sib_cats`, `sib_keys`, `sib_bus`, `rhotic_cars` (`AllSib >= 1`).

## 5. Observer Evaluation & Standalone Benchmark

- **Held-out contrast evaluation** (8 `af_heart` utterances, frozen thresholds): `Recall = 1.0` (`TP=3, FN=0`), `Precision = 0.429` (`FP=4, TN=1`), with documented false positives on aspirated voiceless stop releases (`hold_time`, `hold_stops`), one frame of `/f/` (`hold_nonsib`), and teacher `af_heart`'s own breathy tail (`hold_nasals`).
- **Human LibriVox (`48 kHz`, 10 s slice)**: `799` frames, `SpeechPeak = -13.9 dBFS`, `87` events (`56 VowelNasal`, `5 FricativeSibilant`, `12 FricativeNonSibilant`, `14 StopRelease`).
- **Standalone observer benchmark** (`24 kHz`, `1024`-pt FFT + NAC, `10 x 1.675 s = 16.75 s`):
  - Cold: `2659.68 ms` (`133` frames); Warm: `2144.84 ms/utterance` (`62 frames/s`, `0.78x` real-time).
  - Bottleneck: outer per-sample windowing and spectrum-feature loops remain in PowerShell rather than compiled expression trees.

## 6. Unresolved Work

1. **Per-frame expression compilation** of the windowing/spectrum-feature loop in `StudentAcousticObserver.psm1` to exceed `> 20x` real-time.
2. **Phrase-final vs word-final `N` separation** (a single pooled `Nasal|PrePause` mean `-1.76` is too weak for utterance-final `'m'` where teacher `N` reaches `-8.78` and too strong for mid-phrase `'n'` in `nasal_pan`).
3. **Duration shrinkage** on low-count `L`/`T` keys (`n <= 7`) in `HeartScore.bin`.
4. **Google Drive upload**: No `rclone` or Drive sync client/plugin is configured on this host; private handback archive `Kokoroku-Heart-AcousticObserver-Handback-20261216.zip` is packaged locally with `SHA256SUMS`.
