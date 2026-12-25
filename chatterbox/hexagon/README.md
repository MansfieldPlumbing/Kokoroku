# Chatterbox's vocoder on Hexagon

This builds the phone test of Chatterbox's vocoder. It is the source of **`Chatterbox-phone-test-2.zip`**, the fixed one. The first zip had no page size in its request for fast memory, and 150 of its 2,262 matrix steps read across a page of 1 MB. This one asks for pages of 4 MB, and the builder refuses a program that would read across one.

```powershell
./chatterbox/hexagon/New-VocoderTest.ps1 -Weights ../s3gen_meanflow.safetensors -Passage ../passage -Out ../Chatterbox-phone-test -Simulate
```

`-Passage` is a folder with `mel.f32` (80 bands by frames, 32-bit floats, natural logarithm) and, if there is one, `source.f32` (the excitation, 480 samples a frame). Without a source the PC generator reads the pitch from the mel and makes one; it needs Kokoroku's assets, in `assets` or where `-Assets` says. A PSC checkout from December 25 or later must stand beside this one.

## Which file makes what

| In the zip | Made by | From |
|---|---|---|
| `library/weights.bin` | `New-VocoderTest.ps1`, with the calls from `Chatterbox.Program.ps1` | the vocoder's weights, the mel and the source, `largest-values.safetensors` |
| `library/scales.txt` | `New-VocoderTest.ps1` | the steps of the `post` tensor in `largest-values.safetensors` |
| `library/one`, `library/six`: `libkokoro_generator_tail_skel.so` | `New-VocoderJob` in `New-VocoderTest.ps1` | PSC's kernels and this repository's phone wrapper, on one thread and on six |
| `library/one`, `library/six`: `layout.txt`, `runner-layout.clixml` | the same | where things stand in the job's memory. The zip has them as `layers.json` and `runner-layout.json` |
| `library/expected.bin` | `simulator/simulate.py`, called with `-Simulate` | the same job, run in QEMU |
| `library/activations.bin`, `tables.bin` | `New-VocoderTest.ps1` | 4 KB of zeros each. The runner wants the files, the job doesn't read them |
| `Test-ChatterboxOnPhone.ps1`, `README.md` | in `phone/` | |

And behind those:

| File | |
|---|---|
| `Chatterbox.Program.ps1` | The vocoder's stages as calls: the way in, three steps up, their windows, and the step of every tensor |
| PSC's `transfer/hexagon-kernels/Builder.ps1`, `Programs.ps1` | Places in fast memory, copies, and who does which call when. The kernels are there too |
| `largest-values.safetensors` | The largest value of each channel of each tensor over ten sentences, 136 KB. No weights and no sound |
| `measure-largest-values.py` | Makes that file. Needs PyTorch, and only for that |
| `simulator/runner.c`, `hmx.h` | Run the job in QEMU, and stop where a matrix read crosses a page |
| `simulator/matrix-unit.c` | Does the matrix unit's sums on the PC, because QEMU has no matrix unit |

## How the pieces fit

1. The vocoder takes a mel, 50 frames a second, and the spectra of its source, 6,000 a second. It gives 18 numbers for each short transform: 9 log levels and 9 angles. The last inverse transform is not on the chip yet. `Test-ChatterboxOnPhone.ps1` does it on the PC, with levels stopped at 100 and sound at 0.99.
2. **The program is made for one passage.** The mel and the spectra are in `weights.bin`, and the lists of steps are as long as the passage. Another mel needs the build again. For any text on the phone, the mel and the spectra should come in as inputs, and the lists should be made for a few lengths.
3. The answer is 16-bit numbers in tiles of 32 rows by 32 channels, less 32,768, times the steps in `scales.txt`. It starts at `Head` + `At` in what comes back.

## Checked

December 25, on Linux, with the vocoder of `s3gen_meanflow.safetensors` (SHA-256 `d65cb687...`), PSC `c765713`, QEMU 8.2 and a sentence of 5.12 s in the makers' built-in voice:

- **Both Hexagon libraries come out the same to the last byte as in `Chatterbox-phone-test-2.zip`.** 30,054 of the 21.8 million numbers in `weights.bin` differ by one: the source's spectra are now worked out here, and the zip has them from Python. So `expected.bin` differs too, and each goes only with its own `weights.bin`.
- The simulated answer is 60.7 dB from the floating-point vocoder, the zip's 60.6. The sound is 53.4 dB from the one that Chatterbox's own code made. A speech recognizer reads every word right.
- No matrix read crosses a page of 4 MB. With fast memory put 3 MB off, the simulator stops with code 25, as it should.
- From the mel alone, with a source of its own, it builds the same two libraries. That answer was not simulated.
- 16,439 calls, 3.14 million matrix products, 2.8 MB of tensors in fast memory at most.

**This build has not run on a phone here.** The times come from there, not from the simulator.
