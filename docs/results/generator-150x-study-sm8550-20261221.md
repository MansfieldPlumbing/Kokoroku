# Toward 150x on SM8550: where today's generator spends its time

A study of the production `section-rounded-high` generator. Nothing in it was changed. The question was what
stands between today's 108x end to end and 150x, with identical PCM.

## Baseline, rebuilt and measured on 2026-12-21

The generator was rebuilt from its recipe (commit `1ebca4f` and the eleven patches up to `section-rounded-high` in
`tools/experiments/generator-throughput-20261119`), in a plain folder rather than a worktree. The library hash
reproduced: `8BB0ABBB01F12849DCDD158158EEC3C3FC54FF0D66108F721CBB047F592E63C3`.

On the lighthouse fixture (11.775 s, 282,600 samples) it ran at a warm median of **91.970 ms** over 13 runs. Every run
returned the expected PCM `44064819B5BC7F2FF04F481A4CB0CD39A563679ED1D8B9CCAAEE3FACE8CD87B1`, and startup was restored.

End to end, phone-prepared Alice chapter 1 (64 passages, 661.6 s) took 6,151 ms at 108x after commit `33b3bf9`.
That is 64 calls at 91.8 ms (5,875 ms) plus **276 ms** outside the generator, which is now the only preparation left
on the critical path.

## Profile of today's generator

The same recipe with `-ProfileTiming` (library `41B8FD2E…`, 97.347 ms because the marks cost time) returned the
expected PCM. The intervals were read with `Read-ExperimentGeneratorTiming.ps1`. Receipts are in
`Kokoroku-Heart-release-assets/hexagon-sound/study/`.

| Stage, on the controller | ms |
| --- | ---: |
| Harmonic source | 6.07 |
| Harmonic layout | 1.13 |
| 256-channel front | 1.67 |
| 256-channel main section, chunked | 35.76 |
| 128-channel main and both source sections, lockstep | 45.76 |
| Tail (conv_post, inverse transform, PCM) | 6.19 |

**Lockstep section (45.76 ms).** Each of the four workers is busy about 93% of the time:

| Per worker | ms |
| --- | ---: |
| AdaIN/Snake fill | 23.5–24.3 |
| Combine | 7.7–8.0 |
| Matrix unit held | 6.6 |
| Waiting for the matrix lock | 1.3–2.0 |
| Mean and output | 1.0 |
| Input DMA | 0.8 |
| Waiting for a neighbour | 0.5–0.6 |

The matrix unit is held 26.4 ms of the section's 45.76 ms, about 58%. The section is bound by vector work, mostly the
fill, not by the matrix unit.

**Chunked 256-channel section (35.76 ms).** The controller's marks are HMX convolution 17.91 ms, combine 7.11, fill
5.68, DMA 6.11, sync 1.02 and tile fix 1.01. Their sum is about the stage's length, so these run largely one after
another. The matrix unit waits while the vector threads fill and combine, and the vector threads wait while it runs.

**Floors.** The matrix unit is held about 44 ms per full window in total (26.4 + 17.9). Vector work is about 183
thread-milliseconds, so about 46 ms on four threads. A schedule that kept both busy could not go below roughly 50 ms
per full window.

## The least computation for N samples

Every convolution reads only rows at or before its output, and the AdaIN coefficients are supplied, not measured over
the utterance. The samples a passage needs therefore do not depend on anything after them in the window. Stopping
after the last needed output tile, plus the drain that each residual pair's one-tile lag and the tail's overlap
require, gives the same valid PCM.

Today every call computes all 1,767 output tiles. Alice fills 87.8% of what it pays for, and Voyage 56.4%.

## Experiments, ranked

The savings in rows 2 to 5 are per full window and add. Row 1 multiplies all of them by the share of the window that a
passage fills, so it is not added to them.

| # | Experiment | Recoverable | Evidence | Complexity | Confidence |
| --- | --- | --- | --- | --- | --- |
| 1 | **Stop after the last needed tile.** Cheapest form: emit the same recipe at a few window lengths (the `Frames` option) and pick the shortest that holds each passage. Full form: read the tile count at run time | Alice 12%, about 11 ms a call on average. Voyage 44%, about 40 ms | Causality above; work is linear in tiles | Low for the ladder of lengths; high for run time, because `RuntimeFrames` refuses Whole, Source, Front and Tail today | High |
| 2 | **Overlap matrix and vector work in the chunked 256-channel section**, filling and combining block j+1 while HMX runs block j, as lockstep does | 6 to 10 ms, against a ceiling near 15 | The profile: its parts add up to its length | High: double-buffered 256-channel activations inside a VTCM budget already at 7.6 MiB | Medium |
| 3 | **One traversal for combine and the next fill.** Combine writes x and the fill reads it straight back. x must still be stored for the next residual, so only the read and one loop are saved | 2 to 4 ms in lockstep | Fill and combine together are 32 ms a worker, and lockstep is vector-bound | Medium | Medium-low |
| 4 | **Spread the harmonic source, its layout and the tail over the vector threads**, or overlap them with the front, if they run on the controller alone today (not yet checked) | 3 to 5 ms | 13.4 ms of serial controller stages | Medium | Low until checked |
| 5 | **Span-boundary state saves** (6.21 ms inside the stages): skip saves whose state stays live | 1 to 2 ms | Boundary marks | Medium | Low |

Excluded: moving AdaIN and Snake into HMX's output tables (`hmx-snake-pieces-sm8550-20261115.md`). It would remove most
of the fill, but it replaces the arithmetic with FP16 scales and a trapezoid, which is not the approved PCM.

## Budgets for Alice

Alice chapter 1 is 661.6 s of audio, with 276 ms outside the generator. The table gives the average generator call
needed per full 11.775 s window. "With 1" assumes experiment 1 at Alice's 87.8% fill.

| Target | Total | Generator call, without 1 | Generator call, with 1 |
| --- | ---: | ---: | ---: |
| 108x, today | 6.151 s | 91.8 ms | — |
| 125x | 5.293 s | 78.4 ms | 89.3 ms |
| 150x | 4.411 s | 64.6 ms | 73.6 ms |
| 175x | 3.781 s | 54.8 ms | 62.4 ms |
| 200x | 3.308 s | 47.4 ms | 54.0 ms |

- **125x:** experiment 1 alone gets there (about 122x), or experiments 2 and 3.
- **150x:** experiment 1 plus about 18 ms from 2 to 5. That is their combined midpoint, so 150x is reachable but not
  certain.
- **175x:** needs matrix and vector work overlapped almost everywhere.
- **200x:** sits at the floor estimated above.

## What still holds from November

- The micro-changes (hardware loops, packet packing, ring parity, one publication fence) are already in
  `section-rounded-high`. Each was worth 0.3 to 3 ms. Repeating that style of work will not find 18 ms.
- The direct-source runs at 128.63x bypassed learned residuals and changed the PCM. They bound what the source
  sections cost, but they don't qualify.
- The 19 November handoff trace (49.4 µs between matrix calls, 73% of it fill) was of the exact generator. Today's
  profile shows the same thing in the lockstep section: fill, not the matrix unit, sets the pace.
- Moving the per-tile PCM pack onto the workers saved 3.5 ms. It is in today's generator.
