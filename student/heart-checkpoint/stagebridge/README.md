# Experimental 256-channel stage bridge (2026-12-16)

Status: host-only experimental candidate; NOT admitted to the default generator. Original renderer, qualified DSP implementation and main are unchanged.

Full exact checkpoint (including original source, acquisition captures, coefficients, manifests, audio, controls and benchmark receipts): [Heart-StageBridge-20261216.zip](https://drive.google.com/file/d/1h4kqJ02iGvGRR4v7XMZcpfU4qxx0GQc8/view). SHA-256: 5949106e8ff8663a71703e2b3d95f1cdcbd830a48e57904e897d280159e4b745. All internal manifest entries verified before publication. Generated weights, tensors and WAV files are not committed to Git.

Dependencies:
- [Heart Bridge](https://drive.google.com/file/d/1Lzajr45cpjwk1C4C922nt1bDy2WQHG_9/view), SHA-256 15349b16af87d2cea6cd49cf877dbdab50acc5ad4533d464675fcf12d171bb4d.
- [Heart Indexed](https://drive.google.com/file/d/1Bu4rsu6OEnq1fbecXGenT5qieqCt7_HH/view), SHA-256 4e9f8fb23a2fa0c5eb2b13f9ef7306ca419c9c9a7899d9b3288864d470af9caa.
- PowerShell 7.7 / .NET 11, existing compiled CPU worker. NumPy/SciPy only for offline coefficient acquisition and measurement, not inference.
- Original Invoke-KokoroGeneratorOnly.ps1 SHA-256 f11c2fda2d958bbc214bcced421c22e689ce94a86b432064f51bdfd2126edeb4.

Extract the full checkpoint and use its README.md for exact reproduction. The two source files here preserve its execution and acquisition mechanisms. Run on extracted copies with explicit -BridgeRoot, -IndexedRoot and -Out. Original renderer is not overwritten; the launcher makes a sibling experimental copy. Capture cases 0–4 fit, 5 selects regularization, 8–10 independently evaluate. Case 6 was interrupted and excluded; 7 and 11 not run. Seed 1, identical excitation within each comparison.

Results:
- Selection relative L2: bypass .84424, k1 .47155, k5 .37611.
- Three waveform evaluation sentences: mean spectral magnitude cosine .83995 bypass, .89228 k1, .91841 k5. k5 maximum RMS drift .238 dB; waveform SNR only 1.89–2.41 dB. Not perceptual equivalence.
- Original control and unmodified renderer WAV hashes identical.
- Stage 0 main residual section: 18 convolutions, 18 AdaIN, 18 Snake replaced by one 256x256 five-tap convolution. 8,257,536 -> 327,680 MAC/frame (25.2x reduction within the section); remaining 30 AdaIN sites intact.
- FP32 replacement coefficients 1,311,744 bytes. Warm section profile 548.64 -> 68.59 ms; total render medians 2900.40 -> 2765.47 ms, highly variable shared Linux host. No claim of equivalent DSP speed or admission.
- Owner listening: original procedural articulation impaired; bypass adds static, k1 less static, k5 substantially restores original. No blind listening qualification.

Next: preserve all-voice compatibility; do not substitute a constant speaker identity. Test shared replacement across held-out speakers, separate source branches and stage 1, and acoustic feedback rather than indefinitely matching internal fields. Do not claim voice-independent behavior based on Heart alone. CPU depth-first SIMD scheduling, AVX/VNNI recovery and other hardware optimization deferred until this investigation is qualified.
