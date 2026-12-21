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
   **Streaming form:** a fixed length term, and voicing and pitch statistics from a trailing window, updated per span.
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

## Steps

1. **Unbounded span loop.** The uniform-span loop's end comes from a producer-published span count in the mailbox, and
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
