# Kokoroku

**Intrinsically motivated insight learning through representational restructuring and analogical transfer.** That is what the front end is working towards. It learns its own reading rules from examples, keeps the exceptions, and can say why it reads a word as it does. Choosing its own subjects, inventing new kinds of fact and carrying what it learns from one subject to another are not built yet. [How the front end learns](student/Learning.md) says what each part of the sentence means and how much of it exists.

**200.1× real time from text to sound on a OnePlus 11, once warmed up; 131× on the first pass after opening** (December 24, commit `8206a70`, one run each): the live generator, which starts and stops on command, is fed text as it goes and is never restarted between passages. By itself it runs at 215×. `tools/Export-LiveGenerator.ps1` builds it, and the same source gives the same library, byte for byte (SHA-256 `8DA42660…`). The ready-made generator in `assets/` is still the document stream below.

**Before it, the document stream: 153× peak, 147–153× sustained, end to end from text on the same phone** (December 23): the 86-passage story chapter 1 as one document stream with three workers, silent, five passes per run, at the same phone temperature (clock limits 1.90/2.46/2.09 GHz). With the December 21 front end (commit `98aaaf4`, the first with the ARM64 field decoder) the chapter is 592.25 seconds of speech and its warm passes took 3,870–4,026 ms; every pass gave the same PCM (`466FA1A1…`), the same as the December 20 front end with the 128× generator. With the front end on main (`4f76ace`, newer text rules and the learned melody) it is 597.4 seconds and took 4,045–4,114 ms (145–148×, `D5EA3EEE…` on every pass); it uses about 17% more CPU, but at three workers the DSP sets the pace. Five workers were no faster. The DSP is now the limit: the generator restarts for every passage, which costs about 12 ms each (about a second a chapter); the live generator above does not. The December 22 figure of 130× used an older December 20 front end without the ARM64 field decoder. [Thread plan results](docs/results/generator-one-pass-planes-sm8550-20261221.md).

**208× real time for the generator alone** (December 22, commit `a0b2c27`): 35.325 seconds of speech (847,800 samples) in one DSP call in 169.4 ms, and one window (11.775 s) in 58.9 ms, with the PCM unchanged. The builds before it took 180.2 ms (196×, `798a484`) and 198.5 and 199.3 ms (178×, median of 5 runs each, `AA80928E…`). Without the thread plan that build takes 211.9 and 212.3 ms (167×, `420869B6…`), and at full precision 339.3 ms (104×, `F13B0C72…`). These figures leave out the front end and the restarts between passages, which is why end to end is lower.

The ready-made generator in `assets/` is this generator, built with the document stream.

**124.15× peak, 122.82× sustained on Alice** (December 21): the experimental document stream rendered the 64-passage first chapter of *Alice's Adventures in Wonderland* (661.600 seconds of speech) in 5.329 and 5.444 seconds across two warm runs with `-Workers 5`, using one DSP invocation per run. All three passes, including the cold pass, produced identical PCM SHA-256 hashes. The earlier 571.425-second fixture reached 118.2× peak. [Generator study](docs/results/generator-150x-study-sm8550-20261221.md).

## Build it and hear it

You need Windows x64 and [PowerShell 7.7](https://github.com/PowerShell/PowerShell/releases). Everything else is in this repository. The large files are kept under `assets/` in parts under 45 MiB; joining them gives the original bytes, and each is checked against its SHA-256 in `Kokoroku.psd1`.

```powershell
git clone https://github.com/MansfieldPlumbing/Kokoroku.git
Set-Location Kokoroku
./Restore-KokorokuAssets.ps1                                  # joins the parts into ../Kokoroku-Heart-release-assets
./Build-Kokoroku.ps1 -OutputDirectory ../Kokoroku-pair         # writes Kokoroku.ps1 and Kokoroku.dll
./Test-Kokoroku.ps1 -Package ../Kokoroku-pair                  # every check should pass
../Kokoroku-pair/Kokoroku.ps1 -Mode Speak -Text 'The little bird flew home.' -Out ../hello.wav
```

The two files in `../Kokoroku-pair` are the whole PC release: copy them together into any writable folder. They speak with the composition `Preferred`, the current front end. `-Composition` names another: `Shipping` is the December 18 one.

To speak on a phone, follow [Speak on the phone from a fresh clone](student/HeartOnDevice.md#speak-on-the-phone-from-a-fresh-clone). The phone must have the debug build of the `dev.mansfieldplumbing.kokoro` app, be attached over USB, and be unlocked. The PC still prepares each passage's coefficients; the phone runs every stage from the text analysis through the generator.

### Which phones work

| Chip | Hexagon | VTCM | Status |
| --- | --- | ---: | --- |
| Snapdragon 8 Gen 2 (SM8550) | v73 | 8 MiB | Qualified. Live generator: 215× real time alone, 200.1× from text to sound once warm, 131× on the first pass (one run each). Document stream: 208× alone; 153× peak / 147–153× sustained end to end on the OnePlus 11 (story chapter 1, December 21 front end; 145–148× with the front end on main), sound matched to the PC by ear and by measurement. |
| Snapdragon 8s Gen 3 (SM8635), e.g. moto razr 2024+ | v75 | 4 MiB | **Not supported yet.** The app and DSP program load, but the generator needs 7.6 MiB of VTCM. The smallest layout the existing settings produce is 5.4 MiB. |

The generator must stay the same depth-first generator on every phone. Supporting 4 MiB VTCM phones is open work: it needs a layout of that same generator that fits in 4 MiB, with the same arithmetic and the same audio, qualified against the PC.

**It's Kokoro. It's Hexagon. It's Pwsh.**

**Offline neural speech synthesis on Qualcomm Hexagon — with machine code emitted directly from PowerShell.**

Kokoroku is an independent implementation of [Kokoro-82M](https://github.com/hexgrad/kokoro) for Qualcomm's Hexagon DSP. Instead of handing a model to PyTorch, ONNX Runtime, QNN, or a GPU delegate, it reads the original model checkpoint, prepares the weights, constructs HMX/HVX instructions, schedules the work, and emits the ELF library itself.

Its generator runs depth-first, keeping small activation windows close to the matrix hardware rather than materializing whole-utterance intermediate tensors. The result is a speech-generation engine written *for* the DSP, not a wrapper around a general-purpose inference runtime.

**Measured on Snapdragon 8 Gen 2 (SM8550): 200.1× real time from text to sound with the live generator once warm (131× on the first pass, one run each). Before it, 208× real-time DSP generator throughput with the document stream build, and 153× peak / 147–153× sustained end to end with the document stream** (December 21 front end; 145–148× with the front end on main). Since November 20 the generator rounds activations between layers (approved by listening); every later build must reproduce that approved PCM byte for byte. The November 19 builds at 107–110× were exact to the project's integer layer-by-layer reference. No Adreno GPU is used. HMX is a dedicated matrix accelerator on the Hexagon DSP.

> **Project status:** Active systems research and reproducible hardware experiments. This repository is not yet a turnkey Android TTS library or a polished end-user release.

## Measured performance

### December 21 — full-chapter document streaming

OnePlus 11 (SM8550 / Hexagon v73), preferred Heart procedural frontend, five frontend workers, resident payloads and overlapping experimental document stream. Each pass rendered 661.600 seconds of speech in one DSP invocation.

| Pass | Wall time | Real-time throughput | DSP input wait |
| --- | ---: | ---: | ---: |
| Cold | 14,441.477 ms | 45.81× | 4,239.260 ms |
| Warm 1 | 5,329.144 ms | 124.15× | 66.135 ms |
| Warm 2 | 5,444.143 ms | 121.53× | 0.046 ms |
| Warm aggregate | 10,773.287 ms | **122.82×** | 66.181 ms |

All passes reported the same PCM SHA-256: `0C68EF0DC6FD44BC0B08BCDD3F524FABEF8AA5542A3E911A0F8167DAD8DED381`. Validation passed and startup was restored. This establishes repeatability across these passes, not independent parity with a previous reference. The warm aggregate excludes cold startup.

### November 19 — generator qualification

The qualified November 19, 2026 **`section-front-pack`** candidate generated **11.775 seconds of 24 kHz speech** with the harmonic source on the DSP:

| Measurement | Result | Boundary |
| --- | ---: | --- |
| DSP generator | **106.93–107.02× real time** | **110.027–110.119 ms** warm median |
| DSP generator RTF | **~0.00935** | Generator only; lower is better |
| Host-visible invocation | **80.4–80.8× real time** | **145.721–146.407 ms** |
| Waveform correctness | **Exact PCM** | 26 confirmation runs plus 5 runs with a second seed |

The benchmark starts with supplied acoustic representation and controls; it **does not include text normalization, phonemization, the stock linguistic front end, or the decoder**. Exact PCM means byte-for-byte agreement with the *integer layer-by-layer generator reference under the same weights and supplied normalization*, **not** bit identity with upstream PyTorch's floating-point output.

The qualified candidate is preserved as a **reproducible experimental patch**, not silently substituted for the repository's default generator. Faster diagnostic variants exceeding 120× bypass learned source residuals or change activation arithmetic and **do not preserve the same audio**; they are not equivalent-quality benchmark claims.

Read the [November 19 throughput report](docs/results/generator-depth-first-throughput-sm8550-20261119.md) for candidate/control comparisons, SHA-256 checks, per-run timing, negative results, and reproduction steps.

## December 16 frontend milestone

The experimental **Heart indexed procedural frontend** is now banked on main. On warm Linux x64 / PowerShell 7.7, its text-to-FP32 acoustic-field path processed 222.45 speech seconds in 229.5082 ms (**969.25× real time**); a subsequent preloaded verification run measured **771.82×**. Direct text-to-packed DSP activation measured **409.53×** (543.1782 ms for the same speech duration), without allocating a full FP32 field. The 40-case suite matched the compact reference tensors exactly, with 6,814,592 byte-identical packed activation bytes.

These are frontend-only aggregate throughput figures, not speedups relative to the compact reference or end-to-end Snapdragon performance. Heart coverage, private generated resources, current resident-generator calibration, native coefficient admission, and device integration remain separate gates. See the [indexed checkpoint and verification receipts](student/heart-checkpoint/indexed/README.md).

The next research objective is independent procedural acoustic generation without repeatedly executing AdaIN and Snake. Nine-voice reference-derived harmonic/noise resynthesis has produced encouraging informal listening results, but the acoustic controls still depend on teacher PCM; replay is not independent generation. See the [December 15–16 consolidated generator handoff](student/heart-checkpoint/PROCEDURAL-GENERATOR-HANDOFF-20261216.md). The existing qualified generator and default execution paths are unchanged.

## December 21 generator study

A study toward a faster generator, with the shipping generator unchanged. Every candidate is an isolated patch under
`tools/experiments/generator-throughput-20261119/` and must give the approved PCM byte for byte. On SM8550 the
generator region went from about 91 ms to **86.5–87.8 ms** for 11.775 s of speech, **134–136x real time**
(against 107x for the November 19 candidate and 128x for the default generator of that date), across three emitter changes that stack.
Before document streaming, on a whole 571 s chapter, end to end from text, that is 74.1x against 70.3x with identical PCM:

| Change | What it does |
| --- | --- |
| `emitter-packet-classes` | The packer now knows every HVX operation's unit class, so more operations share a packet. |
| `emitter-latency-model` | Multiplies and shifts wait two packets for a vector they read, as V73's pipeline requires. |
| `section-pipelined-fill` | The activation fill keeps four vectors in flight at different stages, the method of the September R0Sub0 kernel that beat Hexagon Clang 2.2x. It reaches 13.06 packets per vector, the floor its 13 multiplies set. |

What was found on the way:

- **Five-unit packets.** A vector load or store also takes one of the four HVX units. The packer did not count that,
  and the shipping generator holds 180 such packets, all in combine bodies. They still give the approved audio, but an
  independent check with the pinned Hexagon assembler should decide them before a release. `emitter-unit-rule` fixes
  the count.
- **Cycles per packet is the next limit.** After pipelining, register-order stalls rose from 1.2 M to 7.0 M cycles. More
  lanes in flight and more distinct registers are the next step.
- **Testing uses real text.** Candidates are judged end to end on chosen text with `student/Invoke-HeartUtterance.ps1`,
  such as a whole chapter, with the per-sentence levels. The old lighthouse fixture is retired.
  `tools/Invoke-GeneratorTailProbe.ps1 -Silent` checks and times without playing.

The emitter fixes are meant as reusable infrastructure for other models on Hexagon, not as fixes to one kernel. Details
and every measurement: [generator study](docs/results/generator-150x-study-sm8550-20261221.md).

## What makes it different

- **PowerShell is the development environment.** It reads the original `.pth` checkpoint, constructs typed instruction records, packs weights, and emits native Hexagon ELF code. No C/C++ compiler, LLVM, QNN, or ONNX Runtime is needed for the device generator path.
- **Direct HMX/HVX execution.** HMX performs matrix convolutions; HVX handles activation transforms, AdaIN, Snake, harmonic synthesis, and spectral operations. Four HVX hardware threads cooperate with the matrix engine.
- **Depth-first scheduling.** Convolutions operate on 32-frame tiles and maintain bounded history rings. Intermediate activations can remain in VTCM instead of repeatedly traversing full-length DDR tensors.
- **Explicit machine-level behavior.** Instruction encoding, VLIW packet grouping, DMA, memory layout, synchronization, and weight residency are implemented and investigated in the repository.
- **Reference-driven verification.** Emitted kernels are checked against reference arithmetic, a Qualcomm simulator where applicable, and actual SM8550 execution. Schedule-only changes must reproduce the same integer-reference PCM.

The absence of a conventional ML runtime does **not** mean an absence of hardware acceleration: HMX and HVX are the accelerators.

## Architecture

```text
                         Text
                          |
             English phonemizer / CoreCLR
                          |
          Stock linguistic front end (CPU)
             or procedural Student (WIP)
                          |
        Phonemes / durations / F0 / N / style
                          |
                 Decoder (Hexagon)
                          |  acoustic x
        +-----------------+------------------+
        |                                    |
   Harmonic source                  Depth-first generator
   and seeded noise                HMX convolution / HVX
        |                                    |
        +-----------------+------------------+
                          |
                Inverse spectral tail
                          |
                      24 kHz PCM
```

The **stock front end** remains the established input path. The procedural **Student** is an independent research effort to replace increasingly large parts of the learned linguistic and acoustic conditioning. The decoder and generator use supplied normalization coefficients to avoid a whole-utterance normalization dependency.

The generator has three kernel-width branches (`3`, `7`, `11`), each progressing through dilation pairs (`1`, `3`, `5`). Its backward schedule staggers the dependencies so each pair advances by one output tile while carrying only the necessary history. Scheduling, weight traffic, and intermediate-buffer lifetimes are first-class parts of the implementation.

## Reproduce the generator experiment

Start with the repository's pinned PowerShell development environment and the required original model/reference assets. The commands below reproduce the **emitted generator library** for the November 19 exact-PCM candidate; a complete phone benchmark also requires the recorded fixture, diagnostic host, and authorized SM8550 device.

```powershell
git clone https://github.com/MansfieldPlumbing/Kokoroku.git
Set-Location Kokoroku

# Read project status without accessing the phone.
pwsh -NoProfile -File ./Invoke-KokoroDevelopment.ps1

# Run repository verification.
pwsh -NoProfile -File ./Invoke-KokoroDevelopment.ps1 Verify

# Reconstruct the exact-PCM experiment in a detached worktree.
New-Item -ItemType Directory -Path build -Force | Out-Null
$tools = (Resolve-Path tools/experiments/generator-throughput-20261119).Path
$tree  = Join-Path (Resolve-Path build) 'repro-front-pack'
& "$tools/New-ExperimentCheckout.ps1" -Variant section-front-pack -Destination $tree
& "$tools/Export-ExperimentGenerator.ps1" -Checkout $tree -OutputDirectory "$tree/build/emission"
```

The emitted library is `libkokoro_generator_tail_skel.so`. For the complete run procedure, including expected PCM SHA-256 and timing controls, follow [the experiment report](docs/results/generator-depth-first-throughput-sm8550-20261119.md). `Verify` is not a substitute for on-device qualification. Development/reference tooling may use additional dependencies; the **device generator** does not use PyTorch, QNN, or ONNX Runtime.

## Current research

**Qualified or demonstrated**

- Depth-first Hexagon generator with DSP-side harmonic source and exact integer-reference output.
- On-phone SM8550 benchmarking, matrix instruction observations, simulator comparisons, and byte-level correctness checks.
- A decoder path using bounded chunks and supplied AdaIN coefficients.
- PowerShell-authored ELF emission and hardware-specific scheduling experiments.

**Under development or not yet qualified**

- A procedural Student replacing stock front-end and potentially decoder computations.
- A fourth, weightless output phase, with procedural high-frequency air and 48 kHz realization.
- Native Opus output and its end-to-end DSP timing.
- A streamlined public build/distribution and broader device qualification.

The current **48 kHz FM-air examples are offline auditions**, derived from the measured 24 kHz baseband. They are *not* evidence that native 48 kHz generation or Opus encoding has already reached the reported DSP throughput.

## Repository map

| Location | Purpose |
| --- | --- |
| [`Invoke-KokoroDevelopment.ps1`](Invoke-KokoroDevelopment.ps1) | Main development, verification, emission, and device-run entry point |
| [`Invoke-HexagonDevelopment.ps1`](Invoke-HexagonDevelopment.ps1) | Hexagon instruction representation, encoding, packets, and ELF emission |
| [`src/jobs/Kokoro.Generator60x16Run.ps1`](src/jobs/Kokoro.Generator60x16Run.ps1) | Generator schedules, weights, buffers, and source/residual sections |
| [`src/jobs/Kokoro.DecoderRun16.ps1`](src/jobs/Kokoro.DecoderRun16.ps1) | DSP decoder |
| [`phonemizer/Invoke-EnglishPhonemizer.ps1`](phonemizer/Invoke-EnglishPhonemizer.ps1) | English phonemizer |
| [`student/Invoke-Student.ps1`](student/Invoke-Student.ps1) | Procedural Student research |
| [`tools/experiments/generator-throughput-20261119`](tools/experiments/generator-throughput-20261119) | Reconstructible optimization candidates and per-invocation timing |
| [`docs/results`](docs/results) | Measurements, failures, and hardware investigations |

## Upstream PSC integration

The [PSC integration roadmap](https://github.com/MansfieldPlumbing/PSC#integration-roadmap) coordinates extraction of reusable mechanisms, with Kokoroku retained as an independent numerical and hardware validation target.

- **D4 — Hexagon:** [instruction forms, encoding, packet grouping and ELF emission](Invoke-HexagonDevelopment.ps1). The catalog includes scalar, HVX and HMX forms; general duplex and extender coverage is not established. Acquisition must preserve emitted-byte parity and device results.
- **D5 — SIMD:** [offline numerical kernels](tools/Invoke-KokoroPrecomputedDecoder.ps1) contain typed Vector128, Vector256 and Vector512 operations, packing and parallel workers. The [ARM64 phone receipt](docs/results/frontend-phone-cpu-sm8550-20261027.md) records portable Vector128 acceleration; Vector256 was not hardware-accelerated on that runtime. These kernels are evidence for portable numerical operations, not a claim of a complete NEON or AVX instruction emitter.
- **X5 — Percepts:** [Providence.Field](student/Providence.Field.psm1) implements referent-bound observations, capability composition, withdrawal and restoration; [the compiled percept seed](student/seed/README.md) documents typed static graph realization and retained reference identity. Speech-specific controls, weights and generator schedules remain application-owned.
- **I4 — checkpoint intake:** model reading and weight preparation are candidates for format-independent intake and typed data realization.

These are acquisition candidates, not claims that PSC already contains the mechanisms. Preserve the existing exact-PCM and timing contracts when reconverging on shared implementations.

## Research integrity

Every throughput number needs a **device, input duration, timing boundary, implementation, and audio-quality contract**. Generator-only measurements cannot be ranked directly against full text-to-speech timings on other systems. A faster variant that changes the waveform is reported as such, not folded into the exact-PCM result.

Kokoroku is an independent project built around the [upstream Kokoro model](https://github.com/hexgrad/kokoro); it is not an official Qualcomm or Kokoro release. Hardware behavior attributed to HMX is derived from documented external measurements unless explicitly verified otherwise.
