# What the front end's math needs to stream

December 21, 2026. Companion to `generator-stream-contract-20261221.md`. Measured on x64 on Alice chapter 1 and made-up sentences.
"Off" is the root mean square difference of the acoustic field from today's, as a share of the field's own movement. It is not a
measure of how it sounds.

## The text encoder can look 16 sounds ahead instead of to the end

Half its numbers come from a pass that reads backward from the end. Started closer, that pass forgets quickly: 10 % off 8 sounds from
its start, 3 % at 16, 1 % at 32, 0.1 % at 64. What it does to the field, over 98 passages:

| Block | Look-ahead | Field off | Worst passage | Worst single tick | Backward work |
| --- | --- | --- | --- | --- | --- |
| 32 | 8 | 0.7 % | 1.6 % | 14 % | 1.25x |
| **32** | **16** | **0.3 to 0.4 %** | **0.9 %** | **4 %** | **1.5x** |
| 32 | 32 | 0.1 % | 0.2 % | 1 % | 2x |

In place, off by default: set `Ahead = 16` on the decoder's `Text`. Or feed the text in pieces as it comes:

```powershell
$stream = New-StudentTextStream $decoder.Text
$numbers = Step-StudentTextStream $stream $tokens        # 512 for each token now finished, often none
$numbers = Step-StudentTextStream $stream @() -End       # the rest
```

The forward pass hands its state from piece to piece, and blocks are counted from the start of the text, so where it is cut changes
nothing: texts of 1 to 700 sounds cut 42 ways, down to one sound at a time, gave the whole text's numbers to the last bit. The most
it waits for is 32 + 16 + 6 sounds. Today's timing, pitch and voice row still work a passage at a time.

## The agreed 3-second level does not suit the decoder

The decoder levels ten layers by each channel's average and spread over the whole passage. In the contract these become running
levels, updated on voiced ticks only, over about 3 s. Tried from this voice's typical levels, learned from half the passages
(370 s) and tested on 22 others:

| Level | Under 4 s | 4 to 8 s | Over 8 s |
| --- | --- | --- | --- |
| Steady: the voice's typical level, never updated | 55 % | 22 % | 17 % |
| Every tick, 10 s | 27 % | 26 % | 27 % |
| Every tick, 30 s | 37 % | 20 % | 17 % |
| Voiced ticks scaled to the whole, 10 s | 47 % | 49 % | 31 % |
| Voiced ticks scaled to the whole, 30 s | 48 % | 25 % | 16 % |

With voiced ticks alone and no scaling the field is about 300 % off or worse at any speed, because these layers were made with silences
counted in. With the scaling and 3 s it is still 270 to 790 % off on three test lines, and up to 8 dB quieter.

**Chosen: steady levels.** They carry no state, need no voiced flag, make every cut invisible, and drop a pass over the data. Scott
listened to three fresh lines of 3.7 to 9.3 s, today's levels against steady ones, and heard no difference. This says nothing about
the generator's own levels, which are a different fit.

## Steady levels, as built

`Field Streaming` is the `Balanced` decoder with three things fixed: the levels (`HeartDecoderLevels.bin`, 76 KB, made by
`student/Measure-DecoderLevels.ps1` from 110 random passages of public-domain novels), the voice row (the one for 100 sounds), and the
text encoder's look-ahead (16). Scott made it the field of `Preferred` after
hearing the short lines below. `Balanced` gives the same bits as before on 97 passages and stays selectable.

```powershell
$system = (./Kokoroku.ps1 -Mode Api).With('Preferred')                                  # steady
$before = $system.With(@{ Field = 'Balanced' })                                            # the passage's own levels
```

- On 40 other random passages the field is 19 % off over 8 s (32 passages), 41 % at 4 to 8 s (6) and 59 % under 4 s (2).
- With the passage cut after 30, 60 and 90 sounds, all but the last 19 ticks are the whole passage's to the last bit.
- x64 and emulated ARM64 give the same bits. On x64 it takes about as long as `Balanced`. Not timed on a phone.

**Very short lines spoken alone change much more, and are about 1.5 dB quieter.** The passage's own levels are those of one word, and the
steady ones are those of running speech:

| Line | Field off | Loudness | Peak |
| --- | --- | --- | --- |
| No. | 271 % | -28.1 to -29.7 dB | 0.26 to 0.19 |
| Yes? | 279 % | -27.6 to -29.2 dB | 0.37 to 0.26 |
| No! | 271 % | -27.6 to -29.1 dB | 0.25 to 0.20 |
| What is this? | 247 % | -26.7 to -28.0 dB | 0.43 to 0.38 |
| Woof! | 281 % | -27.4 to -28.9 dB | 0.42 to 0.23 |
| Yes. | 291 % | -27.0 to -28.6 dB | 0.31 to 0.22 |

Inside a longer text the same "No." is 11 % off and "Yes?" 13 %, no more than the text around them. Scott
listened to four short lines alone, today's levels then steady: "it all sounds fine to me".
