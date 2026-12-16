# Heart Speech Pilot — 2026-12-16

Experimental observed-prosody adapter; no recognition model or generator changes. Requires the existing `Kokoroku-Heart-Indexed-20261216.zip` and `Kokoroku-Heart-Bridge-20261216.zip` checkpoints (extract separately), PowerShell 7.7/.NET 11. Tested on Linux x86-64. The add-on is not a standalone distribution.

## Run

```powershell
./verification/Test-SpeechPilot.ps1 -IndexedRoot /path/to/indexed -BridgeRoot /path/to/bridge -Destination /path/to/new/output
./verification/Measure-MatchedPitch.ps1 -Destination /path/to/new/output
```

The original CPU renderer retains its pinned weights and seed 17; the indexed frontend retains its pinned Q8 banks. The seven rendered WAVs reproduced exactly on the second run. Direct packing compares the existing field materialization/quantization route with the indexed packed route using synthetic scales and layout, not an admitted DSP job.

## Contract

Dot-source `faculty/HeartSpeech.ps1` after the existing `Open-FastHeartFrontend.ps1` and `Open-FastHeartPacked.ps1`. `New-HeartPhoneticScore` accepts unpadded Kokoro phonetic symbols and constructs a `HeartScoreInput` without invoking the phonemizer. `HeartWave.Read` accepts mono PCM16 or float32 RIFF WAV. `Measure-HeartPitch` measures PCM on the 80 Hz frame clock using a windowed normalized autocorrelation kernel authored as PowerShell expression trees. `Convert-HeartObservedScore` accepts the original score, pitch observations and ordered `HeartSpeechSpan[]` (indices into ^phones$, exclusive end; source times in seconds). Timing transfer allocates 25 ms token units from observed word spans with a positive-duration constraint and retains the learned within-word allocation. Timing changes resample the original per-token F0 and N; pitch transfer scales observed F0 relative to the source and target voiced medians, preserves target unvoiced frames and retains N. Pitch is bounded to an experimental 90–320 Hz range. Original style stays exact. `Convert-HeartScoreToField` invokes the existing indexed field kernel; the resulting score can also go through `Convert-FastHeartPackedInput`.

## Evidence and limits

- Two eSpeak synthetic source deliveries of “We need more time.” with event timestamps, one with altered SSML prosody. `verification/make-fixture.py` uses libespeak solely to generate the checked-in offline fixtures; it is not needed for replay or runtime. Source word-to-Kokoro-token mapping is explicit and manually admitted, not a recognition or forced alignment system. No human-speech generalization claim.
- 5/5 pitch controls; baseline field hash exact; direct-phone score identical to text-derived score; no-op score exact; style preserved, pitch-only leaves N and durations exact; invalid alignment rejected. 7/7 finite rendered PCM files and 1,086,464 matching packed bytes. All 7 WAV hashes verified identical on replay.
- Correlation results in `verification/output/matched-pitch.csv` compare identical voiced frame subsets for each matched pair; source and generated PCM pitch are measured with the same estimator. This is a contour-control measurement, not a perceptual, transcription, or speaker identity metric. Median target-vs-output frequency error across matched voiced frames: 3.15–4.15 Hz. Word spans include inter-word space where appropriate; source speech and output padding differ. N remains learned; no RMS substitution. Native calibrated scales, on-device execution, PSC admission, microphone streaming, automatic recognition, broad acoustic coverage, and listening evaluation remain unverified.
- `verification/output/spans.csv` and `ticks.csv` are diagnostics. `render.csv` contains original host paths; use the included WAV filenames on replay. The comparison WAV is baseline, plain source, plain transfer, emphasis source, emphasis transfer, separated by 0.6s silence.

No canonical repository changes. Fixture-generation and diagnostic archive tools are not runtime dependencies.
