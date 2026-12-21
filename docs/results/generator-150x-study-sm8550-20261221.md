# Toward 150x on SM8550: where today's generator spends its time

## 118.2× from text to PCM on the OnePlus 11

At `0e4d5a0`, the experimental pipelined build checked the valid length before each tail batch.
On the same 571.425-second chapter, the OnePlus 11 (CPH2451) rendered 86,343 tiles for 85,746 required.
Use the probe settings below with `-Workers 5`. Each pass used one DSP invocation and matched the four-worker reference PCM hash below.

| Pass | Text to PCM | Real time | DSP input wait |
| --- | ---: | ---: | ---: |
| Initial | 13.199 s | 43.3× | 3,210 ms |
| Warm 1 | 4.834 s | 118.2× | 12 ms |
| Warm 2 | 4.892 s | 116.8× | 120 ms |

## Earlier four-worker stream on the OnePlus 11

OnePlus 11 CPH2451, SM8550, 571.425 seconds of speech. The earlier fixed-window path reached 74.4× warm.
The experimental stream held one FastRPC invocation and one worker pool open for the chapter.
Four CPU workers prepared inputs while the DSP consumed them. The generator stopped early on valid spans.
The two buffers still carry passage records. Continuous tile streaming remains open.

| Document pass | Wall time | Real time |
| --- | ---: | ---: |
| Initial | 12.432 s | 46.0× |
| Warm 1 | 5.018 s | 113.9× |
| Warm 2 | 4.913 s | 116.3× |

Warm pass 2 rendered 116,290 PCM tiles for 85,746 required. DSP input wait was 33 ms and producer capacity wait was 3,519 ms.
These waits overlap other work. All passes matched the reference PCM SHA-256
`456A288A7F969A6C3D6ED0F926A3D0E25AB5B91CC437655FFD7160E692419387`.

Measured with the pipelined-fill study build plus the document stream changes on f7b6134.
Export with `-ResidentPayloads -ValidPcmSpans -DocumentStream`. Use the matching generator and payloads
with the on-phone chapter probe, `-Document 3 -Workers 4 -Runs 2 -StreamDocument -Silent -DeviceModel CPH2451`.
The following study records the earlier fixed-window experiments and projections.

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

## A dedicated matrix thread with three vector workers

Asked by Scott and Astra: should one thread own HMX while three HVX threads prepare and combine?

### Who does what today

- **Four HVX contexts in all.** `qurt_hvx_get_units()` reports four, per `generator60x-hvx-threads-sm8550-20261007.md`.
  The emitter creates `HvxThreads - 1` worker threads. The controller runs part 0 of every parallel body itself, then
  joins the others. So adding a dedicated matrix thread takes away a vector worker; it does not add a fifth thread.
- **Chunked 256-channel section, per block of 4 tiles and per stage** (`$chunkedStep`):
  1. Four threads fill, one tile each, and join.
  2. The controller issues the three branches' convolutions alone, while the other three threads wait.
  3. Four threads combine and join.

  Only one stage's weights are in VTCM at a time, and the next stage's weights are queued as each branch's
  convolution returns.
- **Lockstep 128-channel section:** each worker carries its own tile through fill, then takes the matrix lock and
  issues all three branches, then combines. In effect the owner already rotates.

### What the hardware allows

- **The matrix thread can't vector-work during a call.** The core issues activation and weight pairs at the matrix
  unit's pace, about 9.4 cycles a pair (`hmx-timing-reduction-sm8550-20261113.md`). The thread issuing a convolution has
  no spare slots; only the other hardware threads do.
- **Matrix and vector work can run at the same time.** The lockstep section already runs vector fills on three threads
  while a fourth issues convolutions. No contention penalty is visible in its profile, but none has been measured
  either.
- **Circular addressing won't buy much.** The emitter already fixes most ring addresses at emission time, by ring
  parity. The November address-setup changes were each worth under 1 ms. Hardware `:circ` addressing would save
  little; the time is in waiting, not in address arithmetic.

### The 256-channel section: three phases within each stage

Split each block's 4 tiles into two halves, A and B. Within a stage:

    fill A  ->  [HMX A  ||  fill B]  ->  [HMX B  ||  combine A]  ->  combine B

- **Dependencies.** A convolution reads only its own tiles and the two tiles before them. Those are half A's fill
  output and the saved history, so HMX B needs fill A and fill B and nothing later. Combine A reads only half A's
  planes. Each half writes its own tile slots, so nothing is shared and the stage order is preserved.
- **Buffering.** The fill buffer is already laid out as history then block, contiguous, so half B's convolution is the
  same call with its pointers two tiles later and a count of 2. No VTCM is added, and the weights are the same stage's.
- **Budget.** Matrix work is 17.9 ms. Fill and combine are 12.8 ms on four threads, about 17.1 ms on three, so the two
  sides are close to balanced, as Astra saw. Exposed time is about the fill of one half, plus the two overlapped
  phases, plus the combine of the other half:
  2.8 + max(9.0, 8.5) + max(9.0, 4.7) + 3.6 ≈ 24.4 ms, against 30.7 ms for the same parts today.
- **Expected saving:** 5 to 8 ms per full window. It sits below the ideal 13 ms because each stage's first and last
  half stay exposed, half-size calls pay the matrix unit's cold start twice, and four tiles split 2/1/1 over three
  workers.

### The 128-channel section: keep lockstep

Vector work there is about 33.8 thread-ms per worker. Spread over three workers it would be about 45 ms, which already
equals the section's 45.8 ms before any matrix work. A dedicated owner would make it slower, as Astra expected.
Lockstep's rotating owner is the right policy for that section. Gains there must come from less fill work, for
example the shared combine-and-fill traversal (experiment 3).

### Smallest experiment that could prove it wrong

1. **The change.** Change only `$chunkedStep`'s per-stage sequence to the half-block order above. Use the pool's
   existing separate wake and join, so the controller issues HMX while the workers fill or combine.
2. **Hold fixed.** Same recipe, weights, tables and arithmetic.
3. **Measure.** Lighthouse fixture, 13 runs, the full PCM hash, then the timing build.
4. **Prediction.** PCM identical. The 256-channel stage falls from 35.8 to 28–31 ms, and the whole call from 92.0 to
   85–87 ms.
5. **Proven wrong if** the stage falls by under 3 ms, or if the HMX marks grow by more than 20%, which would show
   vector traffic slowing the matrix unit.

With experiment 1 at Alice's fill, this gives about 133x. Reaching 150x then still needs about 9 ms from lockstep fill
and from the source and tail stages.

## The bucket brigade: pipelining the three branches

Asked by Scott and Astra: can the three kernel branches (3, 7 and 11) be pipelined, keeping 4-tile HMX calls?

### The dependencies, from the emitter

`$branchBodies` wraps one inner body per branch, with strided arguments, and calls the three in turn. Reading its
arguments and the chunked step:

- **Fill (`body_turnsB_*`).** At stage 0 every branch reads the shared input ring (stride 0). After that, each branch
  reads only its own level ring (stride one ring). K/M/S are per branch.
- **Convolution.** Per branch, it reads that branch's fill buffer (history then block, contiguous) and its weight slot
  `streamAt[b]`, and writes that branch's planes. It needs every input channel filled first: a complete reduction.
- **Combine (`body_combine_*B`).** Per branch, it reads that branch's planes and writes that branch's ring. Its
  residual is the shared input at pair 0, and the branch's own earlier level afterwards.
- **Weights.** Branch b's next-stage weights are queued as soon as its convolution returns.
- **Mean.** The only point where the branches meet again is the final mean, after stage 5.

So each branch is an independent chain through the six stages, sharing only the read-only input and the final mean.
Within one branch, the order is fill(s), then HMX(s), then combine(s), then fill(s+1). Each step's buffers are freed by
the step before it: fill(s+1) overwrites the fill buffer only after HMX(s) has read it, and HMX(s+1) overwrites the
planes only after every combine(s) has read them. **No new buffer is needed, and no call is split.**

### The schedule

The controller issues HMX for branches 0, 1, 2 at stage s, then 0, 1, 2 at s+1, and so on. While it runs branch b,
the three workers do combine(b', s) and fill(b', s+1) for the branches whose convolutions have finished.

The work units are one tile of one branch: the existing per-branch inner bodies with a count of 1. That gives 12
combine-and-fill units per stage, so **4 per worker, round robin, fixed at emission**. This balances evenly at tile
granularity, so splitting by crouton isn't needed. Splitting by crouton would also need new channel-range bodies.
Publication is one flag per branch and tile, and the controller checks a branch's four flags before issuing its
convolution.

### Budget

- **HMX:** 17.9 ms over 6 stages, about 2.98 ms a stage.
- **Vector work:** 12.8 ms on four threads, which is 51.2 thread-ms. On three workers that is 17.1 ms, about 2.84 ms a
  stage.
- **Exposed time:** only the first fill and the last combine of each block are left uncovered, about 0.7 ms in all.
  Adding the per-unit flags, the section comes to roughly 19 to 22 ms, against about 30.7 ms for the same parts today.
- **Expected saving:** 8 to 11 ms per full window.

### Against the half-block schedule

| | Half blocks | Branch brigade |
| --- | --- | --- |
| HMX calls | Doubled, 2 tiles each | Unchanged, 4 tiles each |
| New VTCM | None | None |
| New bodies | None | None (existing per-branch inner bodies) |
| Uncovered per stage | First half's fill, last half's combine | Only at the block's ends |
| Work split | 2/1/1 tiles over 3 workers | 4/4/4 units |
| Expected saving | 5 to 8 ms | 8 to 11 ms |
| New mechanism | Separate wake and join | A flag per branch and tile, and a static unit table |

- **Recommendation: the branch brigade goes first.** It saves more, keeps the matrix calls whole, and relies on the
  network's own independence between branches.
- **Assigning one worker per branch is worse.** The kernel-11 branch's worker would have only the other two
  convolutions' time, about 1.4 ms, to do 2.84 ms of work, so it would set the pace near 26 ms.
- **Hardware circular addressing adds little here.** The unit table is static, so each worker's addresses are
  emission-time constants.

### Smallest experiment that could prove it wrong

1. **The change.** Only the chunked step's per-stage sequence, plus one flag word per branch and tile in unused VTCM.
2. **Measure.** Lighthouse fixture, 13 runs, full PCM hash, then the timing build.
3. **Prediction.** PCM identical. The 256-channel stage falls from 35.8 to 24–28 ms, and the whole call from 92.0 to
   82–86 ms.
4. **Proven wrong if** the stage falls by under 4 ms, or if the HMX marks grow by more than 20%.

## The branch brigade on the phone, 2026-12-21

`section-branch-brigade` (parent `section-rounded-high`) changes only the chunked section's interior blocks; edge blocks
keep today's order. Rebuild with `New-ExperimentCheckout.ps1 -Variant section-branch-brigade` and
`Export-ExperimentGenerator.ps1 -Brigade`.

How it works:

- The controller issues each branch's whole 4-tile convolution, kernel 11 first, then 7, then 3.
- During each convolution, the three workers run one composite body each. Workers 2 and 3 save that branch's history.
  All three combine the previous branch's tiles and fill its next stage: worker 1 takes tiles 2 and 3, workers 2 and 3
  take tiles 0 and 1.
- Stage 0's fill of every branch runs as before, on four threads.

Lighthouse fixture, 13 runs each:

| Build | Library | Warm median | PCM |
| --- | --- | ---: | --- |
| `section-rounded-high`, control | `8BB0ABBB…` | 91.970 ms | `44064819…`, every run |
| Brigade, weights queued as each convolution returns | `CF1F7478…` | 96.672 ms | `44064819…`, every run |
| **Brigade, weights queued one phase later** | | **88.958 ms** | `44064819…`, every run |

**The first build was slower, and the profile said why.** Waiting on DMA grew from 6.1 to 16.3 ms. The convolution's
wait (`dmwait`, which waits for every queued transfer) caught the weights the previous phase had just queued. Queuing
each branch's next weights one phase later, behind that phase's wait, gives each transfer a whole convolution and join
to land.

**Profile of the fixed build** (timing build 92.563 ms):

| Interval | ms |
| --- | ---: |
| 256-channel section | 32.65, from 35.76 |
| HMX | 18.20 |
| Waiting on DMA | 6.98 |
| Waiting for the workers after the kernel-11 convolution | 0.15 |
| Waiting for the workers after the kernel-7 convolution | 0.51 |
| Waiting for the workers after the kernel-3 convolution | 1.28 |

The workers now keep up. The worst wait is after the short kernel-3 convolution, while the workers finish the
kernel-7 branch, not at the kernel-11 handoff.

**What limits the section now is weight traffic.** The DMA ledger gives **617 MB of weights per call** for the
256-channel main section: every 4-tile block reloads all 18 weight sets, about 8.3 MB a block over about 75 blocks.
At the measured 37 to 55 GB/s (`dma-copy-sm8550-sm8635-20261007.md`), that is 11 to 17 ms of transfer per call,
sharing VTCM with HMX and the workers. Everything else the generator moves is under 250 MB.

The block size is capped at one tile per HVX thread (`BatchTiles <= HvxThreads`, four), so the weights are reloaded
every four tiles. Eight-tile blocks would halve the traffic to about 308 MB. That is work removed rather than sped up:
the same weights fetched half as often.

Next experiment: let the chunked section take 8-tile blocks (two tiles per worker unit), if its VTCM layout fits. Expect
most of the remaining 7 ms of DMA waiting back.

## Work that could disappear, 2026-12-21 (investigation, nothing changed)

Hardware counters on the control build (`section-rounded-high` with `-ProfileTiming` and event set A of
`generator60x-pmu-sm8550-20261007.md`: library `71234885…`, 94.84 ms instrumented, PCM `44064819…`). The counters are
machine-wide, so a category's counts include every thread running during it. The clock is 1.48 GHz.

| Category | ms | Cycles | HVX packets (all threads) | VTCM outstanding |
| --- | ---: | ---: | ---: | ---: |
| 256 section | 34.84 | 51.5 M | 26.5 M | 3.2 M |
| of which the four-thread fill | 5.66 | 8.4 M | 13.9 M | 0.9 M |
| 128 lockstep | 43.33 | 64.1 M | 77.4 M | 11.2 M |

**The fill's packing.** Counted with the emitter's own `Group-HexagonPackets`, the 128-channel fill loop issues 20.5
packets per 64-value vector for 37 instructions. Its 13 multiplies, one per packet, set a floor of 13. Three
instructions have no packet class, so each ends the scheduling run and sits alone: `phase-pack` (`vasr` narrowing),
`vasr-h` and `vmpy-ww-h-h`. Static counts of the same instructions:

| Packing | Packets per vector |
| --- | ---: |
| As built (three per packet) | 20.5 |
| Shifts classified | 18.5 |
| Shifts classified, four per packet | 17.25 |
| Also the pair multiply classified (its second register must be tracked) | 16.75 |
| Multiply floor | 13 |

Same instructions, same arithmetic: a scheduling change. The 256 section's four-thread fill runs at its static count
(13.9 M packets for about 680,000 vectors is 20.4 per vector, at 2.4 cycles a packet per thread), so packets do turn into
time there.

**The 128 lockstep fill runs slower than its packets.** About 509,000 vectors per worker at 20.5 packets and 2.4 cycles
is about 17 ms; the workers' `Fill` interval is 23.4 to 24.3 ms. The same body is 7 ms per worker slower in the
lockstep. Two suspects: per-call overhead (one tile per call: the constants are rebuilt and each channel block runs only
four loop iterations), and VTCM contention from the matrix running at the same time (VTCM-outstanding cycles are 17.5%
of the lockstep's cycles, against 10% in the four-thread fill). Instrumenting the fill's own cycles would separate them.

**Layout round trips between convolutions.** Combine writes a biased 16-bit tile; the next fill reads it and writes the
two byte planes HMX reads. The fill already writes the matrix's layout directly. What could go:
- After a first convolution of a pair, its output is read only by the next fill. A fused combine and fill per crouton
  would drop that tile's store, its load and two `vxor` per vector, and one join per stage. After the second convolution
  the residual must still be stored, but the fill could take it from registers.
- Fill and combine are elementwise per crouton, so they need no tile boundaries. The history copies and ring guard
  copies are the only operations tied to tile edges.

**Croutons across workers.** A four-tile 256 block is 32 croutons. Splitting them 11, 11 and 10 keeps whole four-tile
HMX calls. The brigade's join waits total about 1.9 ms per call, so an even split can win at most about that.

## The packer's missing classes, 2026-12-21

`emitter-packet-classes` (parent `section-rounded-high`) changes only `Group-HexagonPackets`' tables in
`Invoke-HexagonDevelopment.ps1`:
- `phase-pack` (`V6_vasrwh`) and `vasr-h` (`V6_vasrh`) join the shift class. LLVM's V73 itineraries give both
  `SLOT0123` and `CVI_SHIFT`.
- `vmpy-ww-h-h` (`V6_vmpyhv`) joins the multiply class: `SLOT23`, `CVI_MPY01`, type `CVI_VX_DV`.
- A pair destination now counts as writing both registers, and a register written literally in a template (`r7`
  in `phase-pack`) counts as read. Before, only `{x}` fields were tracked; unclassified instructions never shared a
  packet, so this did not matter.

The fill loop goes from 20.5 to 18.0 packets per vector. The SDK assembler is not installed on this machine, so the phone's
PCM check is the only check of the packets.

Lighthouse fixture, 13 runs each, alternated:

| Build | Library | Warm median | PCM |
| --- | --- | ---: | --- |
| Control | `8BB0ABBB…` | 91.068, 91.316 ms | `44064819…`, every run |
| **Classes** | `CBC5157F…` | **89.971, 89.327 ms** | `44064819…`, every run |
| Classes, fill packets of four | `1710E1C7…` | | **mismatch**, stopped |

The classes save about 1.5 ms. The static count predicted about 3 ms of fill time; the fill is not purely
issue-bound in the lockstep, which matches the unexplained 7 ms above.

**Fill packets of four broke the PCM.** The packer's resource model accepts a four-instruction packet that the hardware
executes differently. That is a real deficiency of the packer's V73 model; finding the rule needs the SDK assembler's
packet check. Until then, three per packet in the fill is the qualified limit.

## Where the lockstep fill's time goes, 2026-12-21

**Matrix traffic is not it.** A diagnostic build of `emitter-packet-classes` with the lockstep's matrix calls removed
(output wrong by design, library `5128546C…`, against `E4519800…` with them, both with counters):

| Per worker | With the matrix | Without |
| --- | ---: | ---: |
| Fill | 21.84 to 22.66 ms | 20.85 to 21.44 ms |
| Combine | 7.86 to 8.24 ms | 6.89 to 6.96 ms |

Matrix contention costs about 1 ms of fill and 1 ms of combine per worker.

**Per-call setup is not it either.** Laid out by the packer, one fill call for one tile issues 19 packets of setup,
then for each of four channel blocks 16 packets of block and tile overhead and 4 iterations of 72 loop packets: about
1,235 packets for 64 vectors, 19.3 per vector. Overhead is 7%.

**It is stalls inside the loop.** About 509,000 vectors per worker at 19.3 packets is 9.8 M packets; 21.1 ms at 1.48 GHz
is 31.2 M cycles, **3.2 cycles per packet** against the single-thread issue rate of 2. The same body in the 256 section's
four-thread fill runs at about 2.4. The packer has no latency model: it places every consumer in the packet right
after its producer (`Group-HexagonPackets` tracks only order). LLVM's V73 itineraries give the operand stages a
latency-aware scheduler would use (for example multiplies `[9, 5, 5]`, shifts `[9, 5, 2]`, ALU `[9, 7, 7]`, all with
HVX forwarding). A scheduler that spaces dependent instructions and overlaps iterations (software pipelining) is
aimed at that 1.2 cycles per packet: up to about 8 ms per worker if it reached 2.0, before also closing the packing gap
to 13.

## Unit rule, latency model and pipelined fill, 2026-12-21

All on SM8550, lighthouse fixture, 13 warm runs a row, every run's PCM `44064819…` (the approved bytes). Region median:

| Build (patch) | Fill packets per vector | Median ms |
| --- | ---: | ---: |
| `emitter-packet-classes` (control) | 17.25 | 89.17, 89.87 |
| `emitter-unit-rule` (loads and stores count as HVX units) | 17.25 | 89.42, 90.18 |
| same, fill packed four-wide | 16.75 | 89.37, 89.74 |
| `emitter-latency-model` (multiply and shift readers wait 2 packets) | 17.25 | 88.69, 88.56, 88.29 |
| `section-pipelined-fill` (on the latency model) | **13.06** | **86.53, 87.72, 87.77** |

**Five-unit packets.** The four-wide fill failed PCM. Bisected to its first bad packet,
`vload vxor vshuffe-h vmpyo-w-h-rnd`: LLVM's V73 itineraries give a vector load or store one of the four HVX units as
well as its own load or store unit, so the packer must count them. `emitter-unit-rule` does; the four-wide fill then
passes, but is not faster, so it stays a preserved specimen. The production generator holds 180 packets that ask for
five units (all in combine bodies) and still gives the approved PCM. An independent assembler check (the pinned SDK
`hexagon-llvm-mc`, not on this PC) should decide them before a release.

**Pipelined fill.** September's R0Sub0 kernel beat Hexagon Clang 2.2x by keeping eight lanes in flight with staggered
register lifetimes. `section-pipelined-fill` applies the same idea within today's registers: each tile's 16 vectors
run straight-line, a new vector starts every quarter chain, four in flight at different phases. The fill reaches 13.06
packets per vector, the floor its 13 multiplies set. Counters (ProfileTiming builds, three runs): lockstep HVX packets
70.1 M to 62.9 M, but register-order stall cycles 1.2 M to 7.0 M, so lockstep time fell only 40.71 to 39.81 ms and
worker fill 20.3–21.1 to 19.8–20.2 ms. The packet count is solved; cycles per packet is not.

**Gap search** on the pipelined fill (multiply and shift gap, other vector gap): 2/1 87.77 ms, 3/1 89.89, 2/2 88.64. The
default stays. Next: eight lanes and more distinct temporaries, so a waiting instruction has independent work behind it.

**Packer bug fixed in passing:** `Group-HexagonPackets` grew the packet list by one when a step's earliest packet lay
further ahead, which failed on straight-line code. It now grows until the packet exists.

**Testing from now on.** Scott retired the lighthouse fixture (old fixed level table). Candidates are judged on chosen
text end to end with `student/Invoke-HeartUtterance.ps1`, first Scott's story chapter 1 (571 s, approved PCM
`456A288A…`). `tools/Invoke-GeneratorTailProbe.ps1 -Silent` checks and times without playing.

## Story chapter 1 end to end, 2026-12-21

Scott's story chapter 1 (86 passages, 571.4 s of speech), four workers, per-sentence levels, Kokoroku pair
`phone-alone/pair-comma`. Every run's PCM `456A288A7F969A6C…`, identical across all three generators.
Overlapped warm passes (2, 4, 6) and the generator's median per call:

| Generator | Chapter, warm | Real time | Generator per call |
| --- | ---: | ---: | ---: |
| Today's (`hexagon-sound/fast`) | 8,107–8,129 ms | 70.3x | 92.2 ms |
| `emitter-latency-model` | 7,840–7,893 ms | 72.6x | 88.9–89.3 ms |
| `section-pipelined-fill` | **7,691–7,725 ms** | **74.1x** | **87.4–87.8 ms** |

The pipelined fill saves about 410 ms on the chapter, 5%, with the same audio.

## Toward 130x end to end: stop generating silence (plan, 2026-12-21)

Scott's goal is 120–130x end to end through a single open stream. In the chapter benchmark, a passage is one
line of text split at punctuation to fit the generator's fixed input. Four CPU workers prepare those lines ahead
of the DSP. The warm serial control takes 17.4–17.7 s and the overlapped path takes 7.69–7.73 s with identical
PCM. In the fastest warm pass, 86 calls average 87.4 ms and account for about 7.52 s of the 7.69 s. The remaining
0.17 s includes first-input preparation, any queue waits, and host work outside the timed invocation. At 120x,
571.425 s of speech needs to finish in 4.76 s.

A silent rerun on the attached Razr+ (SM8550), from `f7b6134` with the `pair-comma` package and
`Generator-pipe.dll` (`33053782…`), reproduced the full PCM hash. Warm overlapped passes took 7.715–7.716 s
with 87.3–87.5 ms per host invocation. Warm serial controls took 17.529–17.778 s. The isolated probe's median
DSP region was 87.976 ms. These are separate timing boundaries.

The OnePlus 11 (CPH2451, SM8550) is the qualification device for the stream. The same pinned artifacts and
silent chapter benchmark produced the same PCM on that phone in 7.677–7.760 s warm (73.6–74.4x), with
87.5–87.7 ms per host invocation. Its warm serial control took 17.567–17.744 s.

The weights and workspace already stay mapped and the FastRPC handle stays open. The document runner still
writes one coefficient block, submits one blocking FastRPC invocation and pulls PCM for each line. The DSP
depth-first schedule operates within that invocation. For one open stream, use an ordered queue in the mapped
workspace. The producer publishes valid feature tiles with the corresponding coefficients and boundary records.
One DSP invocation consumes the queue and publishes PCM before end of input. Preserve the current pronunciation
context, voice row, level coefficients, seed and boundary state when checking byte parity. A continuous-history
voice across those boundaries would be a separate audio change. `Invoke-KokorokuStages` currently rejects over
510 phoneme characters and selects a voice row by phoneme length. That limits a frontend unit under today's
contract. The DSP can consume many such units in one invocation.

Every call makes a full 11.775 s window. Story passages average 6.6 s (56% fill) and Alice's 10.3 s (88%). Stopping
after the last tile a passage needs would take the story to about 130x and Alice to about 127x with the pipelined
generator, with the same arithmetic and the same valid samples (every convolution is causal and AdaIN's coefficients
are supplied; see "The least computation for N samples").

Variable-work experiments for the existing per-passage ABI:

1. **Runtime frames (the right one).** `New-KokoroGenerator60x16RunSteps -RuntimeFrames` already reads the frame count
   at run time, but only for complete residual stages: it throws for `-Whole`, `-Source`, `-Front` and `-Tail`
   (`src/jobs/Kokoro.Generator60x16Run.ps1`, the check after the HVX thread check). Extending it to the whole
   generator means each section's tile loops, span boundaries and the tail's overlap take their bound from the
   input, plus a drain of one tile per residual pair. One library, one packing.
2. **A few fixed window lengths (the stopgap).** Export the same recipe at two or three `Frames` values (each must
   be 6m + 1) and pick the shortest that holds each passage. Needs one packing and one skel per length in the
   runner.

The gate for either is byte equality for each passage's valid samples, then chapter PCM `456A288A…`. The stream
also needs to demonstrate one FastRPC invocation for the chapter and PCM publication before end of input. Time
host queue waits and DSP input starvation separately from the chapter's warm text-to-PCM wall time.
