# Two overlapping generator windows agree sample for sample, SM8550 (2026-12-21)

The reference for the lathe (`generator-lathe-plan-20261221.md`): does the generator, fed one continuous feature and
pitch stream, give the same samples whichever window computes them, once each sample is far enough from the window's
edges and the harmonic phase is carried?

## Method

- Stream: the first two passages of Alice chapter 1 through Kokoroku main's front end (Preferred composition, built
  today), their fields and pitch concatenated: 1,678 ticks at 80 Hz.
- Window A: stream ticks [0, 942). Window B: ticks [471, 1413), its first six ticks' pitch replaced so that
  `300 * sum inc` over them equals the stream's harmonic phase there, exactly, mod 2^32 (300, 300, 300, 300, 80.2 and
  488.9 Hz). Window B0: B without the phase fix, as a control.
- Noise scale 0 in all three (seed 1), so the windows differ only by where they start.
- Generator: `android-reference/resources` (the resident generator, its own fixed coefficients), one run each,
  silent, OnePlus 11. PCM compared over the shared 141,300 samples (5.89 s).

## Results

| Window | PCM SHA-256 | Samples that differ from A in the overlap | Identical span |
| --- | --- | ---: | --- |
| A | `DAE357316FA6A35D...` | | |
| B (phase carried) | `DD6E65EB1504B8C5...` | 6,868 | from 0.200 s after B starts to 0.134 s before A ends: 5.55 s, every sample |
| B0 (no phase fix) | `CC0E6FFDB1989C9E...` | 124,795 | none worth the name (up to 23,000 apart) |

With the phase carried, every sample between the two margins is bit-identical. The left margin includes the six
phase ticks (75 ms); the right margin is the generator's lookahead. Without the phase fix the windows disagree
everywhere: the harmonic phase is the one piece of state that is not local.

## What it means

The integer generator is local: a sample depends on input within about 0.13 s after it and 0.2 s before it
(including the phase ticks), plus the cumulative harmonic phase. So a generator that never restarts, carrying its
convolution history and phase from span to span, will produce exactly these samples, and these windows are the PCM
that persistent loop must reproduce.
