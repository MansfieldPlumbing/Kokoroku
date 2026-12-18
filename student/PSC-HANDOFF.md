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

## Rebuild and qualify

The two-file preview is portable. Rebuilding it requires the verified private continuation baseline, PSC 8e0b03b, and the original local checkpoint. Preserve the original acquisition archive and fitting evidence separately. Choose fresh output directories.

~~~powershell
$d = 'build/astra-continuation'
$model = 'build/inputs/kokoro/f3ff3571791e39611d31c381e3a41a3af07b4987/kokoro-v1_0.pth'
./student/Build-StudentAcousticField.ps1 -Compiler C:/Dev/PSC/PSC.ps1 -RuntimeDirectory "$d/sts-8e0b03b" -OutputPath "$d/StudentProsody.dll"
./student/percepts/Build-HeartPercepts.ps1 -Baseline "$d/baseline" -CheckpointPath $model -StudentAssembly "$d/StudentProsody.dll" -OutputDirectory build/preview
./student/Export-HeartConsole.ps1 -Directory build/preview
./student/Test-StudentAcousticField.ps1 -PackagePath build/preview/Kokoroku.dll -Baseline "$d/baseline"
./build/preview/Kokoroku.ps1
~~~
