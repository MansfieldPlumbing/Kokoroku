# Experimental af_heart synthesis

PowerShell 7.7. From the Kokoroku checkout with the retained local build artifacts, run

    ./tools/experiments/acoustic-progression-20261215/Invoke-ProceduralSpeech.ps1 -Sentences 'The rain stopped before lunch.' -Device Host

Host writes float WAVs below build/progression. Phone plays on the attached SM8550 and retrieves PCM through the existing harness. Its one fixed job accepts up to 942 ticks total including generated silence. Features stops after decoder realization. Use -Shortcut only for an experimental decode.1 residual omission. No neural prediction fallback. Unresolved phones stop the run.

Restore gestures48.bin under build/progression from the [verified research checkpoint](https://drive.google.com/file/d/1XlezXOfNRr2wG7DUw1NnpBJbMiK1JQri/view?usp=drivesdk). The runtime checks its SHA-256. Existing original checkpoint, voice, phonemizer, PSC numeric kernels and device files are required. The host still opens the full checkpoint and uses only decoder and generator weights. Speech is sentence-buffered. See ProceduralLearning research/experiments/acoustic-progression-20261215 for training, controls, measurements, scope and listening notes.

Use -Procedure Refit -Chunk 11 for the deduplicated Student experiment. Restore unique/refit/Recursive.bin under build/gesture-columns. Displaced and Recursive select preliminary models. Control remains default. Chunk partitions raw phone scoring only. End explicitly flushes the stream. WholeMoments retains utterance normalization. DecoderSpan is a separate approximate experiment. See ProceduralLearning research/experiments/gesture-columns-20261215 for evidence and limitations.
