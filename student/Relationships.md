# Finding rules without an investigator

`Find-Relationships.ps1` takes observations, what a system says about them, and facts about each. It returns rules that mend the disagreements. It is acquisition, outside deployment, and the voice does not use its vowel or "ch" rules yet.

1. Divide the observations by family: half to propose rules, a quarter to test them, a quarter sealed.
2. Set the agreements aside.
3. Take the condition that mends most of what is left, on the first half. Test it on the second part. Admit or reject it, and write down why.
4. Let the cases that contradict an admitted rule propose narrower ones.
5. When those cases share a fact about the reading far more often than the rest, doubt the reading: those observations become undecided and everything starts again.
6. At the end, drop any rule the others can do without.

The journal is the state. A stopped run carries on from it: four interrupted runs and a fifth gave the same journal as one run, byte for byte. On answers dealt out at random it admitted nothing.

## Results

| Question | Rules admitted / rejected | Right before | Tested | Sealed, opened once |
|---|---|---|---|---|
| Stress of 41,301 words, from before any ending rule | 15 / 0 | 77% | 79.3% | 79.3% |
| 166,692 vowels of dictionary words, own entries hidden | 74 / 33 | 72% | 78.6% | 79.0% |
| "ch" in 2,419 words, facts from spelling only | 0 / 5 | 69% | 69.4% | not opened |
| The same, with Webster's origin | 3 / 2 | 69% | 72.4% | not opened |

- **Stress.** It found the seven rules of [WordParts.md](WordParts.md) and eight more (-aceous, -tious, -cious, -ible, -rian, -osis, -ea, -oda). It also found that words with two main marks were misread, and doubted those 334. It took about a minute.
- **Vowels.** Most of the gain is the weakening of unstressed vowels, then closed syllables before particular letters, then a silent e (-ate, -ane). The stress was given, taken from the dictionary. In use it comes from the guess or the book, so the gain will be smaller.
- **Origin.** Latin and Greek "ch" is k, all 65 where tested; English "ch" is ch. French earned no rule: it is divided. For vowels origin earned nothing at the price of 20.

## Whose decisions

The procedure decided which conditions to try, what each gives, their order, which to reject, which exceptions to pursue, and which reading to doubt.

The investigator decided what the facts are: endings up to six letters, neighbouring letters, stress, place, origin, and the number of marks in the book. They also decided how spelling, sound and source line up, and the price and share a rule must reach. After a first vowel run (39 rules, 73.9% on the tested part) they added "what the voice says now" as a fact and lowered the share from 0.9 to 0.6. That was before the sealed part was opened. The two-mark defect could be found because the number of marks was among the facts.

So the next dependence to remove is the choice of facts.

## What is not about English

All of `Find-Relationships.ps1`: it compares strings. Dividing by family, setting agreements aside, counting, testing, narrowing by counterexample, doubting a reading, dropping and resuming could move to PSC. Reading the books and lining up letters with sounds is English and stays here. Providence already keeps evidence, open questions and withdrawn conclusions, and is where the journal and the cases left over belong. That connection is not made.
