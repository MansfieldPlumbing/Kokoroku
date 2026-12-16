# Kokoroku: acoustic observer and fidelity investigation

Base repository: `MansfieldPlumbing/Kokoroku`, original native reference `1ce6c463173a244ea56598cde9d8c7ff77d0ea45`. Read `AGENTS.md`. PowerShell is the SDK; use typed observations and existing compiler/kernels. The objective is to diagnose the audible defects in procedural Heart and establish an independent speech observation faculty that can later supply recognition and acquisition evidence. Do not optimize or replace the generator in this assignment.

## Restore the actual experiments

Download the three ZIPs from the existing private Drive workspace `ChatGPT-Workspace/columns` and extract into distinct directories. Verify ZIP SHA-256 and each inner SHA256SUMS (paths are relative to extracted root). Do not commit generated resources, compiled assemblies, teacher weights, audio corpora, or the private archives to public GitHub. The source snapshot under `student/heart-checkpoint` is intentionally experimental; the full ZIPs retain the exact runtime/test assets. Use PowerShell 7.7 / .NET 11.

| Archive | SHA-256 |
|---|---|
| Kokoroku-Heart-Indexed-20261216.zip | 4e9f8fb23a2fa0c5eb2b13f9ef7306ca419c9c9a7899d9b3288864d470af9caa |
| Kokoroku-Heart-SpeechPilot-20261216.zip | bd29ab75d459f5c38b2e487f004e495fa4d918c4c8866a05f253ba5f964092f9 |
| Kokoroku-Heart-Bridge-20261216.zip | 15349b16af87d2cea6cd49cf877dbdab50acc5ad4533d464675fcf12d171bb4d |

```powershell
# Set these to extracted roots containing README.md and faculty/.
$indexed = 'C:/dev/heart/indexed'
$pilot = 'C:/dev/heart/pilot'
$bridge = 'C:/dev/heart/bridge'
Push-Location $indexed
pwsh -NoProfile -File ./verification/Test-HotPath.ps1
pwsh -NoProfile -File ./verification/Test-DirectCroutons.ps1
Pop-Location
& "$pilot/verification/Test-SpeechPilot.ps1" -IndexedRoot $indexed -BridgeRoot $bridge -Destination "$pilot/replay"
& "$pilot/verification/Measure-MatchedPitch.ps1" -Destination "$pilot/replay"
```
Use a fresh PowerShell process for independent loader tests. Verify exact reference hashes before modification. Timing need not reproduce on Windows. Replay can overwrite CSVs; work on extracted copies. CPU render requires the Bridge resources. The pilot fixtures are eSpeak synthetic, not human recordings.

## Existing architecture and constraints

- Inspect `student/StudentWaveEvidence.psm1`, `student/Invoke-StudentWaveEvidence.ps1`, `student/StudentTeacherObservation.psm1` (including `Measure-StudentTeacherWave`), `student/SpeechPerformanceScore.psm1`, `student/StudentSourceInventory.psm1`, `student/Invoke-Student.ps1` / `Import-StudentKernels`, and `student/Invoke-StudentLibriWaveEvidence.ps1` first. There is already RMS/pitch and source-provenance infrastructure. The existing 8 kHz observation path loses the very high-frequency evidence we need: retain native-rate PCM or at least a suitable 24 kHz analysis path. Do not introduce a competing Student bank, score, clock or transport.
- `HeartScoreInput`: text optional; phones, positive token durations (25 ms units, including stress marks/spaces/boundary tokens), F0/N at 80 Hz, 128 acoustic style floats. `D=2*sum(Durations)`, output PCM extent 300D at 24 kHz. Field is 512*D channel-major floats. `N` is learned conditioning, not RMS. Signed F0 is intentional. The fast field and direct packed paths are byte-equivalent to the compact oracle. `New-HeartPhoneticScore` bypasses text phonemization.
- `HeartSpeech.ps1` includes PCM WAV reader, normalized autocorrelation pitch estimator, typed spans and timing/pitch transfer, not automatic recognition. Use the existing score and pitch faculty rather than replacing it. Keep pitch estimates and uncertainty separate from intended F0.
- Host results: 40/40 tensor parity, 6,814,592 exact packed bytes, 5 rejection controls; warm aggregate 969x field / 409.5x packed on Linux x64. Previously qualified ~110x DSP is not this frontend end-to-end. Historical calibration rejected 11/40. No current device admission, no PSC admission. Preserve these gates; do not silently clip or change calibration.

## Assignment: investigate, then implement a bounded observer

1. Establish the phonetic contract. For “We need more time.” the current sequence is `wi nˈid mˈOɹ tˈIm .`; there is no explicit final S. Compare against the actual pinned stock teacher tokenizer/phonemizer and inventory; do not assume `I` is wrong until verified. Capture teacher and procedural versions of the same utterance, with original style/seed and tensor receipts. Scott heard prolonged “need”, pauses/elongated “more”, and an apparent final S. An exploratory 25 ms analysis near 1.45–1.475 s in procedural baseline showed centroid 7.45–8.12 kHz and ~98–99% energy above 4 kHz; this is a hypothesis, not a confirmed phone. Verify absolute amplitude vs local speech/noise floor, window convention, token clock and actual waveform extent before declaring an audible consonant. Low-energy spectral ratios can mislead; do not treat token labels as ground truth waveform alignment.
2. Extend existing waveform evidence with independent, typed time-local observations: native-rate RMS/dB, periodicity, multiband energy ratios, spectral centroid/spread/shape, spectral flatness, transient/onset evidence; consider formants/nasality only where justified. A 20–25 ms window / 5–12.5 ms hop is a starting point; document FFT/window, sample-rate handling, units, confidence and timestamps. Preserve absolute level and avoid normalizing silence into frication. Start with discriminating silence, vowels/nasals, fricatives (S, Z, SH, F), stop releases. Do not claim deterministic signatures or full ASR. Keep feature extraction blind to intended phones. Use PowerShell typed numeric kernels, existing compiled kernel conventions, no Python/C# runtime, no cloud APIs. Offline independent fixture generation or external reference scoring may be used if disclosed.
3. Calibrate on controlled contrasts (time/times, need/needs, more, minimal pairs and non-sibilant negatives) with independent teacher and human evidence when available and legally usable. Use multiple speakers/utterances, held-out split by speaker/text; no leakage, no scoring against the intended labels as input. Report confusion matrix, precision/recall, false alarms in silence/nasal/stop tails, confidence/reject behavior and onset tolerance. Test on generated Heart only after fixing thresholds or training on independent data. A simple likelihood/rule or small typed classifier is fine; choose based on measured results. Don't build Whisper yet.
4. Perform causal substitutions using paired teacher captures: phonemes first, then duration, F0, N, field. Align to compatible clocks, retain style and noise draws, document remapping and controls. When changing duration, do not blindly splice incompatible fields. Compare teacher full conditioning and procedural baseline before blaming any one component; examine end-of-word transitions and local field residuals. Include level-matched WAVs, score/field hashes, observation traces and independent listening prompts. Determine whether the apparent S survives corrected phones, teacher prosody, teacher field, or only occurs in one configuration. Do not train the observer on the same clip used to assess the defect.
5. Return concrete evidence, code and the smallest justified acquisition proposal. If the defect is attributable to phonemization, fix that rather than grow the bank. If acoustic interactions are implicated, propose targeted contextual residual acquisition with held-out improvement, not indiscriminate bank growth. Preserve original baseline and direct-pack parity; if intentional acoustic changes break parity, create explicit new model version/oracle and retain old path. Keep the 100x sustained target in view, but fidelity is the purpose of this assignment.

## Deliverables / handback

- A review branch from current main (e.g. `antigravity/heart-acoustic-observer`); no direct push to main, no changes to release defaults. Cite exact base, diff and test commands. No new dependencies without explanation.
- Typed observer source and focused regression tests; actual feature and detection receipts; clear threshold/holdout provenance. A short failure-analysis report with measured evidence and counterexamples.
- An aligned A/B WAV comparison and concise listening order; keep audio and learned assets local/private, share a compact private handback ZIP if needed.
- Explicit unresolved work and failed tests. Do not mistake synthetic packing, host throughput or pitch correlation for native device readiness or recognition accuracy.

Architecture review: the observer is an evidence producer, not the controller or the generator. Preserve separation between intended score, measured waveform and inferred phonetic identity. The objective is to let Student discover discrepancies, and eventually supply a score from arbitrary speech without making transcription mandatory.
