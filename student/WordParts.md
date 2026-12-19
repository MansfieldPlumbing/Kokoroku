# Words from their parts

A word the dictionary lacks was guessed from its spelling, so *unkillability* came out as "un-kyle-ability" although *unkillable* is listed. `StudentWordParts` in [Kokoroku.ps1](../Kokoroku.ps1) builds such a word from known ones: un- + kill + -able + -ability. Pieces are in [word-pieces.csv](word-pieces.csv): spelling, the spelling it replaced, the sound it removes and adds, what it does to stress, and the kinds of word it goes on and makes. The result keeps its parts as objects.

`Open-StudentWordParts` wraps a frontend. Only words whose source was the spelling guess change. The shipping voice does not use it.

## What was there

The phonemizer already had ten pieces (re-, un-, -s twice, -er twice, -ly, -ness, -less, -ful) and a list of regular endings (-s, -ed, -ing). It had no spelling changes for its pieces, no -able, -ability or -ingly, and no joined words. A word none of these fit was sounded out by spelling.

## Measured

`student/Test-WordParts.ps1`, baseline package, one laptop thread. Each dictionary word is built with its own entry withheld. Families are divided by root; piece sounds and the choice of pieces came from one half, these numbers from the other. "Near" ignores secondary stress and which weak vowel.

| Families kept apart | Words | Parts exact | Parts near | Spelling guess exact | Near |
|---|---|---|---|---|---|
| Put together with pieces | 1,751 | 57% | 75% | 25% | 34% |
| Two words joined | 1,280 | 33% | 44% | 13% | 39% |

- Of 1,150 misses: 747 change a vowel or the stress, 307 differ in consonants (usually the wrong parts: kosher is not kos + her), 96 only move the stress. Some are the dictionary's own errors.
- Of 94,426 entries, 39% split into known parts. On 92,566 of them with an earlier draft of the pieces, 16,585 (18%) could go because the rest rebuilds their first reading exactly, or 22,243 (24%) counting near ones. Nothing was removed.
- Cost: a word built from nothing held is 0.05 ms on average and 0.2 ms for *unkillability*. Whole sentences took 1.3 to 2.4 ms, known words included.
- Seven sentences with built words all reached the generator's inputs. Nobody has listened to them.

## Where parts are not enough

- Stress that moves with the ending: telegraph, telegrapher; academe, academism. -ion and -ation on a bare verb lost to the spelling guess on the shaping half and are left out.
- Nouns and verbs with different stress depend on the dictionary's word kinds, which have gaps.
- A joined word is only slightly better than a guess, and can split in the wrong place.
- A word is built without its sentence, so *unlockable* has one reading.
