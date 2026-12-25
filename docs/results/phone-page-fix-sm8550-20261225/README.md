# The fast-memory page fault on the phone, and the scripts that fixed it

A record from December 25, 2026, OnePlus 11 (SM8550). Not part of the shipping path, and not a harness to build on.

A matrix-unit read names two tiles, and both must lie in one page of fast memory. The test packages asked for no page size, so some reads crossed a page. Demucs crashed for that reason. Chatterbox's vocoder had the same fault in its package.

- [demucs](demucs/README.md): the cause, the fix, and the phone's result.
- [chatterbox-vocoder](chatterbox-vocoder/README.md): the same for the vocoder.
- `Steps.cs`: reads the kernels and step lists that both sets of scripts change.

The scripts patch finished packages, at fixed offsets, and their default folders are those of the PC they ran on. The packages hold model weights and are not in this repository. The lasting fix belongs in PSC: ask for the page size, and refuse a matrix step that crosses a page.

The scripts were moved here after they ran. Only the path to `Steps.cs` was changed, and they were not run again.
