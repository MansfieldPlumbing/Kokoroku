# The small decoder

An option that makes the 512 by 80 Hz field with a narrow copy of Kokoro's original decoder instead of the shipping field step. The shipping and baseline voices do not use it. The original decoder stays available through `tools/Invoke-KokoroPrecomputedDecoder.ps1`.

```powershell
$decoder = Open-StudentSmallDecoder $smallKernel $textKernel ([IO.File]::ReadAllBytes('HeartDecoderBalanced.bin'))
Invoke-StudentTimingCandidate $kernel $clock $model $table $frontend 'Typed text.' -Split $split -Decoder $decoder
```

Timing, pitch and N are the baseline voice's own. The decoder needs a text encoder, so its file also holds the small one from ProceduralLearning.

## How it was made

1. **Exact.** The original runs through a 512-bit kernel compiled by PSC. Upsampling is folded into the next convolution. It gives the original field to 0.0001%.
2. **Narrowed.** Each of the 16 convolutions keeps only the directions its output really moves in, weighed by what the next layer sees. The loss of each width was measured one convolution at a time, and the work was shared out by those numbers.
3. **Corrected.** In order, each step's written weights were solved again by least squares, from what the narrow decoder really has at that point to what the original has there. Later steps then take back what earlier ones lost. These weights are fitted to the original's output on 46 sentences; they are not derived from speech.
4. **Voice.** The original turns a voice's 128 numbers into levels with 2.4 million weights. Heart's 510 rows need the average levels and two directions, about 55,000 numbers, and move the field 0.03%.

## Measured

18 sentences the weights were not worked out from. Times are for one second of speech on one thread of an i7-1185G7. The first column is the decoder by itself on an idle machine; with Chrome open the last two columns rose by about half.

| File | Numbers in the decoder | Off the original's field | Before step 3 | Decoder | With text encoder | Mel distance |
|---|---|---|---|---|---|---|
| Reference, 127 MB | 31.1 M | 0 | | 44.5 ms | | 0 |
| Fidelity, 14.8 MB | 3.4 M | 22.5% | 30.3% | 5.7 ms | 5.6 ms | 16.6 dB |
| **Balanced**, 8.9 MB | 1.8 M | 35.3% | 51.5% | 3.3 ms | 3.9 ms | 27.0 dB |
| Economy, 5.8 MB | 1.0 M | 50.3% | 73.6% | 2.3 ms | 3.1 ms | 42.4 dB |

All four files open with the same call. Reference holds every weight of the original decoder, but the file's text encoder is the small one in all four. Balanced is the preferred candidate by ear.

The columns come from separate runs, so they do not add up exactly. The baseline's own field step is 67.7% off and 51.1 dB away by the same measures. Typed text to finished field took 7.2, 7.7 and 10.5 ms in the last, slower run, where the baseline voice took 2.4 to 2.8.

- **Words.** Whisper hears all six test sentences at every size, except that "came back on" becomes "came back in" at each small size and not with the original.
- **Cold code.** .NET compiles new code slowly first. The first utterances take about 80 ms for 2.4 s of speech, and the times above need a few seconds of use. PSC has no way to ask for full compilation at once.
- **That "on".** It is one long sentence where the vowel lasts 75 ms. Five short sentences ending in "on" come out right with Fidelity and Balanced, and field error there is no larger than elsewhere.

## In tiles

`Play` makes the same field as `Run`, to the last bit, and is the one in use for narrowed files. `Run` stays for `Reference` and for comparison: set `$decoder.Tiled = $false`.

`Run` was written for 512-bit registers. ARM64 has 32 registers of 128 bits, so its 24 running sums became 96 and .NET kept them in memory, loading and storing one for nearly every multiply-add. `Play` works on 48 frames at a time and, on ARM64, on 8 rows by 12 frames, which fits in 24 registers. A tile needs one frame on each side at each of its nine three-wide convolutions. The ten levels still average over everything they are given.

Checked against `Run` on x64 for 16 lengths from 4 to 150 frames and on 98 passages, and on ARM64 in emulation for three. Emulation says nothing about speed.

## Other voices

The decoder was worked out from Heart alone. Each voice then spoke six sentences with its own stock timing and pitch, through the original decoder and the small ones.

| Voice | Economy off | Balanced off | Fidelity off | Balanced mel distance |
|---|---|---|---|---|
| Heart | 54% | 38% | 24% | 26 dB |
| Bella | 57% | 42% | 28% | 28 dB |
| Adam | 58% | 44% | 32% | 31 dB |
| Emma | 61% | 47% | 34% | 39 dB |
| Michael | 66% | 49% | 36% | 32 dB |
| George | 67% | 49% | 38% | 37 dB |
| Nicole | 67% | 54% | 40% | 34 dB |

Whisper hears the same words from Balanced as from the original in five sentences for Bella, Michael, Adam, Emma and George, with two kinds of exception: "her camera" as "a camera" for Emma, and "died on the way", which it hears as "in" from the original too.

Step 3 over again from Heart, Bella, Michael, Adam, Emma and Sarah, Balanced size, on kept-apart sentences with Heart's timing and pitch:

| Voice | From Heart alone | From six voices |
|---|---|---|
| Heart | 35.3% | 36.2% |
| Bella, Michael, Adam, Emma, Sarah | 39.8, 45.3, 42.9, 46.0, 40.8% | 38.2, 40.0, 37.9, 42.0, 38.4% |
| Never used: Nicole, George, Fenrir, Isabella, Puck, Sky | 51.2, 48.4, 39.1, 46.6, 40.5, 39.3% | 49.0, 43.4, 37.2, 43.9, 38.7, 38.7% |

All six voices it never saw improve, and Heart loses 0.9 points. Balanced is still the file worked out from Heart alone, because that is the one that was heard.

## Not settled

The ear has judged Heart only: no pronounced flutter in Fidelity or Balanced, weaker articulation in Economy. Nobody has judged the other voices or the six-voice version.

## Run

```powershell
./student/Build-StudentAcousticField.ps1 -Compiler $psc -RuntimeDirectory $sts -OutputPath $out/StudentSmallDecoder.dll -ClassName StudentSmallDecoder
./student/Build-StudentAcousticField.ps1 -Compiler $psc -RuntimeDirectory $sts -OutputPath $out/StudentTextOperation.dll -ClassName StudentTextOperation
./student/Test-SmallDecoder.ps1 -PackagePath $package -KernelDirectory $out -DecoderPath $file -EvidencePath $unseen
```

The files, the scripts that made them and every measurement are in the release assets folder under `small-decoder`. They are not in the package or the repository.
