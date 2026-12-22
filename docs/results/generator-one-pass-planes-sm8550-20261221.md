# Half of every HMX input was padding, SM8550, 2026-12-21

## Where a window's time goes

Counters on the pipelined-fill build (`section-pipelined-fill`, library `90102A9A…`), full 11.775 s window, 91 ms with
the counters on:

| Part | Length | HMX held | HMX waits for |
| --- | ---: | ---: | --- |
| 128-channel main and both source sections, lockstep | 42.8 ms | 26.6 ms | the four HVX threads, all filling or combining |
| 256-channel main section, chunked | 34.2 ms | 17.9 ms | HVX fill and combine, about 12 ms, run in turn with HMX |
| Harmonic source and layout, front, tail | 14.8 ms | not separated | mostly HVX and scalar stages |

HMX is held for about 44 of 91 ms. All DMA waiting is 6.0 ms. The 256-channel main section reloads its weights every
four tiles, 647 MB a window; one full set is 8.3 MB, more than VTCM holds. The other sections keep theirs resident.

## The padding positions compute

A 2 KB byte crouton has 64 positions per channel. The generator puts one 32-row byte plane in the odd bytes and leaves
the even bytes constant. Four bare convolutions (128 channels, 8 tiles, random data, 3 runs each, checked on the PC
against exact integer arithmetic) show what the even bytes can do:

| Input | Kernel, dilation | Wrong output bytes | Median ticks (19.2 MHz) |
| --- | --- | ---: | ---: |
| An independent second signal in the even bytes | 3, 1 | 0 of 65,536 | 41 |
| same | 11, 5 | 0 of 65,536 | 123 |
| 64 consecutive rows, row r at vector r/4, byte r mod 4 | 3, 1 | 0 of 65,536 | 41 |
| same | 11, 5 | 0 of 65,536 | 120 |

In October the same shapes with 8 tiles and constant even bytes took 42 and 115 ticks
(`hmx-conv-device-sm8550-20261006.md`).

## Both byte planes in one pass

`section-one-pass-planes` (parent `section-pipelined-fill`) uses this in the 256-channel main section, which convolves
a high and a low byte plane with the same weights. Its fill stores the 16-bit value with the sign bit flipped, so the
high byte is odd and the low byte even. One accumulation then serves both groups. Four stores read it out, each with
its own table, and the combine takes the second group from the even bytes. The arithmetic, tables, weights and
schedule are unchanged. The low plane's store and history copies are gone.

It needs one HMX form the encoder did not have, `mxmem(Rs,Rt):after:retain.ub = acc`. It was derived from the
`:after.ub` and `:after:retain:sat.ub` encodings, and no assembler has checked it; the evidence is the exact PCM.

One full window, 9 silent runs each, with counters. All 18 runs gave the same PCM (`44064819…`):

| Build | Library | Median | 256 section | HMX in it |
| --- | --- | ---: | ---: | ---: |
| `section-pipelined-fill` | `90102A9A…` | 90.58 ms | 34.2 ms | 17.9 ms |
| `section-one-pass-planes` | `B9469F78…` | **84.94 ms** | 28.3 ms | 12.5 ms |

The section columns are from one captured run per build.

Story chapter 1 as a document stream (571.4 s, five workers, one invocation, silent), both with PCM `456A288A7F969A6C…`:

| Build | Library | Warm passes | Real time |
| --- | --- | ---: | ---: |
| Pipelined fill | `3ECFFE0F…` | 4,844 and 4,946 ms | 118.0x and 115.5x |
| One pass | `08FD56E3…` | 4,761 and 4,691 ms | 120.0x and 121.8x |

Two warm passes each, so the chapter gain is only roughly known, about 3%. The document-stream builds carry the same
changes on top of the uncommitted stream port of the pipelined build. The patch here is for the plain build.

HMX time did not halve because the stores did not: they are now a larger share of each call.

Reproduce: `New-ExperimentCheckout.ps1 -Variant section-one-pass-planes`, then `Export-ExperimentGenerator.ps1 -OnePass`.
The option is off by default.

## The 128-channel sections' constant group

`section-constant-group` (parent `section-one-pass-planes`, option `-FoldGroups`, off by default). These sections have no
low input plane, so their second accumulator group is one constant per channel. The convolution no longer stores it, and
the combine adds it from the stage's record instead of loading two planes. The payload's tables must hold the constants:
`Convert-KokoroFoldedTables` (`src/jobs/Kokoro.FoldedTables.ps1` in the patch) writes them from the export's
`folded-tables.json`. `Invoke-HeartUtterance.ps1` accepts those tables by hash.

**Adding the constant to the first group's bias instead was not exact.** The phone's PCM check rejected that build. The
likely cause: it moves the point where the first window clips, and the low byte wraps there. The saturating add in the
combine keeps the original order, and that build is exact.

One full window, 9 silent runs each, with counters, all with PCM `44064819…`:

| Build | Library | Median |
| --- | --- | ---: |
| `section-one-pass-planes`, from above | `B9469F78…` | 84.94 ms |
| **`section-constant-group`** | `2F59E577…` | **82.27 ms** |
| The same with `section-branch-brigade` | `EF354E94…` | 83.18 ms |

Story chapter 1, two warm passes a run, all with PCM `456A288A7F969A6C…`: 4,731 and 4,930 ms, against 4,882, 4,942, 4,890
and 4,913 ms for the one-pass build run before and after it. The gain is smaller than the spread between passes.

The timed libraries came from the document-stream copy of the generator. The recorded chain gives the same code except
for ten words near the entry point, and the same ten differ for the one-pass build.

**The branch brigade does not help here.** HMX and the workers overlap, but waiting on DMA grows from 5.9 to 8.9 ms and
the 256-channel section stays at 28.7 ms. Its weight traffic, 647 MB a window, is now the limit.

## Loading the 256-channel weights fewer times (on paper, nothing built)

Every block runs all six stages, so it streams all 18 weight sets, 8,257,536 bytes, and a set serves only one block. A
window has 78 blocks of 4 tiles. In one-pass mode three buffers are larger than the schedule needs:

- The low-byte convolution inputs and history are never read.
- A stage buffer is read only by the next fill of the same block, so one buffer of one block per branch can serve all
  three pairs. Today it is three rings of two blocks.
- A level is read back one tile, so it needs a block plus one tile, not two blocks. That means carrying one tile per
  level instead of ring addressing.

VTCM bytes, against the 7,602,176 granted:

| | 4 tiles, now | 4 tiles, kernel 3 resident | 8 tiles | 8 tiles, kernel 3 resident |
| --- | ---: | ---: | ---: | ---: |
| HMX output planes | 786,432 | 786,432 | 1,048,576 | 1,048,576 |
| Convolution inputs | 589,824 | 294,912 | 491,520 | 491,520 |
| Saved history | 1,179,648 | 589,824 | 589,824 | 589,824 |
| Input ring | 131,072 | 131,072 | 262,144 | 262,144 |
| Level rings | 1,179,648 | 1,179,648 | 1,327,104 | 1,327,104 |
| Stage buffer | 1,179,648 | 196,608 | 393,216 | 393,216 |
| Mean | 65,536 | 65,536 | 131,072 | 131,072 |
| K/M/S, moments, alignment (rounded up) | 131,072 | 131,072 | 131,072 | 131,072 |
| Records | 589,824 | 589,824 | 589,824 | 589,824 |
| Weights | 1,376,256 | 2,359,296 | 1,376,256 | 2,359,296 |
| **Total** | 7,208,960 | 6,324,224 | 6,340,608 | 7,323,648 |
| **Weights moved per window** | 644 MB | 563 MB | 322 MB | 287 MB |

- The 4-tile resident column keeps the level rings. The 8-tile columns hold planes for two branches at a time, which
  needs the brigade's order: a branch is combined while the next one convolves. Two branches of 8 tiles are exactly
  1 MiB, the limit the layout enforces for planes.
- The resident columns assume kernel 3 is loaded once per span, nine spans a window. Page placement is not checked: HMX
  reads may not cross a VTCM page, and the last column leaves only 278,528 bytes.
- **A smaller weight format is not a candidate.** Weights are already one byte. Fewer bits would change the audio.
- **Work order.** The generator stays depth-first and keeps its arithmetic. A block becomes 256 rows instead of 128.

**Recommendation: 8 tiles with the brigade first,** then kernel 3 resident if it places. Halving the weight traffic is
the larger step, and the brigade's gain was lost to exactly that wait. HMX itself is 12.5 ms of the section's 28.3 ms, so
that is the floor for this step. The test: identical PCM, and DMA waiting clearly under today's 5.9 ms.

## The 128-channel sections: 64 rows per crouton, or a thread of its own for HMX (on paper, nothing built)

Per worker, from the captured run of `section-constant-group` (library `2F59E577…`), whose lockstep parts take 37.3 ms.
The columns are the mean of the four workers:

| Fill | Combine | Holding HMX | Waiting for HMX | Waiting for a neighbour | Mean, output and input transfers |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 20.4 ms | 5.9 ms | 5.9 ms | 1.6 ms | 0.5 ms | 1.8 ms |

The vector units set the pace here, not HMX. While a worker issues its convolutions, its own vector context does nothing.

| Change | Most it can save | Why |
| --- | ---: | --- |
| 64 rows per crouton | about 4.5 ms | Halves the 5.9 ms and removes the 1.6 ms, at best |
| A fifth thread that only issues HMX, four vector workers | about 9 ms | A worker keeps only its 28.1 ms of fill, combine and transfers. HMX, 23.6 ms in all, fits beside them |
| Both | about 9 ms | The four workers are the limit either way, until the fill gets faster |

These are ceilings, not forecasts. They leave out handover costs and any slowdown from a fifth running thread.

`generator-150x-study-sm8550-20261221.md` ruled out a dedicated matrix thread because the chip has four HVX contexts. That
holds for three vector workers plus one matrix thread. It does not cover a fifth thread, which would need no HVX context:
the V73 HVX manual allows more hardware threads than vector contexts. **The phone reports six hardware threads**
(`qurt_sysenv_get_max_hw_threads`, read twice, return code 0), so two are spare. An HMX thread needs no HVX context:
`hmx-hardware-lock-20260923.md` took the matrix lock and ran an HMX instruction on this phone after releasing HVX.

A worker would also need another tile to work on while HMX has its last one, so more tiles in flight and more VTCM.

### The fifth thread with handover costs (a simulation, not a measurement)

A small event model of the lockstep parts, fed the measured times above: per tile and stage, 5.33 µs of fill, 1.54 µs of
combine and 1.54 µs of HMX. A convolution waits for the fills of its own tile and the two before it. The source sections
are counted as equivalent main tiles. The model puts today's order at 34.2 ms against 37.3 ms measured, so read the
differences, not the totals.

| Order | Tiles in flight | Lockstep parts, modelled |
| --- | ---: | ---: |
| Today: each worker issues its own HMX | 4 | 34.2 ms |
| Fifth thread | 4 | 35.7 ms |
| Fifth thread | 5 | 29.8 ms |
| Fifth thread | 8 | 29.5 ms |
| Today's order, faster fill (below) | 4 | 31.5 ms |
| Fifth thread, faster fill | 6 | 26.9 ms |

The fifth-thread rows charge 0.1 µs per handover and slow the vector work by 3%.

- **It needs at least one spare tile.** With four tiles in flight it is slower than today. Five give nearly all of the gain.
- **Handovers are cheap at this size.** Doubling them to 0.2 µs costs about 0.5 ms with five tiles in flight.
- **About 4 to 5 ms a window is a fairer expectation than the 9 ms ceiling.**
- **The 3% is a guess** from the October thread test (`generator60x-hvx-threads-sm8550-20261007.md`): allowing for its uneven
  split of 18 tiles, each context ran at about 88% of its single-thread speed with three running and 86% with four.
- **Not worked out: VTCM for the extra tiles**, and ring slots when tiles no longer belong to fixed threads.

### Why the fill is slow

- **It is limited by the multipliers.** One row pair takes 13 multiplies, and each uses both multiply units, so 13 packets
  is the minimum for this arithmetic. Changing the arithmetic would change the audio.
- **The generator uses about 17:** 271 packets for the 16 row pairs of one channel block, setup included.
- **Each packet costs about 2.4 cycles,** from the measured fill time at about 1.48 GHz, against 2 for a thread that issues
  without stalls.
- **PSC's packet scheduler already reaches 14** on a close relative of this kernel, in its own test, with no packet
  asking for more units than exist. Production packets do not all meet that rule.
- **The gain survives only if the loop does not restart.** A pipeline of 14 packets takes about 40 packets to start and drain.
  Spread over 16 row pairs, that uses up the whole gain. Reading the channel constants from memory as temporary operands
  would let one loop run through all four channel blocks. PSC's scheduler fits this kernel that way (42 operations, a row
  pair every 14 packets), and its independent replay agrees: 16.6 packets a row pair over 16, **14.7 over a tile's 64**, no
  oversubscribed packet and no early read. **It has been built, and it has no phone result: see the hang below.**
- **Worth about 2.7 ms in the lockstep parts,** by the same model, if the cycles per packet hold.

**Order of work:** the fill first, since it helps either way and needs no new threads or VTCM. Then the fifth thread, if the
phone reports a spare one. The 64-row version adds almost nothing on top of the two.

## Blocks of 8 tiles in the 256 section, 2026-12-21

`section-tall-blocks` (parent `section-constant-group`, `-TallBlocks`) works the 256-channel main section in blocks of
8 tiles instead of 4, so each branch's weights are loaded half as often. It uses fixed slots instead of rings, one stage
buffer per branch and two alternating HMX output slots. It includes the branch brigade. The order stays depth-first, and
VTCM is unchanged at 7,602,176 bytes.

Full window, counters on, 9 runs a row, every run's PCM `44064819`:

| Run order | `section-constant-group` | 8-tile blocks |
| --- | ---: | ---: |
| parent first | 83.36 ms | 79.55 ms |
| 8-tile first | 82.98 ms | **79.59 ms** |

**About 3.6 ms a window.** It comes from the 256 section: 28.2 to 25.2 ms (`Stage.Res256_0`, last run of each).
The 128 section did not get faster (39.5 and 40.2 ms). Off by default.

**Not measured:** the story chapter end to end, and the never-ending stream. Without resident source sections, the span
loop repeats with the same first and last span as before (checked on the PC). It still needs that check with resident
sources.

## The continuous fill hung the phone, 2026-12-21

The first run of the continuous fill never returned. After it, every full generator run hung too, including the parent
build that had passed two minutes earlier. A trivial DSP job still worked. Force-stopping the app did not help; restarting
the phone did.

**The likely cause is a load in the wrong slot.** Run by itself on one thread, without HMX and without waits, the fill hung
again. In that library 616 of its 1,231 packets with a vector load or store had a lone vector load in slot 1 and an ordinary
instruction in slot 0. Table 5-5 of the V73 HVX manual lists a lone load only in slot 0, and says an unlisted combination
raises an exception. An earlier version of this page said every packet had a legal slot order. That was wrong: the check
allowed a load in either slot. Libraries that had run correctly have no such packet.

**With those 616 loads moved to slot 0** and nothing else changed, the fill ran by itself: 128 and 256 channels, every byte
equal to today's fill, nothing written outside its tile. The faulty one was not run again, so this is strong evidence, not
proof. PSC's scheduler and its replay now apply the rule: a packet's only load or store takes slot 0.

## The shorter fill is exact but not faster, 2026-12-22

The 12-packet fill, corrected, is exact by itself and inside the generator (8-tile configuration, timing profile, 1-second
wait limit, 9 runs each, PCM `44064819` in all 36):

| Order | Fill | Median region |
| --- | --- | ---: |
| 1 | 12-packet | 81.34 ms |
| 2 | today's | 80.73 ms |
| 3 | today's | 80.41 ms |
| 4 | 12-packet | 81.49 ms |

**Why:** each fill alone, 128 channels, everything in VTCM. Cycles for each row pair, one run:

| Fill | HVX packets | 1 thread | 2 threads | 4 threads | VTCM stall, 1 / 4 threads |
| --- | ---: | ---: | ---: | ---: | ---: |
| today's | 15.2 | 37.5 | 36.6 | 37.2 | 0.5 / 0.6 |
| 14-packet | 14.6 | 44.4 | 39.3 | 44.5 | 4.5 / 6.5 |
| 12-packet | 12.6 | 40.5 | 36.0 | 39.1 | 4.8 / 5.8 |
| 12-packet, constant loads removed (timing only) | 12.6 | 37.6 | 33.0 | 33.7 | 0.2 / 0.2 |
| 12-packet, results read a packet later | 12.9 | 40.9 | 35.4 | 41.0 | 4.2 / 6.6 |
| 12-packet, at most 3 instructions a packet | 14.6 | 44.5 | 38.2 | 41.3 | 4.0 / 4.9 |

A second pass with other counters gave 1-thread figures 3 to 6 cycles lower for the new fills, so that column is rough.

- **Threads do not slow each other down** in today's fill: 37 cycles on one thread or four.
- **The new fill loses its gain to memory.** It reads eight constant vectors from VTCM in every row pair; today's keeps them
  in registers for 16 row pairs.
- **A packet costs about 2 cycles on its thread, plus stalls** (inferred from these rows). The counters leave 2 to 4 cycles a
  row pair unexplained.

## Loading the constants once: 4.1 ms a window, 2026-12-22

The eight constant loads a row pair read only three vectors: K twice, M twice, S four times. Two versions that load less,
in the same test (range over two passes with different counters):

| Fill | HVX packets | Constant loads | 2 threads | 4 threads |
| --- | ---: | ---: | ---: | ---: |
| today's | 15.2 | 0 | 36.3 to 36.4 | 37.1 to 37.4 |
| 12-packet, above | 12.6 | 8 | 35.9 | 37.9 to 39.6 |
| **M and S loaded once a row pair** | 12.7 | 4 | 27.3 to 27.7 | 29.3 to 29.7 |
| the same, S in registers | 12.7 | 3 | 27.1 to 27.3 | 28.9 to 29.5 |
| M and S in registers, K loaded once | 13.7 | 1 | 29.2 | 29.8 to 30.2 |
| all three in registers | 14.7 | 0 | 31.3 to 31.5 | 31.8 |

`section-continuous-fill` (parent `section-tall-blocks`, `-ContinuousFill`) is the third row. By itself on the phone every
byte equals today's fill, 128 and 256 channels, nothing written outside its tile. In the generator (8-tile blocks, timing
profile, 1-second wait limit, 9 runs a row, every run's PCM `44064819`):

| Order | Fill | Median region |
| --- | --- | ---: |
| 1 | continuous | **77.02 ms** |
| 2 | today's | 81.41 ms |
| 3 | today's | 80.49 ms |
| 4 | continuous | **76.69 ms** |

In the last run of each, a thread's fill work fell from about 20.4 to 16.9 ms. The measured libraries carry the wait limit; the
patch on this chain builds the same library as the study copy without it. It needs `PacketIssue.dll`, compiled by PSC
(`50cda93` or later), in the checkout's root. Off by default. Not run: the story chapter and the never-ending stream.

## Hands that claim ready tiles, and a thread for HMX: about 1.9 ms a window, 2026-12-22

`section-matrix-thread` (parent `section-continuous-fill`, `-MatrixThread`, use it with `-SpinLimitMs`; the patch carries
that option too). Before, each of the four threads owned every fourth tile and took turns on HMX. Now, in the uniform
stretches of both 128-channel sections:

- Four HVX threads each claim the oldest tile whose convolutions are ready, combine it and fill its next stage. With none
  ready they start a new tile. Up to six tiles are in flight; nothing is dropped.
- A fifth thread, with no HVX unit, holds HMX and runs the oldest ready tile's convolutions.
- The list is eight state words in cached DDR, claimed with `memw_locked` (V73 manual, pp. 311 and 312). Every wait has the limit.
- Tiles near an end keep the old schedule, with a meeting point on each side.

Room in VTCM comes from two changes: the low-byte rings, which no 128-channel kernel reads, are gone (exact on the phone,
76.7 ms), and every ring slot has its own HMX output slot.

Phone, SM8550, timing profile, 1-second limit, 9 runs a row, every run's PCM `44064819`:

| Order | Build | Median region |
| --- | --- | ---: |
| 1 | matrix thread | **75.17 ms** |
| 2 | continuous fill | 77.74 ms |
| 3 | continuous fill | 76.37 ms |
| 4 | matrix thread | **75.10 ms** |

Lockstep time is 32.4 ms, down from 34.4; a simulation had predicted 30.3. Timers around each section and around the HMX
thread's whole stretch (one profile run, 75.36 ms, PCM exact) split it:

| Section | Whole run | HMX convolving | HMX thread waiting | Its other time | A hand waiting |
| --- | ---: | ---: | ---: | ---: | ---: |
| 128 main | 19.5 ms | 15.0 | 1.2 | 2.9 | 0.6 to 0.7 |
| 128 sound source | 9.6 ms | 6.8 | 0.1 | 2.5 | 2.0 to 2.1 |
| 256 sound source (old schedule) | 3.4 ms | 2.8 | | | |

HMX is busy **77%** of the time in the claiming stretches (21.9 of 28.5 ms). The "other time" is what the HMX thread spends between
jobs: finding the next one, address arithmetic, fences and the timers themselves, about 0.25 us a job over some 21,000 jobs.
**Correction:** this section first said 94%, and about 9 ms in the 256 sound source. Both left that time out.

**A fault found before release.** The first version (libraries `F10D72BB` and `1EA8FA54`, never published here) could wait
forever: with HMX far enough behind, a list slot was reused before the HMX thread saw its old tile finish. Two phone runs
of it had been exact. The test now accepts any later value as finished. The check that found it runs the emitted wait,
claim and address code on the PC, five threads in random order, with each kernel a timed job on tagged tiles:

| Case | Main section | Sound source section |
| --- | --- | --- |
| random orders | 4 of 4 match the old schedule, all 1,767 tiles | 5 of 5 |
| HMX held back, hands finishing late: first version | gives up, 2 of 2 | gives up, 2 of 2 |
| the same, fixed version | matches, 2 of 2 | matches, 2 of 2 |

It also catches a missing neighbor check, a claim without the lock and a lock that never succeeds. It does not model the
kernels' arithmetic or the memory system; the phone's PCM covers those.

Handover, measured alone: 0.03 to 0.09 us one way. One spare thread polling with `pause` 128 slows four filling threads by
6.5%; with `pause` 8, by 29%.

Off by default. Not built: `-ValidPcmSpans` and `-DocumentStream` (the patch refuses the first), so neither the story chapter nor the
never-ending stream has run with it.

## The HMX thread picks its next job in six packets: 2.6 ms a window, 2026-12-22

The HMX thread spent 5.4 ms a window between jobs, one scalar instruction a packet. `section-matrix-thread` now has:

- **Its own list of what comes next.** Only the HMX thread runs convolutions, so it keeps `next[t] = 8 t + stage` on its stack.
  Tile t can run once `next[t] < min(fills[t], fills[t - 1] + 8, fills[t - 2] + 16)`. The hands no longer publish a state for it.
- **Two copies of the fill counts and of `next`,** so any eight tiles in a row are eight words in a row, with no wrapping.
- **Packets for control code.** `Group-HexagonPackets -Control` also groups scalar loads, stores, compares, shifts, `min` and
  conditional branches; nothing crosses a branch. The hands' bookkeeping uses it too. Without the switch the packer is unchanged.

| Run | Generator | Median, counters on |
| ---: | --- | ---: |
| 1 | new | **70.93 ms** |
| 2 | before | 74.02 ms |
| 3 | before | 74.22 ms |
| 4 | new | **72.02 ms** |

PCM exact, 9 of 9 in every run. HMX time in the claiming stretches (run 1's last window):

| Section | HMX thread's stretch | Convolving | Waiting | Other | A hand waiting |
| --- | ---: | ---: | ---: | ---: | ---: |
| 128 main | 18.4 ms (19.1) | 13.6 (15.0) | 3.9 (1.2) | 0.8 (2.9) | 0.4 |
| 128 sound source | 7.5 ms (9.4) | 6.4 (6.8) | 0.4 (0.1) | 0.7 (2.5) | 0.4 to 0.5 (2.0) |

Before in brackets. In the main part HMX now waits for the hands, which are busy nearly the whole time.

On the PC, ten simulated orders match the reference on all 1,767 tiles, four of them with the HMX thread held back 83 to 89 times a
run. Leaving out the t - 2 check, the start reservation or the lock is caught each time. With the switch off the library is unchanged.

## Two halfword multiplies fit in one packet, 2026-12-21

`vmpy(Vu.h,Vv.h):<<1:rnd:sat` takes one multiply unit on this phone, not two. The V73 HVX manual disagrees with itself:
Table 5-1 lists halfword multiplies under both units, and the instruction's own page (178) says one. The phone settles it.
Two of them ran in one packet with a shift and an add, with an add and a load, and with an add and a store: 24 inputs
each, extremes included, **every byte exact** against the manual's formula. One thread, nothing else on the DSP. This also
explains the 180 production packets thought to ask for five units: counted this way, they are legal.

**The fill's floor falls from 13 packets a row pair to 11.** Six of its thirteen multiplies are this form. PSC's scheduler
finds 12, or **12.6 over a tile's 64 row pairs**, against 14.7 with the old rule and about 17 in the generator. The search
needed about 1,500 attempts per interval; 40 stopped at 14. Its phone results are above.

## A limit on the wait loops, 2026-12-21

`-SpinLimitMs` (off by default) stops a thread that waits too long for the matrix lock or its neighbor. Every thread
then leaves its program and the job returns `0x5350cccc` instead of 1. On the 8-tile build with a 1-second limit: 9 runs,
PCM `44064819`, 81.02 ms, in one session (79.55 and 79.59 ms without it, in earlier sessions). The give-up path is tested
in simulation only: the emitted wait code with lost progress updates, 144 of 144 cases left cleanly. A thread stuck
inside a kernel is not covered.

## Next

- **256-channel section:** the 8-tile blocks and the continuous fill in the document stream, then the story chapter end to end.
- **128-channel sections:** the early exit for valid PCM, then a thread for weight copies.
- **Hands:** their fill is about 12 of 18.7 ms in the 128 main part, and HMX waits 3.9 ms for them.
- **256-channel sound source:** at most about 0.6 ms to win.

## The whole chain as options on the generator, 2026-12-22

The variants above are now switches of `New-KokoroGenerator60x16RunSteps`, all off by default, instead of patches on the old
base `1ebca4f`: `-RoundedKernels`, and on top of it `-OnePass`, `-FoldGroups`, `-Brigade`, `-TallBlocks`, `-ContinuousFill`
and `-MatrixThread`. `Export-ExperimentGenerator.ps1` passes them on. The patch files stay as the record of each step.

**`-RoundedKernels` changes the samples.** The default generator keeps full precision (lighthouse PCM `B61ACE34`). The whole
chain was built on the rounded generator auditioned on 2026-11-20 (`44064819`), and "every run's PCM is the same" above
means the same as that one. The other switches keep the rounded PCM.

Everything off, six builds against main `3c6ab89`, byte-identical: default `AC85F409`, resident document stream `13A82F08`,
looped spans `B20D454E`, span source `F0DF190E`, windowed workspace `F13B0C72`, input ring of 8 `72E7087B`. After the switch
got its final name, the default and the everything-on builds were rebuilt and did not change.

Everything on (`4E7E4A29`), the 171 kernels match the build in the last section, instruction for instruction. The spans now run
in main's order. A PC simulation of both 128-channel sections gives the right data for all 1,767 tiles with two seeds each,
one of them holding the HMX thread back 82 to 87 times. Phone, SM8550, lighthouse fixture, timing profile, 1-second
limit, 9 runs a row:

| Order | Build | PCM, every run | Median region |
| --- | --- | --- | ---: |
| 1 | everything on | `44064819` | **72.87 ms** |
| 2 | default | `B61ACE34` | 121.55 ms |
| 3 | default | `B61ACE34` | 121.22 ms |
| 4 | everything on | `44064819` | **73.36 ms** |

The next section takes them into the document stream.

## The thread plan in the document stream, 2026-12-22

`-MatrixThread` now works with `-ValidPcmSpans`, `-DocumentStream`, looped spans and `-WorkspaceWindows`:

- **End of speech.** Hand 0 reads the valid-PCM word once as a region starts and works out the step after which the old loop
  would have left; the other hands take that limit. After the region every hand runs the ordinary check once.
- **Windowed tensors.** In a looped span's run-time steps the region reads its input and writes its output relative to the
  run's end, as the old steps do. Nothing in a region crosses a span boundary: all five threads are done before it returns.

PC simulation against the old schedule, comparing every write to every output tile: 13 cases over 9 speech lengths across both
128-channel sections, some with the HMX thread held back up to 54 times; and the looped, windowed build through all eight
spans of the source section and the first four of the main one. All the same.

Phone, SM8550, story chapter 1 (571.4 s of speech, 86 passages, five workers), everything else on in both rows, 1-second
limit. All passes gave the approved PCM (`456A288A`). Passes 1 and 2 of each run:

| Order | Schedule | Pass, ms | DSP input wait, ms |
| --- | --- | ---: | ---: |
| 1 | thread plan | 4426, 4388 | 514, 326 |
| 2 | old | 4602, 4463 | 381, 209 |
| 3 | old | 4542, 4503 | 315, 216 |
| 4 | thread plan | 4467, 4408 | 424, 293 |

Pass time less the input wait is 4.03 s against 4.25 s, 5% less. The whole pass gains 2%, because the DSP then waits
longer for its input. 48.5 full windows at 73 ms would take 3.5 s: the 86 passages each start the generator again,
and tiles near an end keep the old schedule. One run before these stopped in the adb connection, before starting.

With the options off, or on without the new ones, six kinds of build have the same instructions as main `817597a`: default,
document stream, looped spans, windowed workspace, PCM and input rings with the mailbox, and `-MatrixThread` on one window.

## The thread plan in looped, windowed spans, 2026-12-22

`-SpanSource -WorkspaceWindows`, three windows (35.3 s of audio) in one call, SM8550, 1-second limit, 5 runs a row, medians.
Generator only. "All on" is `-RoundedKernels -OnePass -FoldGroups -Brigade -TallBlocks -ContinuousFill`.

| Input | All on | All on, `-MatrixThread` | Full precision |
| --- | ---: | ---: | ---: |
| test field (`fix3`, a steady hum, not speech) | 212.4, 211.5 ms | 197.6, 198.9 ms | |
| Alice chapter 10, four passages | 211.9, 212.3 ms | **198.5, 199.3 ms** | 339.3 ms |

The thread plan's PCM equals the old schedule's in every run (`CD63F213`, and `04AD5714` for Alice). That is about 178 times
real time against 167, and 104 at full precision.

The Alice input comes from `New-GeneratorSpeechInput.ps1` (`42F7FE3E`): passages packed end to end with the base style, for
timing and exactness, not for listening. Its full-precision PCM is `1EE08EF8`.

Rounded against full precision, sample-aligned SNR: 14.2 dB on that input and 16.2 dB on a 60-second Alice document with each
passage's own style (`21B3480C` against `D4D00786`). The November clip that a listener could not tell apart was 15.16 dB.

Builds in the table: thread plan `AA80928E`, old schedule `420869B6`, full precision `F13B0C72`. The time is the generator's
median region inside the DSP job: no text front end, no transfer to the app, no playback.

## Rounded is the default, 2026-12-22

The project owner compared the 60-second Alice pair by ear, heard little if any difference, and chose rounded as the default.

The voice generator now builds rounded with every speedup above, the thread plan and the 1-second wait limit. `-FullPrecision`
builds the reference. Naming any of the options builds exactly those, so the earlier rows can still be rebuilt. The probe and
`New-ManagedGeneratorAssembly.ps1` fold the fixture's tables themselves.

| Build | Library | Phone, SM8550 | PCM |
| --- | --- | --- | --- |
| default, one window | `7F1857B1` | **69.04 ms** for 11.775 s, 5 runs | `44064819` |
| default, resident document stream | `0D35F74F` | the build compared by ear; story chapter 1 above | `456A288A` |
| default, three windows, 2-slot input and PCM rings only, fed and drained by the phone during the run | `12308B7C` | 200.55 ms for 35.325 s, 3 runs, no late span | `04AD5714` |
| `-FullPrecision`, one window | `AC85F409` | unchanged, byte-identical to the old default | `B61ACE34` |

Median regions, generator only. `assets/hexagon-sound/Generator-default.dll` holds the document-stream build and is the
`AndroidGenerator` in `Kokoroku.psd1`; the full-precision library stays as `AndroidGeneratorFull`.
