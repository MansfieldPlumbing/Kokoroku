# One generator run per document: the lathe (plan, 2026-12-21)

Goal: text in bulk goes in, PCM comes out of **one generator run**, with no sentence delimiting, no per-passage
invocations and no stitching. End-to-end throughput should then be capped by the generator alone.

## Where we are

Main's document stream (`-DocumentStream`, 122.8x sustained on Alice chapter 1) already holds one FastRPC invocation
for a whole chapter. Inside it, the generator still restarts for every passage (`document_next` ->
`document_render` in `src/jobs/Kokoro.Generator60x16Run.ps1`): the harmonic source, both sections and the tail start
from zero history, run the passage's valid span and drain.

## What makes a passage a unit (the math to remove)

1. **Levels.** Each passage's AdaIN levels are a linear fit (`student/heart-levels.f32`, applied by
   `Set-OfflineGeneratorLevels` in `student/Invoke-HeartUtterance.ps1`) on six whole-passage totals: a constant, log
   length, 100/length, voiced fraction, mean pitch and pitch spread. Length enters only because Kokoro's AdaIN
   normalizes over the whole utterance. Measured from the fit itself, across 9,216 channels: going from 190 to 940
   ticks moves a channel's level by -1.0 to +0.6 dB (5th to 95th percentile); voiced fraction 0.4 to 0.8 by -1.4 to
   +1.1 dB; mean pitch 150 to 250 Hz by -1.3 to +1.4 dB. Length matters most for very short passages (the "Yes, of
   course" case in `student/HeartOnDevice.md`), which a stream no longer has.
   **Streaming form, tried on the phone (story ch1, 1 s windows against per-passage levels):** steady levels (one typical
   passage) put 60 of 637 seconds more than 3 dB quieter and two near -25 dB; the six features from the last 358 ticks
   put 22 of 637 more than 3 dB quieter (worst -17 dB); from the last 800 ticks, 81. The fit stands in for instance
   norm over the passage, and its length terms do not carry to a window. Per-passage levels stay (tagged by start
   tick) until the real running level below exists.

   **The running level the DSP needs (for the emitter's HVX plan).** At each AdaIN site, per channel: the mean and
   spread of the activation entering the norm, kept as running sums over a trailing window and updated once per tile
   (a reduction over the tile's frames: one add and one multiply-add per value), then gain = gamma / sqrt(var + eps)
   and bias = beta - mean * gain written where the host coefficients go today. That is 9,216 channels of state
   (about 74 KB at FP32 for two moments), a reduction pass over each site's input (on the order of 2 % of that site's
   convolution work at kernel 3, less at 7 and 11), and one rsqrt per channel per tile. It replaces the host's
   per-passage fit, so HostCoefficients becomes the starting state only. The window and its hold through pauses are
   set by listening, against per-passage levels on the same chapters.
   This is also the live volume normalization.
2. **Voice row by phoneme count.** `Invoke-KokorokuStages` takes the style row at index phoneme count - 1. A stream
   uses one row, or a slowly drifting one.
3. **Zero history per passage.** Convolution history, harmonic phase and noise restart at each passage. In a stream
   they carry across, so passage edges and their drains disappear.
4. **The 510-phoneme cap** on one front-end unit. The front end can keep units; the generator should not see them.

## What already exists

- **Spans with carry.** Depth-first span mode runs the generator in spans of `SpanTiles` tiles, each span carrying what
  later spans need. Uniform spans already run as a runtime loop (`body_span_uniform`, counter r16).
- **Bounded workspace.** `-WorkspaceWindows` keeps only a window of each handed-over tensor; proven PCM-identical on
  SM8550 in `generator-span-front-pieces-sm8550-20261028.md`.
- **Valid PCM spans and the document mailbox** from the document stream.

## What the shipping generator allows

The shipping export (`Export-ExperimentGenerator.ps1`: 56,521 frames, backward schedule, 120-tile spans, resident
sources) unrolls every span: built on the PC, `Layout.SpanLoop` is `{First 3, End 3}`, no loop, 596,670 steps. A
resident source's lockstep runs take their steps as constants, so the uniform-span loop never applies. An unbounded
loop therefore means a new emitter schedule, not a changed loop bound.

## The reference: full windows over one continuous stream (overlap-save)

Not the end state: each window would still start the generator cold, which the lathe removes. It is the reference
that carried state gives the same audio, and the PCM the persistent loop must reproduce.

The generator is a finite-reach convolutional network once its levels are constants, so a window's output away from
its edges depends only on input within its reach. Running full 942-tick windows over one continuous feature and pitch
stream, each overlapping the last by a halo, and keeping only each window's interior, gives the output of one unbroken
run, with no DSP change. Estimated reach (stock kernel sizes 3, 7, 11, dilations 1, 3, 5): about 75 ms at the
800 Hz stage plus 13 ms at the 4,800 Hz stage plus the transposed convolutions and the tail, so a halo near 0.1-0.2 s
each side against an 11.8 s window: under 3% recomputed. The phone test below measures it.

Three things are not local and need carrying:
1. **Harmonic phase.** The source's phase is cumulative (`src/kernels/Kokoro.HarmonicSource16.ps1`):
   `inc_m = (f0_m(Q16) * M) >> 24`, `P_k = sum_(m<=k) 300 inc_m`, Q32 turns, wrapping. A window starting at stream
   tick D must start at the stream's `P_D`. The input has no phase field, but the window's first ticks lie in the
   discarded halo: choose their f0 so that their `300 * sum inc` equals `P_D` mod 2^32. Every `P` is a multiple of 4,
   as is `300 * inc`, so an exact solution exists over a few ticks; the host searches it in integers. Their odd
   pitch affects only their own samples, inside the halo.
2. **Noise.** Counter-based per sample within a window (`x_k = seed xor ((2 i + k) * 0x9E3779B9)`), so a window's
   noise is not the stream's. It is noise: statistically the same, and the halo warms the convolutions. For exactness
   tests the input's noise scale is set to 0.
3. **Coefficients** (voice row and levels) switch at window boundaries instead of passage boundaries. With one voice
   row and slowly moving levels the step is small; gated by listening.

Throughput: windows are full, so calls per chapter fall from one per passage to about audio / (11.78 s - halo);
Alice chapter 1 (661 s) needs about 57 full windows against 64 passage windows today.

## Steps

0. **Phone test of the overlap-save equivalence** (noise scale 0, the assembly's fixed coefficients): window A over
   stream ticks [0, 942), window B over [471, 1413) with its first ticks set for phase. Their PCM over the shared
   region must agree sample for sample away from the edges; where agreement starts and ends measures the halo.

1. **The goal: a persistent span loop.** A new emitter schedule writes one generic 120-tile span: the resident
   sources' lockstep steps as register values, inputs and PCM as rings in the workspace windows, the noise counter and
   harmonic phase carried.  The uniform-span loop's end comes from a producer-published span count in the mailbox, and
   the loop waits when input is not yet there. Lead-in spans run once at stream start, drain spans once at the end.
   Workspace windows on, so memory does not grow with the document.
2. **Per-span coefficients.** Each span reads its AdaIN coefficient block from a ring the producer fills. The producer
   computes it from the fixed length term and the trailing pitch window.
3. **Producer.** The CPU workers concatenate front-end units into one feature, pitch and noise stream and publish
   span by span, with backpressure from the ring.
4. **PCM out per span**, played as it arrives (Subsystem's AAudio output has the backpressure we need).

## Gates

The audio will differ from today's per-passage references at passage edges and in level, so PCM identity with them
is no longer the gate. Instead:
- Step 1 alone, with per-passage coefficients still switched at the old boundaries and history reset, must reproduce
  today's document-stream PCM byte for byte. That isolates the restructuring.
- Then carried history and streaming levels: listening, plus loudness consistency (short-term loudness spread across
  a chapter) and continuity at former passage edges, against today's output.
- Throughput on Alice chapter 1 and randomly chosen chapters of a second long text, end to end from text.

## Progress (2026-12-21 evening)

- **The span loop covers the shipping configuration** (`aed363c`): resident sources take their lockstep steps at run
  time. A three-window export (169,561 frames) loops spans 2-5; looped and unrolled programs gave identical PCM on the
  OnePlus 11.
- **What still grows with the span index inside the loop** (three-window export with `-WorkspaceWindows`, every
  immediate the loop makes span-relative, by stride):

  | Stride per span | Immediates | What |
  | ---: | ---: | --- |
  | 393,216 B (12 x tiles) | 1 | `x`, the job input (r20) |
  | 2,949,120 B / 1,966,080 B | 360 / 60 | 256-channel source and section tensors that are not windowed, chiefly `Har256` |
  | 5,898,240 B (720 tiles) | 46 | `Har128` and `Main128.Final` (the tail's input), not windowed |
  | 230,400 B | 45 | PCM out (r23) |
  | 30, 180 | 5 | step counters (r15, r17, r19) |

  The harmonic source runs once for the whole window **before** the spans (`Har256`, `Har128`: "harmonic source
  (before the spans)"), so its output cannot be windowed. Every other handed-over tensor is already windowed.

## Progress (2026-12-22)

- **Every handed-over tensor is windowed** with `-SpanSource -WorkspaceWindows`: the span loop with windows
  (`3ed5ad3`), `Har256` (`cb3262e`), `har60`/`Har128` written by the source's span pieces (`cf0eba8`) and the tail's
  input (`c63058b`). Each step gave the three-window export's PCM `8EEC7D8C...` on the OnePlus 11, and the default
  and unwindowed builds stayed byte-identical. The wait limit (`-SpinLimitMs 1000`) works with windows.
- **DSP workspace against length** (output workspace, all windows on against none): 62.3 against 312.1 MiB at 3
  windows, 64.0 against 603.5 at 6, 67.2 against 1186.3 at 12. What still grows, about 0.55 MiB a window, is the PCM;
  the job input (field, pitch, noise) grows from 4.4 to 17.6 MiB. Those are the rings.

### Ring design (step 3 below)

- **One slot per span, R slots (R a power of two).** The producer writes each span's whole input into slot
  k mod R, halo included (the field's tiles [D0 - 1, D1 + 1), the pitch frames and noise blocks its source piece reads),
  so the DSP never reads across a slot edge; the overlap is written twice, by the producer, which is cheap.
- **Ring immediates are tagged at emission** (slot base, slot bytes, R). The span loop's rewriter turns a tagged
  immediate into base + (r16 & (R - 1)) * slot bytes instead of base + r16 * stride; spans outside the loop take
  their slot directly. Nothing else in the span changes, so the lockstep bodies stay identical.
- **PCM the same way:** the tail writes span k's samples into PCM slot k mod R.
- **Mailbox words, per stream:** produced span count (written by the host), done span count (written by the DSP after
  a span's PCM is cleaned to memory), consumed span count (host), and the end span (host, -1 until known). Before span
  k the DSP waits for produced > k and consumed > k - R; the host waits for done > k - R before refilling slot k mod R.
  Today's per-passage mailbox already polls with `dcinva`; these are four more words in the same 128-byte header.
- **The loop end** comes from the end span: the generic span checks it and leaves the loop for the drain spans.

## Next steps, in order

1. Harmonic source per span: run the chunked source inside each span over the span's own samples, its phase carried
   from span to span (the chunked source already carries `P` between chunks), and window `Har256`/`Har128`.
2. Window `Main128.Final` for the tail.
3. Rings for `x` and PCM: the span-relative base + r16 * stride becomes base + (r16 mod ring) * stride, with the
   producer writing a halo copy at the ring's wrap.
4. Loop end from the producer through the mailbox; silence padding flushes the last 0.2 s.
Each step keeps the three-window export's PCM (`8EEC7D8C...` on its fixed test input) until step 1 changes noise
or phase handling, where the overlap result is the reference.
