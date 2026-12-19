# Heart preview for PSC Astra

The release candidate gives PSC a real regression case for moving from observations to a qualified operation. The test starts with text. The original phonemizer and Heart style table supply phones and style. Student computes duration, signed pitch and N, and the acoustic field. The existing generator consumes the field, style, pitch and deterministic draws. N contributes to the field.

## What was learned

The December 15 ProceduralLearning experiment at 9bf3428 used 48 lessons. It displaced phoneme columns by four ticks in each direction, added entry and exit views, and fitted successive residual means with shrinkage. The author chose the projections and their order. A later view explained what the earlier views left unexplained. The retained depth comparisons and the failed cases matter as much as the final vectors. See research/experiments/heart-field-20261215/DIRECT.md in that checkout.

The December 17 expanded Heart preview uses different tables. The acquisition run retained teacher observations and counted distinct utterances supporting each coordinate. Duration fits log frame counts. Motion fits two normalized channels and adds twice the within-utterance adjacent differences to the least-squares system. Differences stop at sentence boundaries. Both expanded fits reached the 500-iteration limit. The expansion used 144 training records and 40,420 ticks for these two heads. It reused the existing context and field fits. Preserve the private acquisition package, especially Fit.py, membership.csv, coordinate-witnesses.csv.gz, dependencies.csv and the capture hashes. The packaged DLL alone cannot reproduce the fitting process.

The current evidence supports numerical reproduction. It does not isolate which intervention cleared the audible static. Compare one change at a time with identical phones, style, clock where applicable, excitation seed and renderer. The audition sentences are spent for discovery. Reserve fresh material for quality decisions.

## What PSC could retain

1. Keep a typed link from each observation to its origin, coordinate system, clock, support and revision. A token position, a 40 Hz frame and an 80 Hz tick require explicit mappings.
2. Retain the projection as an executable operation. Examples include displacement with a declared boundary policy, within-record differences, and joining coordinates across observations. Preserve operand order and the actual sites traversed.
3. Keep the candidate relationship, competing explanations, independent checks and counterexamples attached to that operation. A missing center with fewer than three observations fails explicitly. A weak triple marks provisional backoff. Preserve both states.
4. Connect the retained source unit, STS contract, dependencies, realization and numerical witnesses. The current build opens the retained project and runtime, reads Contracts(), then passes the source path and class name again for compilation. The consumer loads the emitted type by name. This is the concrete opportunity to preserve identity across realization.

The same distinction appeared in the Bridge Commander Columns exercise. The metadata join isolated 46 address-anchored nonmatches for investigation. It established candidates only. A useful reusable operation is to join independently observed coordinates, retain unmatched and conflicting rows, and demand a separate witness before changing qualification. Keep game-specific evidence outside the speech distribution. [Columns acquisition record](https://drive.google.com/file/d/1GmVCp-rDc1LwDI7wiDt4CB3FEqMVi2gg/view?usp=drivesdk)

## Regression contract

PSC 8e0b03b on Windows x64, PowerShell 7.7. The tested StudentProsody.dll is 16,896 bytes, SHA-256 ED4F44E70690176A26F67B053BE1CD8C56ECAC3E8B28322467BBDBF68814EAC1. Its output name is part of the build identity. The four methods in Kokoroku.Student.ps1 read caller-owned arrays and allocate fresh outputs. They require valid table indices, ordinary managed arrays and no special alignment. The builder checks all four table hashes. The launcher verifies the complete DLL before loading it.

- Duration uses 23 ordered coordinates per token, FP64 factors and accumulation, exponential and ties-to-even rounding, clamped to 1–50 frames.
- Motion uses eight global rows plus 85 rows per token. Each block contains 23 triples of token, phase and quadratic phase weights, eleven lag rows, three duration rows and two boundary rows. FP32 weight pairs accumulate in FP64. Return all pitch ticks followed by all N ticks.
- Encode rounds factors to FP32 first. It accumulates 1,024 channels in FP64, then emits token-major FP32 context.
- Predict reuses one 2,576-value row and its normalized copy. Both backward and forward differences use neighbor minus current. Reversing the backward subtraction changed 76,475 of the first 82,944 field values. Each output channel uses 128 selected inputs in stored order. The FP32 output index is channel times ticks plus tick.

All six cases matched all five archived tensors byte-for-byte from text. Unsupported triple counts were 13/3, 19/9 and 31/22 for previous/expanded. All six were provisional. The expanded Windows WAVs had the same sample counts as the archived Direct seed-17 renders. Signal-to-error ratios were 110.76, 109.74 and 110.63 dB in audition order. Maximum absolute sample error was 1.781e-6. Playback converts a separate copy to PCM16.

## Preview checkpoint

Keep Kokoroku.ps1 and Kokoroku.dll together in a writable directory. Run ./Kokoroku.ps1 under Windows x64 PowerShell 7.7. Type a sentence, press Enter and use /exit to quit. The console writes mono FP32 WAVs to audio/ and plays PCM16. Use -Text and -NoPlayback for file output alone. A dedicated PowerShell process owns the loaded assemblies.

Heart.psd1 pins the source weights and frontend assets. The builder selects 303 generator tensors, 19,667,510 FP32 elements. Each tensor carries its Int32 rank and dimensions followed by unmodified binary data. The four learned tables, renderer, phonemizer, phonics statistics, vocabulary, style and Student kernels are separate binary resources. The console runs offline from the pair.

The preview uses the CPU Direct generator with AVX-512 support, four workers and seed 17. It tiles individual convolutions. The historical depth-first throughput measurement belongs to the Hexagon generator on SM8550. The combined procedural path still needs qualification on the Razr+. Preserve the existing CPU outputs while validating that integration.

The initial laptop trial and a clean-directory replay of the same five user-entered prompts produced five identical WAV hashes. Four warm utterances produced 5.2 seconds of audio in 4.114 seconds during the first trial and 8.224 seconds in the replay. Timings cover text through PCM and exclude playback. All five used provisional context backoff.

## Rebuild the qualified release

Run the checked-in operation from a clean checkout of the release branch. `percepts/Heart.psd1` is the release manifest. Its payload pins describe the acquired tables, frontend resources and generator checkpoint. Its release metadata pins the external archive, toolchain and expected outputs.

Keep these external inputs in a private location outside the checkout and its build directory.

- `Kokoroku-Device-Continuation.zip` is the original continuation handoff. Its nested archives contain the learned tables, pinned runtime binaries, frontend assets, audition witnesses and reference audio. The builder verifies the outer archive and runs the archive's existing hash-checking restore. Keep the original archive, including its license and provenance material.
- `kokoro-v1_0.pth` is the stock checkpoint at revision `f3ff3571791e39611d31c381e3a41a3af07b4987`. The packager extracts the pinned 303 generator tensors without transforming their FP32 coefficients.
- Retain the pinned Windows x64 PowerShell distribution and PSC script. The release build uses the retained STS API, then deterministically compiles Student under its qualified assembly basename. The historical binary tools below are for dependency reconstruction only.
- Keep the Android device receipts, resident generator, scale fixture and diagnostic APK for separate device work. Preserve the eight older corpus parts identified by the archive's `old-archive-sha256.csv` for refitting. They are outside this release build.

On the qualification machine the external inputs and toolchain are under `C:/Dev/Kokoroku-Heart-release-assets`. From this checkout, choose a fresh output directory.

```powershell
$assets = 'C:/Dev/Kokoroku-Heart-release-assets'
$out = Join-Path $assets ([guid]::NewGuid().ToString())
& "$assets/PowerShell-7.7/pwsh.exe" -NoProfile -File ./student/Build-HeartRelease.ps1 `
    -AssetDirectory $assets -Compiler "$assets/PSC.ps1" -OutputDirectory $out
```

The operation restores the archive in the output directory, compiles Student, builds the uncalibrated Windows pair and compressed Android frontend, verifies all four output identities, and runs the six-case, 30-tensor regression separately against both packages. The output root contains the SHA-256 receipt and both parity logs. Use a fresh AVX-512-capable Windows x64 PowerShell 7.7 process for the Windows preview.

```powershell
& "$assets/PowerShell-7.7/pwsh.exe" -NoProfile -File "$out/windows/Kokoroku.ps1" `
    -Text 'The blue kettle whistled twice before breakfast.' -NoPlayback
```

This release retains the qualified candidate's Student methods and frontend loader, console support for compressed resources, parity index selection and packager options. The strict output check covers the uncalibrated baseline. The unpublished device harness and transport edits, calibration experiment scripts and notes, and standalone table-recovery script remain on the original candidate worktree. This release builds the Android frontend resource assembly. Android host integration and PCM qualification remain separate.

## Provenance of the embedded binaries

**Phonemizer.** The indexed Heart handoff renamed the library output `Dev.MansfieldPlumbing.English.Driver.5DF96F16D24C38A0.dll` to `Phonemizer.dll`. Its original `driver-receipt.psd1` and exact generated `driver.ps1` were recovered from the matching cache. The generated source SHA-256 is `5DF96F16D24C38A03AFFE6E0DA9AD69062D51D6E930A3FFA044C97BBCF1261AE`. The receipt names PSLowering `1afabe056235a570da29e268824784557d4f6cdd`, 192 admitted corrections, an empty entry point and no morphology evidence. The builder is `phonemizer/Invoke-EnglishPhonemizer.ps1 -BuildDriver -LibraryOnly`. The saved driver includes the generated tables. Its upstream Moby reference DLL has SHA-256 `BD4A61B93E7729FB58186DF52B5DA84A96819701A3DFA29A3CAF93508E9E1640`. Keep the generated source, matching compiler module and its blob verification inventory, the reference DLL and its source, and the corpus and correction inputs together. The checked-in `tools/Get-PhonemizerInput.ps1` documents how the compiler blobs were acquired and verified. The Heart phonics statistics can be exported offline using `student/heart-checkpoint/indexed/verification/Export-PhonicsStatistics.ps1` with the exact driver.


To rebuild the pinned driver from the saved generated source, import the preserved PSLowering module and use the original assembly basename. The qualification run below reproduced the exact pinned SHA-256.

```powershell
$historical = Join-Path $assets 'phonemizer-provenance'
Import-Module "$historical/lowering/src/Dev.MansfieldPlumbing.PowerShell.Lowering.psd1"
$destination = New-Item -ItemType Directory (Join-Path $assets ([guid]::NewGuid().ToString()))
Export-LoweredAssembly -SourcePath "$historical/driver.ps1" -ClassName CoreDriver `
    -OutputPath "$destination/Dev.MansfieldPlumbing.English.Driver.5DF96F16D24C38A0.dll" -Deterministic
```

The provenance checks began with archived generated PowerShell. A new capture of the Zira observations, regeneration of the Moby/Zira source inputs from their upstream data, and a refit of the acoustic tables were outside this qualification. Preserve the original observations and revisions to reproduce those stages. Review redistribution terms for the full set of bundled dependencies before publishing.

**Renderer.** The original source is `Native-Prosody/prior/renderer/tools/Invoke-KokoroPrecomputedDecoder.ps1` in the continuation baseline, SHA-256 `8692B55C19937F898A2F5F77527A573B2851BC89FD82A65A45D9F0C43128DC3A`. Its compile path names PSC's historical `Export-LoweredAssembly.ps1` at `bb0f67a2bf16e54086c35ff96c0d8a5e523f0519`, SHA-256 `6900FC735D5F463ECFDB0241B326D959CF7A8B8A252B56B1A7734F20D3BD9BD6`. An offline rebuild of `Kokoro.OfflineRender.dll` from that archived source with `-ClassName OfflineConvolutionWorker -Deterministic` produced the exact manifest hash. The canonical root `Kokoroku.ps1` supplies the launcher declarations and bindings. The historical decoder imports those declarations for its development modes. Release packaging takes the prequalified renderer DLL from the verified archive.

See [Heart source ownership and toolchain review](HeartSourceOwnership.md) for the verified GA compatibility and the proposed consolidation gates.

## Pronunciation candidate

The Windows release reads the emitted phone sequence before looking up any Student coefficients. The accepted driver emits `bˈæs` in both “He played bass in the band” and “A bass swam past the boat.” The candidate resolves `bass` with the FACE vowel when an adjacent cue denotes the instrument. The rule runs after acronym recognition and before the early return for a resolved dictionary entry. The retained fish reading still supplies the default.

Use `Build-HeartPronunciationCandidate.ps1 -Provenance <phonemizer-provenance> -Destination <new-directory>` with the archived driver and the pinned compiler above. The candidate build preserves the generated reference tables and records the accepted source, patched source and candidate driver SHA-256 values in `identities.csv`. Pass the candidate DLL and its digest to `percepts/Build-HeartPercepts.ps1` as `-PronunciationCandidate` and `-PronunciationSHA256`, using the normal release inputs and a separate output directory. Run `Export-HeartConsole.ps1 -Directory <candidate-package>` to pin it in the Windows launcher.

`Test-HeartPronunciationCandidate.ps1 -Baseline <accepted-package> -Candidate <candidate-package> -Destination <new-evidence-directory>` checks driver resource isolation, exact emitted phones and the two accepted Windows Heart waveforms. It retains the same-sentence comparison, phone records and WAV hashes. The context rule covers an immediately adjacent `play` inflection or a following `guitar` or `clef`. Other senses and wider context require independent evidence.

On Windows under PowerShell 7.7.1, all six phone fixtures passed and `Phonemizer.dll` was the only changed embedded resource. The candidate reproduced both accepted Heart WAV hashes. The default build reproduced both accepted Windows files byte for byte. The production package still uses the pinned driver unless the candidate is explicitly supplied. [Phone sequences](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-candidate/verified/phones.csv) · [Resource comparison](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-candidate/verified/resources.csv) · [Wave hashes](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-candidate/verified/waves.csv) · [Default build identities](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-default-check/identities.csv)

“He played bass in the band.” [Accepted](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-candidate/verified/before.wav) · [Candidate](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-candidate/verified/after.wav)

All 30 reference tensor comparisons passed across the six existing Student fixtures. [Tensor regression](C:/Dev/Kokoroku-Heart-release-assets/heart-pronunciation-candidate/tensors.log)
