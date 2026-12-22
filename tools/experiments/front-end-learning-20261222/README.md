# How the tables of 2026-12-22 were learned

Evidence tooling, not shipped. It reads corpora that stay on the PC and writes `student/word-leans.txt` (lm, mkl), `student/lone-replies.txt` (ow, owp, owa, mklone)
and `student/question-endings.txt` (yard, lq, lr, tl, qm, qo, qc, qfit). `rehash.py` puts the new hashes in `Kokoroku.psd1`. The scripts expect to lie in `build/`.
The full check passed on 2026-12-22.
