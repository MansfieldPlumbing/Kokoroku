# Words from their parts

A word the dictionary lacks was guessed from its spelling, so *unkillability* came out as "un-kyle-ability" although *unkillable* is listed. `StudentWordParts` in [Kokoroku.ps1](../Kokoroku.ps1) builds such a word from known ones: un- + kill + -able + -ability. Pieces are in [word-pieces.csv](word-pieces.csv): spelling, the spelling it replaced, the sound it removes and adds, what it does to stress, and the kinds of word it goes on and makes. The result keeps its parts as objects.

`Open-StudentWordParts` wraps a frontend. Only words whose source was the spelling guess change. The shipping voice does not use it.

## What was there

The phonemizer already had ten pieces (re-, un-, -s twice, -er twice, -ly, -ness, -less, -ful) and a list of regular endings (-s, -ed, -ing). It had no spelling changes for its pieces, no -able, -ability or -ingly, and no joined words. A word none of these fit was sounded out by spelling.

## Measured

`student/Test-WordParts.ps1`, baseline package, one laptop thread. Each dictionary word is built with its own entry withheld. Families are divided by root; piece sounds and the choice of pieces came from one half, these numbers from the other. "Near" ignores secondary stress and which weak vowel.

| Families kept apart | Words | Parts exact | Parts near | Spelling guess exact | Near |
|---|---|---|---|---|---|
| Put together with pieces | 2,244 | 54% | 70% | 24% | 34% |
| Two words joined | 1,154 | 38% | 50% | 13% | 44% |

- Of 1,243 misses: 860 change a vowel or the stress, 275 differ in consonants (usually the wrong parts: kosher is not kos + her), 108 only move the stress. Some are the dictionary's own errors.
- 27 pieces came later: kilo- to exa-, milli-, micro-, nano-, macro-, hyper-, cyber-, multi-, ultra-, auto-, bio-, pseudo-, co-, en-, up-, post-, trans-, -teenth, -ieth, -ionth, -ify, -some. On the 687 kept-apart words they touch, 353 come out right or nearly, against 31 before them and 165 for the spelling guess. The averages in the table fell a little because these words are harder and now count. Tele-, under-, -let, -ess and -ways were tried and left out: no gain on the half used to choose. Giga- is said with a hard g, where the dictionary's *gigawatt* has "jig".
- Of 94,426 entries, 44% split into known parts. On 92,566 of them with an earlier draft of the pieces, 16,585 (18%) could go because the rest rebuilds their first reading exactly, or 22,243 (24%) counting near ones. Nothing was removed.
- Cost: a word built from nothing held is 0.05 ms on average and 0.2 ms for *unkillability*. Whole sentences took 1.3 to 2.4 ms, known words included.
- Seven sentences with built words all reached the generator's inputs. Nobody has listened to them.

## Where a new word fails

344 forms the dictionary lacks, made from 61 kept-apart verbs with -able, un- -able, -ability, re-, -er and -ingly, each said in one sentence. All fail the dictionary lookup by construction. Each is put in the first class it reaches after that.

| Class | Words |
|---|---|
| Not split into known parts | 0 |
| Split two equally good ways that sound different | 1 |
| Refused, because the voice has no evidence for a sound | 0 |
| Said, but some sound stands in a sequence the voice never measured | 343 |
| Said, every sequence measured | 0 |

No pronunciation exists to judge these words by, so wrong sounds are counted only on the withheld dictionary words above. The forms are built from known verbs, so the first row says nothing about names or foreign words.

The last gap belongs to the voice more than to the words: 60.6% of the new words' sounds stand in an unmeasured sequence (the sound before, itself, the sound after), and so do 48.0% of the sounds in the dictionary verbs they came from. The voice then falls back on shorter sequences.

| Step, median | ms |
|---|---|
| Find in the dictionary | 0.03 |
| Build from parts, nothing held | 0.08 |
| Guess from spelling | 0.22 |
| Whole sentence to phones | 1.6 |
| Its timing | 1.1 |
| All the way to the generator's inputs, with the shipping field step | 38 |

So a new word is not slow. Reductions that stand alone: parts are kept as objects and reused, where the phonemizer splits its rule text again at every step; and 18% of entries could be dropped.

Columns and Providence were not used. Nothing here needed acquisition: the dictionary already held the evidence.

## A built word's type, and the words beside it

Each piece takes kinds of word and gives kinds of word: -er takes a verb and gives a noun. On 15,746 kept-apart words with their own entries unused, the type from the parts is the dictionary's exactly for 67% and shares at least one kind for 88%.

Telling the neighbouring words that type was tried and left out, because it does not help them. Scored on 444 held-out labelled sentences where a word with two readings stands within two places of a word that could be built, with that word's own entry hidden:

| What the neighbour is told | Right, all evidence | Right, grammar alone |
|---|---|---|
| Nothing | 414 of 433 decided | 341 of 367 |
| The type from its parts | 412 of 432 | 330 of 354 |
| The dictionary's own type | 410 of 430 | 335 of 359 |

Even the right type does not help, so better parts would not either. The other words in the sentence already settle nearly all of these.

## Short forms from chat

In lowercase the phonemizer guessed these from their spelling: *jfc* had no vowel at all and *btw* was three consonants. Now a guessed word with no vowel letter is said by its letters, and `short-forms.csv` holds what that rule cannot know: forms with a vowel (*idk*, *lmao*), forms said as words (*lol*, *pls*) and sounds to leave alone (*hmm*, *shh*). The rule covers *btw*, *jfc*, *ngl*, *brb* and the like without a row.

In 1,611 sentences of ordinary prose it touches nine words, all abbreviations (*mpg*, *ft*, *sq*). *Irl* is a dictionary word and is said as letters instead.

## The rules that move stress

Measured over every dictionary word of three syllables or more with the ending (some are chance spellings, not the ending):

| Ending | Where the main stress falls | Words | Keep to it |
|---|---|---|---|
| -ic | the vowel just before | 3,235 | 96% |
| -ity | the vowel just before | 937 | 98% |
| -ify | the vowel just before | 141 | 99% |
| -logy, -graphy, -metry, -cracy | the vowel just before | 624 | 98 to 100% |
| -ical | the vowel just before | 428 | 93% |
| -ion | the vowel just before | 1,977 | 91% |
| -ette, -esque, -ese | the ending itself | 173 | 78 to 96% |
| -ness, -ly, -er, -ing, -able | where it was | | |

Type moves it too. Of two-syllable words whose noun and verb readings differ in stress, the noun has it first and the verb second in all 34.

A piece marked Pull puts the stress on the vowel just before it, and three more rules follow from that:

- That vowel may have worn down to a schwa in the shorter word. Its letter says which it was: *atom* has "uh", *atomic* has "ah". This is why the rule needs the spelling as well as the sound.
- The vowel that loses the stress wears down if it stands right beside the new one (*atomic*), and keeps a lighter stress if not (*telegraphic*).
- A long vowel goes short (*divine*, *divinity*), except before -ian and -ial, where all but *i* go long (*editor*, *editorial*).

On the 1,539 kept-apart words these endings touch, 785 come out right or nearly, against 59 before and 409 for the spelling guess. *Telegrapher* is now right. -tian was tried and left out.

## Where parts are not enough

- The same letters can end two kinds of word. -age is "ij" in leakage and storage but "ahzh" in *sabotage*, which is also not sabot + -age in sound. Its entry stays, and *sabotaged* is built from it. *Hostage* is not host + -age either.
- Stress that moves with the ending: telegraph, telegrapher; academe, academism. -ion and -ation on a bare verb lost to the spelling guess on the shaping half and are left out.
- Nouns and verbs with different stress depend on the dictionary's word kinds, which have gaps.
- A joined word is only slightly better than a guess, and can split in the wrong place.
- A word is built without its sentence, so *unlockable* has one reading.
