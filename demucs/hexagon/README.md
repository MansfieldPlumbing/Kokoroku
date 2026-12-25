# Six-stem Demucs v4 on Hexagon V73

Meta's Demucs v4 with six stems (drums, bass, other, vocals, guitar, piano) as one program for the phone's Hexagon chip: 16-bit sound in, six stereo stems out, 7.8 seconds at a time. All kernels are integer kernels from [PSC](https://github.com/MansfieldPlumbing/PSC), emitted from PowerShell. There is no Qualcomm library and no ONNX runtime in it.

An earlier build ran on a OnePlus 11 on December 25, 2026. This one is newer and has run only in the simulator (see "How fast it is").

## How right it is

Against stock Demucs in floating point, on 7.8 seconds of each. "Under the music" is a stem's error against the whole mix. All in QEMU, where a stand-in does the matrix unit's sums.

| | All six stems | Under the music: drums | bass | other | vocals | guitar | piano |
|---|---:|---:|---:|---:|---:|---:|---:|
| First song | 41.8 dB | 47.5 | 55.0 | 48.5 | 51.6 | 48.4 | 57.4 |
| Second song | 43.2 dB | 49.2 | 57.4 | 46.2 | 55.4 | 55.4 | 57.8 |
| Electronic, never seen | 41.0 dB | 44.9 | 47.3 | 50.8 | 51.5 | 55.2 | 57.9 |
| Orchestral, never seen | 41.4 dB | 51.4 | 52.6 | 43.9 | 55.4 | 49.6 | 57.8 |
| Vocals, never seen | 39.9 dB | 50.6 | 55.4 | 49.2 | 44.0 | 46.8 | 57.2 |

One fixed set of scales serves every song. They come from the loudest value of each frequency line over 79 passages of the first two songs, taken at their own speed and at six others. The last three pieces had no part in them. More kinds of music would still make better scales.

## How fast it is

| 5.85 seconds of new music | OnePlus 11 (SM8550), earlier build | This build, by packet counts |
|---|---:|---:|
| One thread, everything in turn | 1,026 ms | 855 ms |
| Matrix unit, four vector threads and copies side by side | **384 ms** | 236 ms |

384 ms is 15 times as fast as the music plays: 12 seconds for a song of 3 minutes. One run, measured on the chip, from 16-bit sound in memory to six stems in memory, and the stems were the simulator's, sample for sample. The counts guess the clock and leave out waiting for memory, so they come out too low. The last layer was the furthest off: 91 of the 384 ms went to turning the result back into sound, most likely because it copied 67,584 pieces of 2 KB one at a time. This build makes 528 copies of them, so it should be faster; that hasn't been measured.

That earlier build, as first made, stopped the chip: some matrix steps read across a page of fast memory. The copy that ran had been patched by hand. The builder now keeps every read inside a 4 MB page, `program.py` refuses a program that doesn't, the simulator stops at such a read, and the job asks the phone for 4 MB pages and gives up quietly if it gets others.

## What is where

| File | |
|---|---|
| `model/weights.py`, `loudest.py`, `steps.py`, `passage.py`, `reference.py` | What the build needs from stock Demucs: weights, scales, one piece of music with its answer |
| `model/net.py`, `layers.py`, `transformer.py`, `decoder.py` | The model layer by layer, each layer in one piece |
| `model/pieces.py`, `program.py` | The same layers cut to fit 7.5 MB of fast memory, and joined into one list of 231,901 calls |
| `model/parallel.py`, `threads.py` | Who does what: a list for each of six threads |
| `model/runner.c`, `hmx.h`, `hmx_host.c`, `v73.py` | Runs calls in QEMU; the stand-in for the matrix unit, inside QEMU or, ten times faster, beside it |
| `model/song.py`, `song_reference.py`, `quality.py`, `by_layer.py`, `expect.py`, `check_code.py` | A whole song in pieces, and the checks |
| `model/engine.py` | For an app: puts any 7.8 seconds of sound into a finished job, and writes down where sound goes in and stems come out |
| `phone/New-PhoneJob.ps1` | Makes the library that runs the lists on the phone, for one thread or six |
| `phone/Test-OnPhone.ps1` | Runs it, compares the stems with the simulator's sample for sample, and writes each layer's time |

`model/` is Python and C. It only builds and checks, ahead of time; nothing of it goes to the phone. The kernels, the library and the phone test are PowerShell. Moving the build to PowerShell too is open.

## Build it

On Linux with PowerShell 7.4, `qemu-hexagon` 8.2 or later, clang with lld, gcc on a processor with AVX-512 VNNI, and Python with numpy, torch, soundfile, julius and Demucs 4.0.1. PSC stands beside this checkout, or `PSC_ROOT` says where.

```bash
cd demucs/hexagon/model; export DEMUCS_WORK=$PWD/work; mkdir -p work
python weights.py 5c90dfd2-34c22ccb.th              # htdemucs_6s, from the Demucs project
python loudest.py first.mp3 first second.mp3 second # songs of your own
python passage.py first.mp3 passage 60              # the piece that the build is checked on
./build.sh                                          # about ten minutes
python song.py second.mp3 stems                     # any song, two minutes a piece in the simulator
```

Each step checks itself: every layer says how far it is from stock Demucs, and `program.py emulate` compares the joined program with the separate layers, sample for sample.

For the phone:

```powershell
$model='demucs/hexagon/model'; $job='C:\demucs-job'
demucs/hexagon/phone/New-PhoneJob.ps1 -Data $model/work/job -Out $job/one -Threads 1
demucs/hexagon/phone/New-PhoneJob.ps1 -Data $model/work/job -Out $job/six -Threads 6 -Weights $job/one/weights.bin
Copy-Item $job/six/*.bin $job                       # one file of weights and lists serves both
# expected.pcm for $job: New-PhoneJob.ps1 with -Emulate, then model/expect.py on what it wrote
demucs/hexagon/phone/Test-OnPhone.ps1 -Library $job
```

## Whose it is

The code here is this repository's. **The weights are not:** they are Meta's, and the maintainers of Demucs have said that they are for scientific use. No weights, no music and nothing made from either are in this folder.

## What was learned

- **Quiet frequency lines need scales of their own.** They differ 18,000 times in level, and each is divided by its own loudness, so rounding in a quiet line comes back as loud as a loud one.
- **Room costs as much as it saves.** Each bit of room is 6 dB in every line. Songs differ most in the first and the last layer; only those get more.
- **All four byte products count.** Adding low bytes by low bytes brought both songs up by 3 dB.
- **A matrix step names a tile and the next one, and both must lie in one page of fast memory,** also where the next one isn't used.
- **Many small copies are slow, however fast the memory is.** Each one costs the phone about a microsecond by itself. Pieces of one tensor go in one chain of copies with one wait.
- **Half a step matters.** Cutting instead of rounding in one place took back more than half of that.
