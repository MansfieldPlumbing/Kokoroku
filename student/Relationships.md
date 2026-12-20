# Finding rules without an investigator

`Find-Relationships.ps1` takes observations, what a system says about them, and facts about each. It returns rules that mend the disagreements. It is acquisition, outside deployment, and the voice does not use its vowel or "ch" rules yet.

1. Divide the observations by family: half to propose rules, a quarter to test them, a quarter sealed.
2. Set the agreements aside.
3. Take the condition that mends most of what is left, on the first half. Test it on the second part. Admit or reject it, and write down why.
4. Let the cases that contradict an admitted rule propose narrower ones.
5. When those cases share a fact about the reading far more often than the rest, the reading is InsufficientEvidence: those observations become undecided, with every candidate kept, and everything starts again without them.
   At the end a rule may resolve one of them, if it covers it and gives exactly one of its candidates.
6. At the end, drop any rule the others can do without.

The journal is the state. A stopped run carries on from it: four interrupted runs and a fifth gave the same journal as one run, byte for byte. On answers dealt out at random it admitted nothing.

## Results

| Question | Rules admitted / rejected | Right before | Tested | Sealed, opened once |
|---|---|---|---|---|
| Stress of 41,301 words, from before any ending rule | 15 / 0 | 77% | 79.3% | 79.3% |
| 166,692 vowels of dictionary words, own entries hidden | 74 / 33 | 72% | 78.6% | 79.0% |
| "ch" in 2,419 words, facts from spelling only | 0 / 5 | 69% | 69.4% | not opened |
| The same, with Webster's origin | 3 / 2 | 69% | 72.4% | not opened |

- **Stress.** It found the seven rules of [WordParts.md](WordParts.md) and eight more (-aceous, -tious, -cious, -ible, -rian, -osis, -ea, -oda). It also found that words with two main marks were misread, and set those 334 aside as InsufficientEvidence. It took about a minute.
- **Vowels.** Most of the gain is the weakening of unstressed vowels, then closed syllables before particular letters, then a silent e (-ate, -ane). The stress was given, taken from the dictionary. In use it comes from the guess or the book, so the gain will be smaller.
- **Origin.** Latin and Greek "ch" is k, all 65 where tested; English "ch" is ch. French earned no rule: it is divided. For vowels origin earned nothing at the price of 20.

## From grammar to sound

The endings "-ed" and "-s" follow the last sound of the word. The kernel holds that as three hand-written lists of sounds. Here the last sound was described by place, manner and voicing instead, with the same table that builds her consonants for the field (`StudentArticulation.psm1` in ProceduralLearning). Nothing was said to begin with.

| Ending | Words | Facts | Right on the tested part |
|---|---|---|---|
| -ed | 673 | textbook place, manner, voicing | 98.6% |
| -ed | 673 | place and manner, with the hum measured in her audio | 83.8% |
| -s | 647 | textbook | 91.8% |
| -s | 647 | measured hum | 89.9% |

The rules for "-ed" are the school ones: after a ridge stop (t, d) "id", after another voiceless sound "t", otherwise "d". Saying only the commonest form would give 55% and 57%. The "-s" words left over are mostly not plurals (bias, pythias). Only five had "iz", too few to propose that rule.

So one description of a sound can serve both grammar and the arithmetic of the field. The description is still the textbook's. The hum (the quietest 10 ms under 350 Hz between two vowels, 64 sentences, divided at the widest gap) puts z with the silent sounds and f, p, sh and th with the humming ones. This was the third measure tried: the pitch track stays on through s and t, and the middle of every sound was worse. It does not yet replace the textbook.

`-Deeper` came from this question. Walked and clipped share no single fact that earns a rule, and no admitted rule covered them, so nothing proposed them. Now the cases left over may propose pairs of facts. Without it "-ed" reached 93.9%. Earlier results were made without it and are unchanged. The sealed part of these words had been opened before the change, so it is not quoted.

**Ancestry of "-age".** Nine words were named as witnesses. "French, and stressed on the last syllable" gives ahzh, everything else ij. With Webster's facts that is right for sabotage, mirage, village, leakage, storage and wreckage, and wrong for massage, which the book stresses on the first syllable. Collage and montage are not in the book. Village is French with early stress, so stress stands in for how long a word has been English. The date of adoption is in none of the sources here.

## Whose decisions

The procedure decided which conditions to try, what each gives, their order, which to reject, which exceptions to pursue, and which reading to set aside.

The investigator decided what the facts are: endings up to six letters, neighbouring letters, stress, place, origin, and the number of marks in the book. They also decided how spelling, sound and source line up, and the price and share a rule must reach. After a first vowel run (39 rules, 73.9% on the tested part) they added "what the voice says now" as a fact and lowered the share from 0.9 to 0.6. That was before the sealed part was opened. The two-mark defect could be found because the number of marks was among the facts.

So the next dependence to remove is the choice of facts.

## What is not about English

All of `Find-Relationships.ps1`: it compares strings. Dividing by family, setting agreements aside, counting, testing, narrowing by counterexample, setting a reading aside, dropping and resuming could move to PSC. Reading the books and lining up letters with sounds is English and stays here. Providence already keeps evidence, open questions and withdrawn conclusions, and is where the journal and the cases left over belong. That connection is not made.

## Judging each observation, not its group

The 334 words with two main marks are 334 observations with two candidate readings, the first mark and the second. 253 are outside the sealed part. The rules, found without them, resolve 65: 64 to the second mark, 1 to the first. The other 188 stay InsufficientEvidence with both candidates (`<journal>.undecided`).

An earlier version let the rules settle the whole group. Where a rule spoke, the second mark won 42 to 1 where proposed and 22 to 0 where tested, so all 332 took it. That was wrong. 345 other two-mark words are in the voice's own dictionary:

| | First mark | Second mark | Both or neither |
|---|---|---|---|
| A rule covers the word and picks the second | 2 | 65 | 2 |
| No rule covers the word | 179 | 64 | 28 |

The covered words are not a fair sample of the group: they are the ones whose endings move the stress late. Held-back families did not show it, because they were covered in the same way. Only evidence from outside did.
