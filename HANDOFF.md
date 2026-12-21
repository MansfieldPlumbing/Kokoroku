# Start here: one entry point

`Kokoroku.psd1` says what Kokoroku is made of: every stage, every realization of it, every voice and resource, with source, producer, digest, status and what is still unqualified. `Kokoroku.ps1` is the one way in.

```powershell
$kokoroku = & ./Kokoroku.ps1 -Mode Api
$kokoroku.Parts()                                                     # what there is, and whether its resources are here
$speech = $kokoroku.Voices['Heart'].Speak('Major Read read the report.')
$speech.Words; $speech.Pronunciations; $speech.Timing; $speech.Pitch; $speech.Field; $speech.Audio; $speech.Provenance
$kokoroku.Explain($speech, 'read')                                    # why a word sounds as it does
$kokoroku.With('Preferred'); $kokoroku.With(@{ Field = 'Balanced' })  # a composition by name, or one stage changed
$kokoroku.Compare('Field', 'Split', 'Balanced', 'Yes, I think so.')   # two realizations with everything else alike
$kokoroku.Save($speech, 'out.wav'); $kokoroku.Replay($speech.Provenance)
./Kokoroku.ps1 -Mode Qualify                                          # every check, then what is still open
```

Resources are read from `Kokoroku-Heart-release-assets` beside the checkout, or from `-Assets` or `KOKOROKU_ASSETS`. Dot-sourcing `Kokoroku.ps1` still gives the library, as the kernel builds, the launcher export and the older tests expect.

`Shipping` is the default and is unchanged. `Baseline` is the earlier `-Voice Baseline`. `Preferred` joins the parts the ear has preferred and is a candidate. Both of the first two match the old launcher byte for byte on the pinned sentences in `References`.

On another PC, `./Restore-KokorokuAssets.ps1` puts back every resource that is packed, every voice pack and everything the phone needs, from the parts under `assets/`. Then build the pair as below. [Speaking on the phone from a fresh clone](student/HeartOnDevice.md#speak-on-the-phone-from-a-fresh-clone).

# One script and one assembly

```powershell
./Build-Kokoroku.ps1 -OutputDirectory ./build/Kokoroku                 # Kokoroku.ps1 and Kokoroku.dll, nothing else needed
./Build-Kokoroku.ps1 -OutputDirectory ./build/Kokoroku -Include DecoderFidelity   # with something Kokoroku.psd1 does not mark Pack
./Test-Kokoroku.ps1 -Package ./build/Kokoroku                          # every check, against the packed pair
```

`Kokoroku.ps1` uses the checkout when `Kokoroku.psd1` is beside it, and otherwise the manifest and resources inside `Kokoroku.dll`. The assembly holds the released package byte for byte, the parts marked `Pack`, and the manifest: 135,659,520 bytes against 125,840,384 for the baseline package. Two builds are the same bytes. Voice packs are separate: put `am_michael.pt` beside the pair and it is a voice. The 127 MB reference decoder and the two decoder sizes the ear did not choose are not packed. This is the Windows pair. Android still has its own package.

# The original Kokoro, a stage at a time

`$kokoroku.With('Stock')` speaks with the original model's timing, pitch and decoder, whole, in PowerShell. Each can also be swapped in alone, such as `With(@{ Timing = 'Stock' })`, and then works from whatever the other stages made. Given the same sounds as PyTorch, its timing is the same, its pitch and energy agree to 129 and 131 dB, and its field to 118 dB, on one sentence. Pronunciation is the released reader, not the original's. These are references. They are slow, need a checkout and the 327 MB of original weights under `stock-kokoro` in the assets, and are never packed.

Shipping is still the default. Nothing packed is promoted by being packed.

# Where this came from

Pull request 4 merged branch `consolidation`, which starts at tag `consolidation-start-20261220`, into `main`. Eight older histories that were never merged are tags under `archive/`. The manifest's `Elsewhere` says what they are. The merged launcher had two parameters named `Voice`. The voice pack is now `-VoicePack`, and it works with the timing candidates too.

Not done yet: the Hexagon generator is described but cannot be chosen from the entry point. The packed front end does run with it on the phone, through `student/Invoke-HeartUtterance.ps1 -Composition`: a chapter at 97 times real time with Baseline and 92 with Preferred. See `student/HeartOnDevice.md`. Known gaps from that text: dashes, brackets and the "zh" in "pleasure" fail with `FAIL_INSUFFICIENT_DATA`. `Export-HeartConsole.ps1` still makes the old launcher. `student/` is still where the checks and data live. The first 1.7 second sentence takes 5 to 10 seconds on Windows, and the same sentence again about 2.5. What the first one spends its extra time on has not been measured.

The phone's loud, distorted sound came from a fixed table of levels inside the Hexagon generator. `-LevelsPath student/heart-levels.f32` works them out for each sentence. Scott heard it and it sounds like the PC generator, so it is now that script's default. See [the measurements](student/HeartOnDevice.md#why-the-phone-was-loud-and-distorted-2026-12-20).

For PSC: it cannot compile standalone functions, so most of the pronunciation layers run interpreted. It cannot ask for full optimization on first use. It does not convert `System.Half`. It cannot put resources into an assembly, so `Build-Kokoroku.ps1` writes the metadata itself.

# Heart decoder reductions

The [decoder reduction receipt](student/HeartDecoderReduction.md) compares the recovered decoder, shipping Student, and an allocation-reduced exact replay. It records which substitutions survive on reserved short and long inputs and the cost of the smallest tested composition that clears the field fidelity gate.

# Heart acoustic-field recovery

The [field investigation](student/HeartFieldInvestigation.md) records fresh fixed-clock probes, a PSC-compiled compact correction, recovered stock decoder execution with Student controls, and matched listening. The shipping FP32 path remains the baseline.

# Heart intermediate substitution

The [substitution receipt](student/HeartSubstitution.md) links four matched listening playlists and the fixed-clock, curve, excitation and acoustic-field comparisons. The accepted renderer and Windows Student remain the references.

# Unattended speaker acquisition

The [launch procedure and qualification receipts](student/UnattendedSpeakerAcquisition.md) cover deterministic objectives, independent CPU workers, storage and memory limits, pause, cancellation, and restart during capture or publication. The verified speaker evidence schema and shipping identities carry forward.

# Matched speaker acquisition

The [speaker observation contract and pilot receipt](student/SpeakerObservations.md) describe the separate stock acquisition for six matched inputs across Heart, Michael and Bella. The corpus contains natural clocks, fixed Heart clocks and isolated style-half interventions. The runner resumes from sealed references and reads the same lossless tensor format as the stock execution evidence.

# Windows Kokoro v1.0 voice packs

The generated Windows launcher supports external acoustic style through `-Voice` and the interactive `/voice` command. The [voice-pack receipt](student/HeartVoicePacks.md) records stock dependencies, measured speaker invariants, listening evidence and acquisition boundaries. The default uses the established Heart path.

# Current handoff — 2026-11-19, tools down

Resume at local main ed913f1. GitHub main was last verified at ac510b0. The three local commits are 4328e37 (direct calls), 776623d (HVX shift-accumulate), and ed913f1 (exact spectral CORDIC absolute value). The user requested local commits only after the push was denied. This handoff is intentionally untracked.

The latest exact candidate, section-cordic-abs, measured 107.132 and 106.787 ms (109.91× and 110.27× DSP realtime) around a 107.837 ms shift-accumulate control. One of the two medians cleared 110×. Both candidate trials matched the complete reference PCM on all 26 invocations. All five second-seed invocations matched their separate reference. For 11.775 seconds of valid audio, 120× requires 98.125 ms, another 8.66–9.01 ms. These timings cover 24 kHz PCM. The proposed fourth phase has no learned weights and would emit native 48 kHz Opus with procedural air. It has no qualified throughput measurement.

Use pwsh and C:/dev/pwsh/scripts/adb.ps1 exclusively for phone access. The experiment is a patch chain rather than the default emitter. Use tools/experiments/generator-throughput-20261119/New-ExperimentCheckout.ps1 with -Variant section-cordic-abs and a new destination, then Export-ExperimentGenerator.ps1. Expected library SHA-256 is A2F62789957701CDBF08C07A69EAD98A378277D7F1C6EEB591D00F63C282757F. Existing binary is build/rt80-1795102334443/shift-abs120. Its matching experimental source directory is shift-cordic120-src. Use the tracked variant name for a fresh reproduction.

[Comparison](build/rt80-1795102334443/confirm-shift-abs120-174049/summary.txt) · [Second seed](build/rt80-1795102334443/shift-abs120-seed2/phone.log) · [Tracked report and reproduction instructions](docs/results/generator-depth-first-throughput-sm8550-20261119.md)

The spectral gain came from replacing sign-mask XOR and subtraction on the shifted y operand with non-saturating vector absolute value. Enabling general word-subtraction packetization separately changed the reference hash to ED816B96…; its timing is invalid for this contract. The earlier 3+7 / 11 HMX ownership split slowed the workload. On resumption, use shift-abs120 as the control and profile the current candidate by stage before attributing the remaining gap to HMX. Keep all publication fences and the final waveform check when exploring tile ownership or dispatch fusion.

---

## Heart pronunciation and timing candidates — 2026-12-19

Two independent choices at the launcher, `-Pronunciation Readings` and `-Timing Context`. Shipping is still the default for both and rebuilds to its pins. Pronunciation improves on every set measured, with named regressions. Timing no longer regresses on short openings and quotations on average, but does not qualify as the default. Scott has listened and calls the voice good but not yet Heart. 237 ordinary words are corrected from two agreeing dictionaries; their plurals and other endings are not. [Pronunciation](student/HeartPronunciationCandidate.md). [Timing](student/HeartTimingCandidate.md).

---

## Stock Kokoro in PowerShell — 2026-12-19

The whole stock model runs from text to sound in `tools/Invoke-KokoroPrecomputedDecoder.ps1 -Mode Speech`, despite the file's name. It had stopped compiling its own kernels because the pinned compiler could not resolve three delegate type names; that is fixed, with identical PCM to the kept renderer. From another worktree, name the checkout that holds the model:

```powershell
pwsh -NoProfile -File tools/Invoke-KokoroPrecomputedDecoder.ps1 -Mode Speech -InputRepository C:/Dev/Kokoroku -Text 'Any sentence.'
```

Against PyTorch on six sentences the durations are the same, and F0, N and the generator's input agree to 118 dB or better. The finished sound agrees to 40 dB on two sentences with the same noise. The generator's 40 dB has not been traced. It takes 1.4 to 2.2 times as long as the speech lasts, after a first run of about 9 s. It now uses the newest phonemizer build, which resolves words the old one refused. A sentence holding "Kokoro" and "PowerShell" took that build 37 s, against about 1 s for ordinary words. `-Mode Gate` does not run: its captures (`build/score-capture-20261014`) are missing.

---

## Heart baseline voice — 2026-12-19

`-Voice Baseline` joins the readings, the Context timing, a steadied pitch and a field step that does each product as often as its inputs change. Shipping is still the default. By ear it still flutters, and the same controls through the original decoder do not. The field step itself is the largest remaining difference from stock Heart. [Baseline](student/HeartBaseline.md).

---

## Historical SM8550 generator handoff — 2026-11-19

## Where to resume

Local main is at 1ebca4f. The measured workload is the whole Kokoro generator with computed harmonic source, stock seeded noise, and PCM output. It produces 282,600 samples at 24 kHz, or 11.775 seconds of audio. DSP real-time factor is 11,775 divided by warm median DSP milliseconds. Host invocation time is measured separately. The targets of 110×, 116×, and 120× require 107.05, 101.51, and 98.13 ms respectively.

## Latest verified change

The source noise convolutions add a scaled convolution result to an initially zero residual. Commit 1ebca4f writes the scaled result directly, preserving Q15 rounding, saturation and output bias. It removes the zero fill and the subsequent residual read and add. The prior release is e7eb9db. Earlier milestones are 4697cc3 (90×) and 19e3fbd (81×).

| Trial | Warm median DSP ms | DSP real-time factor | Host median ms |
|---|---:|---:|---:|
| Candidate A | 115.404 | 102.03× | 158.304 |
| Prior release | 116.039 | 101.47× | 149.737 |
| Candidate B | 114.534 | 102.81× | 147.521 |

Each trial used one cold and twelve warm invocations. Both candidate trials matched reference PCM. Five additional runs matched the second seed. The host medians varied in both directions.

## Reproduce and inspect

Use pwsh on the Windows host and C:/dev/pwsh/scripts/adb.ps1 for every phone operation. The archive contains the checkout, Git history and local build directory. From the repository root, the existing qualified binaries and fixtures can be retested with:

```powershell
$d = (Resolve-Path build/rt80-1795102334443).Path
& "$d/Confirm90.ps1" -Candidate zero-source -Control release100-qualified
```

The harness uses SM8550, 56,521 frames, four-tile batches, four HVX threads, 120-tile spans, one weight plane, resident source channels 128 and 256, asynchronous weights, host coefficients, and vector packets. It checks the emitted library hash and the hash of the full PCM. See [comparison](build/rt80-1795102334443/confirm-zero-source-121348/summary.txt), [second seed](build/rt80-1795102334443/zero-source-seed2/phone.log), and [emission settings](build/rt80-1795102334443/Span90.ps1).

## Open experiment

The release alternates sections within a span and saves section state to DDR between visits. Two experiments reordered the work to keep a section in VTCM across the utterance. Both produced the same incorrect PCM hash beginning 720D5468. One ran each section in a single pass. The other retained the original section segment boundaries. Both are unqualified. The experimental source directory currently holds the segmented variant. Start diagnosis by comparing the first differing tensor with the release at the noise convolution, source residual section, front and main section handoffs. Check DDR lifetimes, offsets and emitted step counts before attributing the error to hardware. [Single-pass receipt](build/rt80-1795102334443/utterance-section/phone.log) and [segmented receipt](build/rt80-1795102334443/utterance-section-segments/phone.log).

A four-pair HMX burst straddled the control across two trials. An exact 64 KiB Snake lookup matched PCM but took 120.81 ms versus 116.10 ms for the polynomial. Keep the three-pair and polynomial paths as controls. HMX operand dependencies can be reconstructed from VTCM addresses, while internal fetch timing and systolic behavior remain unverified. A procedural fourth output phase and native Opus remain separate, unmeasured output contracts. [HMX trials](build/rt80-1795102334443/confirm-hmx4-116-115952/summary.txt) and [lookup receipt](build/rt80-1795102334443/lookup116/phone.log).

## Passage memory — 2026-12-20, branch word-parts

`Open-StudentPassage` lets an earlier sentence decide a later bass, bow or lead at any distance, and only where the later sentence does not settle it. Nothing calls it yet, so default speech is unchanged. Evidence and limits are in [student/WordParts.md](student/WordParts.md); run `student/Test-Passage.ps1 -Package Kokoroku.dll`.

`Open-StudentNames` does the same for a name whose sound the story states, and composes under `Open-StudentPassage`. Run `student/Test-Names.ps1`.

Branch object-dictionary: `Open-StudentOccurrences` gives each word as an object with its types, person, sounds and evidence. Run `student/Test-Occurrences.ps1`.

Branch object-dictionary: `Open-StudentNumbers` gives each number its role and reading. Run `student/Test-Numbers.ps1`.

---

## Small decoder, and words from their parts — 2026-12-19

Two options on two local branches, neither used by the shipping or baseline voice and neither judged by ear yet.

- Branch `small-decoder`: `-Decoder` makes the field with a narrow copy of the original decoder, 2.3 ms at best for a second of speech at 50% off the original's field, 5.7 ms at 22%. See [student/SmallDecoder.md](student/SmallDecoder.md).
- Branch `word-parts`: a word the dictionary lacks is built from known parts instead of guessed from its spelling. See student/WordParts.md there.

Both come from `heart-baseline` and touch different parts of Kokoroku.ps1, except the compile script's list of classes.
- 2026-12-20: README now has the full build-and-run steps and a phone table. SM8635 (4 MiB VTCM) is not supported yet: the generator needs 7.6 MiB, and it must stay the same depth-first generator (AGENTS.md).
- 2026-12-20: The phone makes each passage's generator coefficients itself (StudentGeneratorStyle, compiled by PSC; Open-KokorokuGeneratorStyle). Same PCM bytes as PC-prepared on 'Yes, of course.' and Alice chapter 1. -PreparedOnPc keeps the old path. The kernel DLL is not yet in assets/ parts.
