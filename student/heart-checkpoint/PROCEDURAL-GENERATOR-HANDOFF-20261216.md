# Kokoroku — procedural generator handoff (2026-12-16)

## Mission for Astra 6.3

Over December 15–16, the project substantially reduced frontend execution cost and demonstrated multiple ways of reconstructing speech without executing the full trained generator. The remaining problem is independent generation: obtain the required acoustic information from text, the existing procedural score/field, speaker conditioning and existing model knowledge, without first rendering teacher PCM. Develop a procedural system capable of doing that, preferably without new learned weights. Do not constrain the investigation to a particular replacement topology or repeat a replay experiment as if it solved this dependency.

## Banked frontend and native baseline

The indexed frontend is already on main in commit fa5aeb1a80d75ad2449b7762f743cd3345da6cff, under [indexed](indexed/README.md). The exact private archive is Kokoroku-Heart-Indexed-20261216.zip (SHA-256 4e9f8fb23a2fa0c5eb2b13f9ef7306ca419c9c9a7899d9b3288864d470af9caa). Restore assets from the existing private workspace; keep weights, generated banks, audio and compiled assemblies out of public Git.

- Warm Linux x64 text-to-FP32 field: 222.45 speech seconds / 229.5082 ms = **969.25x real time**, versus 188.44x compact reference. Later preloaded run: 222.45 s / 288.2155 ms = 771.82x, versus 116.42x reference. These are aggregate real-time factors, not a 969x speedup relative to the reference, and not full TTS.
- Warm direct text-to-packed activation: 222.45 s / 543.1782 ms = **409.53x**, versus 77.93x staged packing. No full FP32 field allocation on this path.
- 40/40 exact compact-reference tensor comparisons, including phones, durations, F0, N, field and style; 6,814,592 byte-identical activation bytes; 5/5 negative controls. Four acoustic banks total 3,433,695 bytes. Exported native phonics statistics avoid first-OOV retraining.
- Existing depth-first SM8550 generator: approximately 110x real time in later experiments; README's qualified November 19 candidate remains 106.93–107.02x, exact to integer reference. Do not multiply these factors or label them end-to-end.
- The Heart frontend milestone is a Heart-specific proof, not all-voice or full linguistic coverage qualification. Current resident DSP calibration, coefficient admission, true job layouts and mobile integration remain outstanding. Historical scales rejected 11/40 cases. Do not change dependent calibration piecemeal.

## Generator investigation

- Earlier reverse-state work recovered activation tiles and reconstructed PCM with very small waveform error; exact captured boundary replay is also established. This proved representation and tail execution, not an independent predictor of the recovered state. Inspect those experiments before making new claims.
- StageBridge / AllStageBridge: removing all 48 AdaIN sites, including the acoustic style injection, failed the listening gate (static, including acoustic-feedback variant). Removing normalization changes activation scales as well as style; the failure does not isolate either cause. The StageBridge research branch is research/heart-stagebridge-20261216.
- PhaseRaster: frozen actual 512-channel field, fixed style, controlled excitation. At 200 Hz, pitch and computational grids align every five cycles (600 PCM samples). Original excitation yielded 94.19084% relative PCM L2 difference between aligned positions in the middle half; exact repeating excitation yielded zero at PCM and every captured layer. This is a diagnostic, not a speech solution. Single-frame articulation interpolation was locally smooth but not a continuous-speech experiment. Interpolating raw spectral logits before the nonlinear iSTFT tail did not materially reduce midpoint PCM errors.
- A subsequent session reported a single-frame perturbation in an actual utterance with frozen normalization statistics: beyond 250 ms, live normalization produced 1.10% relative error, frozen statistics zero; beyond 500 ms, 1.23% versus zero. This tests locality with oracle statistics, not an economical way to produce those statistics. The original harness/receipts need recovery for independent qualification.
- ModemProbe: fixed EQ and fixed complex transfer failed to recover quality. All-mode held-out Heart/Bella/Fenrir SNR 0.72/1.38/0.11 dB; fixed complex 1.12/0.91/0.20 dB; oracle phase 4.51/4.98/2.32 dB. Oracle magnitude was insufficient too. No target-derived correction is an admissible deployment path.

## New acoustic resynthesis result

The most recent experiment bypassed the neural generator during resynthesis. Nine stock voice examples were analyzed at 24 kHz with 300-sample control hop, 900-sample analysis window and 1024-point FFT. The prototype fits harmonic amplitudes to the waveform using supplied predicted F0; generates continuous phase with a minimum-phase shift derived from a smoothed reference spectrum; and shapes seeded noise using measured residual magnitudes. Overlap-add realizes the output. It uses no AdaIN or Snake. There is no original residual waveform or measured harmonic phase in the fully procedural output, but there IS reference-derived amplitude, envelope and residual spectral information. The smooth spectrum is not a proven separation of glottal source and vocal tract.

Scott listened to the A/B/C samples on car Bluetooth and reported little audible difference, with possible slight static. This is encouraging informal listening evidence, not controlled all-voice quality parity. The exact control adds a residual defined by subtraction and is a sanity check, not a useful compression claim. The nine-voice experiment took about 3.3 s of offline analysis plus resynthesis on one CPU thread; no native synthesis benchmark yet.

The private oracle-audio.zip handback (SHA-256 df9794e30bd78a7bd18f01530387d6369ed54891367a4a86d016e4761dd5b186) contains source, metrics and comparison WAVs; preserve it outside public Git. The source is an offline Python diagnostic, not the intended runtime. Voice-Panel-20261215.zip contains the paired reference inputs/outputs. The acoustic readout pilot used 15 acquisition utterances from three voices and 15 evaluation utterances, with six unseen voices. On unseen voices, F0/N alone gave 6.45 dB energy RMSE and 12.45 dB active 16-band shape RMSE; field alone 4.99/9.35; field+F0/N+style 4.91/9.22. This establishes acoustic information in the field, not an adequate acoustic parameter predictor. Small training-speaker rank and additive style probes limit inference about style. Do not interpret predicted F0 as independently measured pitch.

## The blocker and objective

Both successful reconstruction approaches consume information derived from teacher-rendered speech. We have not demonstrated generating those instructions independently. The acoustic engine is a promising alternative realization, not a standalone TTS generator. The goal is to move any necessary acoustic planning upstream, preferably at the 80 Hz control clock, and give a cheap local native DSP engine a sufficient stream to realize speech. A sparse subframe event stream is a possible representation, not a requirement.

The existing trained model is a source of knowledge; its execution graph is not the specification. Investigate the relationships between procedural score, frontend field, style, pitch, excitation, intermediate observations, weights and acoustic behavior. Identify which requirements are already met, what information is missing, and the most economical way to supply it. Use actual evidence, not architectural analogy as proof. Preserve all voices, the existing working generator, and the qualified baseline. Avoid recreating 48 AdaIN/Snake operations under other names, prematurely training a replacement, or optimizing a replay path that still depends on stock PCM. If a learned readout is demonstrably necessary, bound its scope and explain why; do not assume one in advance.

Return a concrete independently generated audio result if feasible, with controls, held-out text/speakers, provenance, timing boundaries and unresolved limitations. The decisive test is fresh text to PCM without rendering or accessing that utterance's teacher waveform at inference. Compare against the established reference only for evaluation.

## Existing private evidence

Restore from ChatGPT-Workspace/columns and earlier research handbacks. The 2026-12-16 PhaseRaster/Modem handoff contains exact restoration instructions. The six trace parts must be concatenated in order before extraction.

| Archive | SHA-256 |
|---|---|
| Kokoroku-PhaseRaster-20261216.zip | 44306ae8a413fc6e9b45235ce6c3c08c1ac3874010a8c9dabc09b7e1f92aee41 |
| Kokoroku-PhaseRaster-Traces-20261216.zip | 3e00b453e44db1e73997d19a97ac3bdc3d83bd59e32f9d8d7ce4f918c096ae5f |
| Kokoroku-ModemProbe-20261216.zip | 82fd6a4523f8a8011e7b604aad0105ff39bbc28e0a0f3d9297bdf0914589f737 |
| Kokoroku-AllStageBridge-20261216.zip | 9fc15668f44c5522ee0e6c43250a212c5982313c7bc16a627a9749a36b066a5a |
| Heart-StageBridge-20261216.zip | 5949106e8ff8663a71703e2b3d95f1cdcbd830a48e57904e897d280159e4b745 |
| Voice-Panel-20261215.zip | bfc9459f875f4e25519053d2d549239d18ff1051126640d6f723bbb11bac988b |

Read AGENTS.md and existing checkpoint handoffs. PowerShell is the development environment; retain typed/native execution and existing transport. Work in a review branch and return evidence before changing default execution paths. No claim of new native throughput, all-voice qualification or training-free independent generation is made by this checkpoint.
