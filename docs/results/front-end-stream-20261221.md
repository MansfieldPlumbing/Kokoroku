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

**Proposal:** steady levels for the decoder. They carry no state, need no voiced flag, make every cut invisible, and drop a pass
over the data. The 30-second level is the second choice. Nothing is in place: a listener chooses first. This says nothing about the
generator's own levels, which are a different fit.
