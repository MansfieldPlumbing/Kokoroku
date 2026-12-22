# One stream: the contract between the front end and the generator

December 21, 2026. Status: agreed shape, not built yet. Companion to `generator-lathe-plan-20261221.md`.

A chapter, or a whole book, is one stream with a start and an end. Nothing behind the front end starts, stops,
refills or resets on a sentence, a passage or a pause. Sentences and pauses still shape prosody inside the
front end; they reach the generator only as the values of ticks.

## Units

- A **tick** is 1/80 s. The front end speaks in ticks. The generator turns each tick into 300 samples at 24 kHz.
- A **span** is the generator's unit of work, about a third of today's 11.8 s window. Spans are internal to the
  generator; the front end never needs to align to them.

## What the front end emits, per tick, in order

1. The acoustic field: 512 channels, FP16, channel-major within a span slot (the layout `PackHeart` writes today).
2. f0 as Q16 Hz (int32). Unvoiced ticks carry 0.
3. A voicing flag (derived from f0 today; kept explicit so levels need no guess).

Once a tick is emitted it is final. The front end may look ahead as far as it likes before emitting (a phrase, a
sentence, a speaker turn) but it never revises a tick it has handed over, and ticks arrive strictly in order.
Pauses are ticks like any other: a rest of 450 ms is 36 silent ticks, not a gap in the stream.

The front end's own models (the field step works on at most 510 sounds) are the front end's business. If it
works in chunks, its joins must be invisible in the ticks it emits, by the same overlap rule as below.

## How far ahead the generator needs ticks

Measured on the phone (`generator-overlap-equivalence-sm8550-20261221.md`): a window's output agrees exactly with
the stream's from 0.200 s after its start to 0.134 s before its end. So the generator sees about **16 ticks back
and 11 ticks ahead** of any sample. Output up to tick *t* is final once ticks through *t* + 11 have arrived. The
looking back is carried inside the generator's loop; the front end never resends ticks.

## State: who carries what

| State | Carried by | Notes |
| --- | --- | --- |
| Harmonic phase (per harmonic, Q32) | Generator | Built: the source runs span by span with its phase carried (6287bf1). |
| Noise counter | Generator | One sample counter for the whole stream; one seed per stream. |
| Convolution and section history | Generator | Lives in the span loop; never zeroed mid-stream. |
| Decoder levels | Nobody | Constants of the voice, see below. |
| Running levels (AdaIN) | Front end computes, generator applies | The running level below. Replaces today's six whole-passage totals. |
| Voice row | Front end | Fixed for a speaker, not chosen by passage length. It may change at any tick (see below). |
| Prosody context (sentence, phrase, speaker) | Front end | Never crosses to the generator except as tick values. |

## The decoder's levels are steady

The front end's field decoder levels ten layers. It does not use the running level below, which was measured on it and does not fit:
those layers were made with silences counted in (`front-end-stream-20261221.md`). It uses the voice's typical levels, which never
change. They carry no state, so nothing about them crosses a cut, a span or a pause. Built as `Field Streaming`; the whole-passage
way stays as `Field Balanced`, the default until Scott changes it.

## The generator's running level

The generator's AdaIN levels use a running level:

- Per channel, a running **mean and spread** (variance) of the channel's value, updated tick by tick.
- **Only voiced ticks update it.** Unvoiced and silent ticks leave it exactly where it was, so a long rest, a
  speaker change pause or a run of consonants does not drag the level toward silence. It holds; it does not decay.
- The update is exponential with one **time constant, in seconds of voiced speech** (not ticks of wall clock, and
  not frames of either side's own grid), set once by listening. A starting point is 3 s, about a long sentence.
- It **starts** from the voice row's own defaults (the constants the passage fit has today at a typical length),
  so the first sentence sounds as it does now.
- It is **causal**: it looks only backward. Look-ahead belongs to prosody, not to levels.
- The generator receives it as one level packet per span (eased across the span).

Changing from whole-passage levels to this one changes the sound slightly. The bit-identical speedups land
first; this goes in behind a switch, and Scott listens before it becomes the default.

## The voice travels with the stream (design only, not built)

The voice is a property of ticks, not of the stream: Heart can hand one word to Adam and take it back without the
generator stopping. Every voice shares the generator's weights; a voice is its style row. So a switch changes:

- **The voice row**, which feeds the front end's prosody (timing, pitch, field) and the generator's AdaIN
  coefficients. The front end marks the tick where the new voice starts; its prosody for that word is the new
  voice's own.
- **The generator's coefficients** (the AdaIN gains and biases computed on the host from the row). These become a
  packet with a starting tick, not a per-passage constant.
- **The running level**: each voice keeps its own, and a voice that comes back resumes where it left off, so
  Heart after Adam's word sounds like Heart before it.

What carries straight through a switch: harmonic phase, the noise counter, and the loop's history. The waveform
stays continuous; only its colour changes.

Where it can switch cleanly: at any tick, but best at a silent tick or a stop consonant's closure, where nothing
is sounding. The generator blends old and new coefficients over a few ticks (about 25 ms) starting at the marked
tick, so a switch mid-span needs coefficients applied per tile rather than per span. Until that exists, a switch
takes effect at the next span start, which is fine for a speaker turn but too coarse for one word.

## Backpressure

- Input is a ring of span slots in shared memory. The front end fills the next free slot and posts its sequence
  number to the mailbox; the generator posts each slot it has consumed. A full ring blocks the front end; an
  empty ring makes the generator wait. Neither side drops, pads or restarts.
- Output PCM is a ring the same way; the player or file writer frees slots.
- The ring depth is sized from the profile: enough slots that the front end's slowest stretch (the first
  passage, a long sentence) never drains it. The DSP never waits on input after start-up when the front end is
  faster than the generator on average.

## Start and end

- **Start**: the stream opens with 16 silent ticks (the generator's look-back), so the first spoken tick sees
  the same context as any other. Levels start from the voice row's own defaults.
- **End**: the front end posts the stream's final tick count. The generator pads with silent ticks to cover its
  11-tick look-ahead and the rest of its last span, runs out, and reports the exact sample count to keep. The
  writer trims to it.
- A stream may also be cancelled; the generator then stops at its next span start.

## Order of removal (what still depends on passages today)

1. Harmonic phase: done (span by span, carried).
2. Windowed tensors inside the loop, then input and PCM rings, then the loop's end from the mailbox.
3. Noise counter and seed carried across the stream.
4. Levels from the trailing voiced window, sent per span.
5. Voice row by speaker, not by sound count.
6. The 510-sound cap leaves the contract: the front end chunks internally with invisible joins.
