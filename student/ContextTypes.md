# How a word is said, from what stands around it

The same word is said another way when it ends a phrase, says who spoke, or was said a moment ago. `StudentContext` in `Kokoroku.ps1` names
those contexts, one bit each, so a text is a column of numbers. `$voice.Analyze($text).Contexts` shows each word with its own:

    can    [BeforeStop, Small, Quoted]
    said   [Resumes, Reports]
    Paris  [BeforeStop, Speaker]

| Type | When |
| --- | --- |
| Opens, Resumes | first word of a sentence, first after a mark inside one |
| BeforeLast | the word before the last one of a phrase |
| BeforeComma, BeforeBreak, BeforeStop, BeforeCry, BeforeAsk | the mark that follows: , or : ; and dash or . or ! or ? |
| LeadsOut | ends a quotation that runs on into who said it |
| Reports, Speaker | said, and the rest of that phrase |
| Small | a word readers pass over when another follows |
| Given | said already within 40 words |
| Alone, Quoted, Raised | a sentence of one word, inside quotation marks, written in capitals |

A type says what is there, not how it is said. How it is said was learned.

## What real readers do with them

Helsinki Prosody Corpus (how hard a reader leans on each word) joined with the LibriTTS-R alignments (how long each sound is and where they
pause), both CC BY 4.0. Learned from about 29,000 sentences by 225 readers, checked on 79 readers left out. Length is against the reader's own normal
for the same sounds, and the word itself is taken out first.

| Type | Leans | Holds |
| --- | ---: | ---: |
| Small | -0.59 | x 0.96 |
| Small and BeforeStop | +0.31 more | x 1.26 more |
| BeforeStop | -0.12 | x 1.25 |
| BeforeAsk | +0.59 | x 1.36 |
| Reports | -0.28 | |
| Speaker | -0.34 | x 0.96 |
| Given | -0.11 | |

Each is over 6 standard errors from nothing, counted over 12 groups of readers, and has the same sign in the readers left out. With the types,
the share of leaning explained for unheard readers goes from 0.37 to 0.41, and of length from 0.27 to 0.34.

The pause before who said it, in the middle of 2,782 places: 30 to 90 ms after a comma, 130 to 180 ms after ! or ?. The voice took 650 ms after !
or ?. It now takes 150 ms, and 100 to 125 ms after a comma. In six novels the rule was not made from, 98 % of what it marks is right and it marks 96 % of what
is there (Project Dialogism Novel Corpus, marked by hand). That was counted on the rule as first written in Python, not on the port here.

## Commas

A comma is a hint about the phrasing and not an order to stop. What 1,106 readers do at 177,856 commas became the lines of `comma-rules.txt`,
each with its counts and those of 78 readers left out. The first that fits decides:

| Choice | Rest | What happens |
| --- | --- | --- |
| Ignore | none | the comma is taken out before anything is timed: one phrase |
| Lean | under 40 ms | no stop, and the word before it is held 17 % longer instead of the tables' 80 % |
| Touch | under 150 ms | |
| Breathe | 190 to 410 ms | |

Mostly it is how much is said on each side. With 3 words or fewer on both sides half of the commas are skipped, with 4 or more on both 12 %. The
lone comma in the middle of a sentence is asked about, not the one beside a quotation mark.

**Says how it was said** is the first type that earned its place: *he said, irritably*. After 7 words or more, readers skip the comma before it 69 % of
the time (278 commas), against 34 % for other short additions. It holds in both halves of the readers, 71 % and 66 %. Readers who skip an ordinary comma still
hold the word before it by 13 to 20 %, but only by 2 % before this type. The 78 readers left out have 37 such commas, too few to tell.

A partner comma that closes an aside says less than length does. The next word (and, a preposition, a verb) helps a little: how well unheard readers are foretold goes from
a log loss of 0.480 by length to 0.466, of 0.564 with no rule at all. The rules use it only for *and, or, but*. How much readers differ among themselves is large: the rules explain 0.22 of
the length of a pause. The readers read old books. On 25 modern stories the rules gave a like mix, but no reader was there to check them.

`Commas` on what the stages return has one `StudentCommaChoice` for each: the choice, the second, by how much, the rule, and the digest of the rules in force.
Deciding takes 4 to 7 ms a sentence as a script. What a word means (animal, person, thing) could tell an aside from a list. WordNet would be the first source. That is not built.

## Breaths where nothing is written

Readers also stop where there is no mark: *a theory that nobody questioned | until the war was over*. Over 330,132 runs of words without a mark, 1,126 readers
hardly ever do it in 6 words or fewer (0.15 times a run), once in about 17 words and 1.7 times in 23. Where depends mostly on the word that follows (*but* 34 %, *and* 27 %,
*who* 18 %, *when* 15 % of the time, against 3 % anywhere) and on how much is said on each side. The word before counts too: *during*, *the* and *about* need what follows them. `breath-rules.txt` holds this as points that
add up. A run whose places add up to 0.4 breaths gets one at its best place, and each half is then a run of its own.

On 79 readers left out, that makes as many breaths as they made (4,449 against 4,792). At a chosen place the reader of that line breathes 26 % of the time, and within two words of
it 34 %. Readers differ, so most of the rest is another good place rather than a wrong one, but that has not been counted. The rest is the middle reader's, 230 to 320 ms by
the shorter side, and the word before is held 1.34 times its length, as they do, not the 1.8 of the comma tables. The choice is a `StudentCommaChoice` in `Commas` like the others.

What is heard at a rest is the mark and the spaces beside it, so a rule's rest is all three together. When only the mark had it, each rest sounded 100 to 200 ms too long.

## The learned melody

`StudentMelody` is 420 small decision trees for pitch and as many for energy. They ask 30 things about each sound: the contexts of its word and
its neighbours, where it is in its phrase and sentence, which sounds are beside it. They were fitted to how the original Heart says 6,005 stretches
of 14 novels. The original was run with its own phone strings: curly quotes, and no space before a mark.

Against the original on 120 stretches of 6 other novels, both on our own sound lengths, tick by tick, in semitones:

| | Typical miss | RMS miss | Moves with hers | Spread (hers 3.81) | Typical miss with dialogue |
| --- | ---: | ---: | ---: | ---: | ---: |
| Steady | 2.33 | 4.36 | 0.47 | 3.96 | 2.42 |
| Learned | 1.34 | 2.68 | 0.73 | 2.97 | 1.36 |
| Lively | 1.45 | 2.89 | 0.73 | 3.85 | 1.49 |

Energy misses by 1.72 against 1.95. This says the melody is nearer to the original's. It does not say it sounds better: that is for an ear.
On the two lines kept in `melody/treasure-safe.psd1` it is not the same melody: it typically differs by 2.5 semitones from the one that was
liked, and the question peaks at 238 Hz against 250.

It is a choice of the Pitch stage: `Learned`, and `Lively`, which is the same with 1.3 times the range, because an average moves less than she does.
`Preferred` still uses `Steady` until it has been judged by ear. Pitch is measured from one fixed middle, 196.7 Hz, so nothing waits for the end of a passage.
It looks ahead to the end of the sentence, and up to 40 words back.

## Tried and left out

Lengths learned the same way explain much of the spread (0.81), but in whole ticks of 25 ms they are no nearer to hers than the
table we have (off by a factor of 1.386 against 1.387, with the trees from the first 3,571 stretches).

Holding pitch level at the edges of voiced sounds, the first idea for the sinking phrase ends, changed little (392 to 371 cents).

## What is ours to publish

`context-types.txt` and `melody/heart.bin` hold counts and fitted numbers. The corpora and novels are not here. UD English GUM is non-commercial and was not used.
`melody/treasure-safe.psd1` keeps two lines that were judged good by ear, to compare a new melody with.
