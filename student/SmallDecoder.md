# The small decoder

An option that makes the 512 by 80 Hz field with a narrow copy of Kokoro's original decoder instead of the shipping field step. The shipping and baseline voices do not use it. The original decoder stays available through `tools/Invoke-KokoroPrecomputedDecoder.ps1`.

```powershell
$decoder = Open-StudentSmallDecoder $smallKernel $textKernel ([IO.File]::ReadAllBytes('HeartDecoder45.bin'))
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
| Original | 31.1 M | 0 | | 44.5 ms | | 0 |
| HeartDecoder150, 14.8 MB | 3.4 M | 22.5% | 30.3% | 5.7 ms | 5.6 ms | 16.6 dB |
| HeartDecoder80, 8.9 MB | 1.8 M | 35.3% | 51.5% | 3.3 ms | 3.9 ms | 27.0 dB |
| HeartDecoder45, 5.8 MB | 1.0 M | 50.3% | 73.6% | 2.3 ms | 3.1 ms | 42.4 dB |

The columns come from separate runs, so they do not add up exactly. The baseline's own field step is 67.7% off and 51.1 dB away by the same measures. Typed text to finished field took 7.2, 7.7 and 10.5 ms in the last, slower run, where the baseline voice took 2.4 to 2.8.

- **Words.** Whisper hears all six test sentences at every size, except that "came back on" becomes "came back in" at each small size and not with the original.
- **Cold code.** .NET compiles new code slowly first. The first utterances take about 80 ms for 2.4 s of speech, and the times above need a few seconds of use. PSC has no way to ask for full compilation at once.
- **Other voices.** Worked out from Heart alone, on Heart's timing and pitch. Off their own originals at the three sizes, largest first: Bella 27, 40, 54%; Adam 32, 43, 56%; Michael 34, 45, 64%; Emma 34, 46, 58%; George 38, 48, 61%; Nicole 39, 51, 65%; Siwis 42, 51, 60%; Alpha 49, 59, 67%. Sentences from those voices in step 3 would likely lower these. Nobody has listened to them.

## Not settled

Whether any size keeps Heart's sound without flutter is for an ear to say. The distances above do not decide it.

## Run

```powershell
./student/Build-StudentAcousticField.ps1 -Compiler $psc -RuntimeDirectory $sts -OutputPath $out/StudentSmallDecoder.dll -ClassName StudentSmallDecoder
./student/Build-StudentAcousticField.ps1 -Compiler $psc -RuntimeDirectory $sts -OutputPath $out/StudentTextOperation.dll -ClassName StudentTextOperation
./student/Test-SmallDecoder.ps1 -PackagePath $package -KernelDirectory $out -DecoderPath $file -EvidencePath $unseen
```

The three files, the scripts that made them and every measurement are in the release assets folder under `small-decoder`. They are not in the package or the repository.
