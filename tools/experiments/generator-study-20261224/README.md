# Generator study, December 24, 2026

Working files behind the 200x live generator. This branch is an archive and is not for merging: the scripts name folders on the PC they
were written on, some are Python, and none is part of the product. The measured facts are in the handoff.

| Folder | What it holds |
|---|---|
| `library-next2` | The library that ran at 200x (SHA-256 starts `8DA42660`) with the files a phone run needs beside it. The current default build makes the same library. |
| `receipts` | Phone receipts of that library, and the same day's baseline before it. Timing of every pass and span quarter, and the clock. |
| `check` | `try-check.ps1` runs the saved state check on steps saved earlier, with parts of the state left out on purpose. `go2.sh`, `main.sh` and `ahead.sh` are the build commands. `ahead-test.ps1` tries the code prefetch on a small piece. |
| `feeding` | `ab.ps1` compares every byte the generator is given, one version of the feeding code against another. `suite.sh` is the whole test suite as run. `psc-try.ps1` compiles the live input with another PSC. |
| `models` | Schedule and timing models behind the estimates (`brigademodel`, `regionmodel`, `ceilings`), the kernel byte simulators (`kernelsim`, `sim3`) and the schedule searches (`fit`, `fit2`, `floor`). Their numbers are predictions. |
