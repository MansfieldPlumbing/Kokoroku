# Leaving out 4 of the 24 residual pairs (SM8550, 2026-12-24)

An option of the live generator, off by default. It leaves out `noise_res.0` (three pairs) and the middle pair of `noise_res.1`, and adds each one's average output to the bias of the convolution before it.

## Speed

Generator alone, 35.325 s of speech in one call of 8 spans, input fed to the ring while it runs, nothing played. 15 runs each in one session, today's build first. The phone was warm (skin 37.4 to 38.0 C) and not cooled in between, so the second build ran on a warmer phone.

| | Today's build | Without the 4 pairs |
| --- | --- | --- |
| Median | 214.5x | 239.7x |
| Best | 222.8x | 248.6x |
| Slowest after run 0 | 201.4x | 229.3x |
| Run 0 | 199.5x | 207.4x |
| Library SHA-256 | `8DA42660…` | `EEC57DBE…` |
| PCM SHA-256 | `04AD5714…` | `53667AEB…`, the same in all 15 runs |

The median is 11.8% faster. No run reported a stage or wait failure. Text to sound has not been measured with this option.

DSP ticks at 19.2 MHz, runs 0 to 14:

- Today: 3399651 3085614 3043738 3074546 3157110 3102712 3106286 3129553 3161992 3177084 3211192 3258005 3259577 3367054 3332813
- Without the 4 pairs: 3270398 2768688 2728030 2744721 2765628 2805009 2829183 2791006 2799017 2830201 2857474 2862170 2884187 2899821 2958242

## Sound

It is a different sound, on purpose. Against today's build on the same input: mel difference 1.95 dB, loudness ratio 0.956. A floating-point version on a PC, with other sentences, gave 1.20 to 1.61 dB and 0.968 to 0.989, and passed by ear. The limits set before the run were about 2 dB and 0.94 to 1.02. The phone's own sound has not been heard yet, so the option stays off.

## Where the averages go

Into the bias of `noise_convs.0` (256 channels) and of the last convolution of `noise_res.1`'s first pair (128 channels), in the generator's tables. 68 channels get one halving of the convolution's output and 3 get two, so that the average fits in 16 bits. The averages belong to one voice and one set of tables, and are made from a list by `tools/New-PairAverages.ps1`; the list for Heart is not in the repository.

    tools/New-PairAverages.ps1 -Values <list.csv> -Tables <tables.bin> -OutputPath <averages.clixml>
    tools/Export-LiveGenerator.ps1 -PairAverages <averages.clixml> -Work <folder> -OutputDirectory <folder>
