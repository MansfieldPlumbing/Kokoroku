# Front end: evidence for whoever takes it on

This is evidence, not a design. The representation of the utterance is to be designed first, and the kernel is its executable form. Keep the findings. The code written around them is not automatically worth keeping. `AGENTS.md` names the current way to do each job.

## Two questions

**My biggest mistake.** I chased the warmed-up number. On 2026-12-23 the phone showed the front end at 111x on its first run and 186x once warm, and my own notes said the slow start was the reading rules running as PowerShell script. I still ranked the work by what cost the most once warm. So the decoder's loops, breaths, accents and commas were compiled first, and pronunciation, the biggest piece of script, was left for last. The first run still loses about 1.6 s with the generator waiting for text, most of the gap between 131x and 200x. When the first run became the goal, my first answer was a longer warm-up, which hides the problem.

**The fatal flaw, for execution and speed.** The front end has no representation of the utterance. It passes along a string of text and a string of sounds. Each rule splits the words again, works out where it is, and patches the string the last rule left. The script glue exists because of that. On the PC the compiled reader takes about 150 ms for the whole chapter, and the layers that correct it afterwards about 3,000 ms. Compiling those layers would make the same design faster and no better. Once warm, though, glue is not the main cost: 82% of the work is the neural decoder that imitates stock Kokoro's acoustics.

## Where things are

| Place | What | State |
|---|---|---|
| `main` at `5a4d7de` | Faster front end (merge `1ecd537`); "lied", "old" and "belied" said right | Full tests pass on the PC. The phone has run `1ecd537`, not `5a4d7de` |
| `front-end-speed` | Voice levels worked out once (`8a105c3`); probe hashes every pass (`e7a9b93`); turns, contexts, commas and rests compiled (`381ca7d`); shared tables and longer idle warm-up (`9f910f7`) | Full tests pass on the PC on `9f910f7`: 33 passed, 0 failed, 5 not run for want of optional files. Chapter hash unchanged. **Not run on the phone. Not merged** |

The longer idle warm-up in `9f910f7` is a stopgap that hides the glue. Do not merge it. The shared tables are in the same commit (`Use-KokorokuTable`), so take them apart first. Measuring scripts are on the branch in `tools/experiments/front-end-speed-20261224`; their paths are those of the PC they ran on.

## What it costs

Phone: SM8550, 10 minute chapter, 86 passages, 3 workers, front end alone, code of `1ecd537`. Worker milliseconds, summed over the chapter:

| Part | First pass | Fourth pass |
|---|---|---|
| Field: text step and small decoder | 5666 | 5019 |
| Pronunciation | 1792 | 526 |
| Timing | 411 | 191 |
| Levels | 277 | 111 |
| Pitch | 343 | 209 |
| Opening | 162 | 33 |
| Pack | 69 | 54 |
| Speed | 191x | 271x |

- Another phone run of the same code gave 266x settled. Heat moves results by 10% or more, so always run the old build beside the new one.
- Text to sound on `1ecd537`: 190x settled, first pass 138x. A newer generator, measured by its own thread, gave 200x and 131x; the DSP waited 1579 ms for text in that first pass.
- A short line, front end alone, warm, 3 threads: 22 ms, of which pronunciation 4 to 7 and field 13 to 15. A long passage, 15.7 s of speech: 77 ms.
- Opening on the phone: about 5.9 s for the first sentence, then about 2.7 s for three workers together.

**Why the first pass is slow.** Measured on the PC only; the phone has not confirmed it. PowerShell interprets a script and compiles it after some 32 runs, so that lands in the middle of the first pass. Compile time during that pass: glue scripts 8 to 12 s in 107 to 125 pieces, on threads beside the workers; PowerShell and .NET recompiled at a higher level about 4 s; our own compiled classes about 0.3 s. So precompiling our assemblies would save little. The dearest named piece is `Invoke-KokorokuStages`, 1.8 to 2.5 s. About 25 unnamed blocks, 6 s together, were not told apart.

Pronunciation by layer, PC, one thread, whole chapter, settled: Readings 1000 ms, SoundLaws 650, Occurrences 510, WordParts 440, Phrases 340, Numbers 150, Names 150, Marks 110. The compiled reader under them: 150.

## The budget at 300x

- One second of speech gets 3.3 ms of wall time, or 10 ms of worker time on three workers.
- An average passage, 6.9 s of speech, gets 69 ms of worker time. The decoder takes 58 of it today. Everything else takes 13. So 300x means finding 2 to 3 ms a passage, and **more expression has to fit in what is left, or replace part of the decoder.**
- If everything except the decoder, levels and packing cost nothing, the front end would settle near 320x (worked out, not measured).
- Cores: three workers. Four to six threads on one line were no faster than three. The generator's feeding thread needs a core too.
- Memory: the big tables take about 25 to 35 MB for each worker when not shared. Collections cost about 130 ms a pass, settled.

## What is fixed between sentences

- The stage order, once a composition is chosen, and every table below.
- Symbol ids (`Vocab`). At most 510 symbols and 942 field ticks in a passage.
- Time: a duration unit is 25 ms, a field tick 12.5 ms or 300 samples at 24 kHz. A sound is heard about 5 ticks before its place.
- Buffers follow from the symbol count n: 23n rows, 23n duration rows, 8 + 85n motion rows, 23n values. The field is 512 channels by ticks. Steady voice levels are 110,592 bytes per voice.

Really the sentence's own: words and their readings, contexts, durations, pitch, energy, and what is remembered of the talk so far.

## Tables worth keeping

All under `student/`, named with digests in `Kokoroku.psd1`. They hold evidence and do not depend on the script around them.

- Words: `word-corrections.csv` (word, phones, witnesses), `names.txt`, `word-stress.txt`, `word-pieces.csv`, `short-forms.csv`, `reading-rules.txt`, `word-frames.txt`, `passage-clues.txt`; `HeartReadings.tsv` inside the package (readings, priors, company).
- Phrasing: `comma-rules.txt`, `breath-rules.txt`, `context-types.txt`, `question-endings.txt`, `lone-replies.txt`, `word-leans.txt`.
- Voice: `voice-rules.txt`, `energy-dips.txt`, `melody/heart.bin`, `voice-levels/`.
- Written by hand inside `Kokoroku.ps1`, and to be saved from it: the measured figures in the comments above each `Set-Student…` function.

## Compensations, and what each hides

Lexical corrections such as "lied" are ordinary work and are not listed. Everything here is in `Kokoroku.ps1` unless named.

| Code | What it hides |
|---|---|
| Longer idle warm-up, `Receive-KokorokuJob`, `Start-KokorokuStages` | Script in the path of every sentence |
| `New-KokorokuCrew`, one worker kept free while warming | The same |
| `Edit-StudentPhones`, `Get-StudentLine`, and eight layers each wrapping the last | No utterance held in common; each rule patches a string |
| `Import-StudentKernel` marking long methods for full optimization | PSC could not ask for that |
| `Set-StudentErTime` | One sound held as two symbols with separate times |
| `Set-StudentOpeningTime`, `Set-StudentOpeningVoice` | Time and voicing do not know that a sound is heard before its place |
| `Set-StudentTagTime` | Timing knows nothing of phrases; "or something" is a list of words |
| `Set-StudentRests`, `Set-StudentCommaRests` | Timing tables learned from single sentences |
| `Set-StudentLoneFalls`, `Set-StudentLoneTime`, `Set-StudentLoneReplies` | Melody is a mean over many places, so a one-word answer comes out level |
| `Set-StudentAskingHeight` and the question endings | Melody has no idea of what a question is for |
| `Set-StudentVoicing` | Pitch carries voicing, so it has to be silenced afterwards |
| Looking up z where the sound in "vision" is said, in `Invoke-KokorokuStages` | Pitch tables too thin to share evidence between like sounds |
| Fixed place in the passage, and the voice row for 121 sounds | Tables that depend on passage length |
| `Split-KokorokuText`, the 942 tick limit | Speech cut to suit a buffer |

## How to test exactness

1. Build the pair: `./Restore-KokorokuAssets.ps1`, then `./Build-Kokoroku.ps1 -OutputDirectory <folder>`.
2. `./Test-Kokoroku.ps1 -Package <folder>`: 15 to 25 minutes. Five checks do not run without optional files.
3. Whole chapter with `fe2.ps1` and `KOKOROKU_BRAIDS=1`: `9D9A5245A61BBFD4` on the PC. The chapter text is private and not in this repository.
4. Phone, front end alone: `GeneratorInputSHA256` starts `3AAEC630D992AF1A`. Before `e7a9b93` the probe hashed the first pass only. Story sound starts `FCAF2120`. Both were taken on `1ecd537`.

The ARM text step differs from the PC's, so the PC alone proves nothing about the phone.

## Not confirmed on the phone

The cause of the slow first pass; anything on `front-end-speed`; the word fix. One phone run stopped for 240 s after opening, probably because the app went to the background; a stall in the warm-up is not ruled out. The moving window (`-Place`) is off and nobody has listened to it.

## PSC

Every build should take PSC main and record its commit. At `9102c31`, `StudentMelody`, `StudentCurves`, `StudentSmallDecoder`, `StudentTextOperation` and `StudentSpeller` each compile to the same bytes twice, equal to the files `front-end-speed` ships. The remaining libraries were not tried, and the double-build difference reported for `Kokoro.LiveInput.ps1` was not looked at. Pins still there:

- `Invoke-HexagonDevelopment.ps1` line 1575, `tools/Invoke-KokoroPrecomputedDecoder.ps1` line 1503 and `tools/Kokoro.TextEncoder.psm1` line 19: `$loweringCommit = bb0f67a…` for `Export-LoweredAssembly.ps1`, the first two with a hash beside it. The generator's emitter uses the first, so changing it needs the generator's own checks.
- `PacketIssue.dll` was built at PSC `50cda93` (`Kokoroku.psd1`, and a message in `src/kernels/Kokoro.AdaInSnakeContinuous.ps1`). A record, but old.

## Traps

- PSC classes: a local may not share a name with a property, whatever its case; integers overflow with an error; the assembly takes its name from the output file, so compile to `<Class>.dll`.
- PowerShell unrolls arrays returned from functions; use a leading comma. `[string]` of nothing is null.
- `StudentProsody.dll` and `StudentTiming.dll` are frozen. Keep byte order marks and line endings; digests cover them.
- Timings on a busy PC are only good as pairs run back to back.
- The live Voices test needs `af_alloy.pt` beside the pair.
